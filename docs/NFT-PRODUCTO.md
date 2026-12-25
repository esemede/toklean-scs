# NFT como producto del marketplace (`ProductNFT` + `ProductImpact`)

Estado: **desplegado en Sepolia** (ver `deployments/11155111.json`). Código en `src/marketplace/`, pruebas en `test/ProductNFT.t.sol`. Es aditivo: no cambia ni necesita
permisos en ningún contrato desplegado.

Una tienda aprobada convierte una publicación suya en una edición de NFT (ERC-1155) e imprime un QR por unidad. Quien compró
escanea el QR cuando el pedido está completado: valida la recepción, recibe la unidad y, si hay pasaporte certificado, se le
acredita el impacto del material reciclado y una pequeña recompensa en el mismo token con que pagó.

Son dos contratos porque juntos pesan ~16 KB y en Sepolia no caben en una transacción:

| Contrato | Qué hace |
|---|---|
| `ProductNFT` | ERC-1155, ediciones, llaves de los QR, reclamo, fondo de recompensas, pausa |
| `ProductImpact` | Materiales y pasaportes vinculados, tabla de CO2e, impacto por cuenta; valida ediciones y pedidos |

`id del token = id de la edición = id de la publicación`: una edición por publicación. `supply` = 1 es la pieza completa; N son
N fracciones o unidades numeradas de 0 a N-1.

## 1. Flujo

**Fabricante** (sólo si hay pasaporte `CircularProductNFT` v2 certificado; `ProductImpact`)
1. `declareMaterials(passportId, [(batchId, grams)])`: los mismos lotes y gramos de los eventos `MaterialUsed` del pasaporte.
   Una sola vez; no se corrige.
2. `authorizeMerchant(passportId, tienda)`, sólo si la tienda no es el propio fabricante.

**Tienda** (`ProductNFT`)
1. Publica en `ToKleanCatalog.createListing` como cualquier producto.
2. `createEdition(listingId, supply, uri, ideaId, passportId)` (`ideaId` y `passportId` = 0 si no hay).
3. Genera una llave privada por unidad **en el navegador**, registra las direcciones con
   `setUnitKeys(editionId, firstUnit, direcciones)` (máx. 100 por llamada) e imprime cada QR.

**Comprador**
1. Compra y confirma la recepción en `ToKleanMarketplace` (el pedido debe quedar `Completed`).
2. Escanea el QR. La página firma con la llave del QR y el comprador envía `claim(editionId, unitIndex, orderId, signature)`
   desde la wallet que compró. Un pedido de `qty` unidades permite `qty` reclamos, uno por QR.

**QR.** Debe llevar edición, unidad y llave privada. Pon la llave en el fragmento (`#`) de la URL para que no llegue al servidor
ni a sus logs: `https://toklean.cl/nft/reclamar/<editionId>/<unitIndex>#k=<llave>`. Va **dentro** del paquete.

**Firma** (EIP-191 sobre 32 bytes; en viem `account.signMessage({ message: { raw: digest } })`):

```
digest = claimDigest(editionId, unitIndex, wallet)
       = keccak256(abi.encode(chainid, dirección de ProductNFT, editionId, unitIndex, wallet))
```

## 2. Reglas

- **Vínculo con el pasaporte.** Debe estar certificado, con materiales declarados y no vinculado antes (una vez en toda su vida).
  Si la publicación lleva pasaporte, sólo vale el suyo, mientras el catálogo lo custodie **por esa publicación** (cerrada o
  vendida ya no sirve) y con `supply` = 1. Si no lleva, lo debe tener la tienda o el fabricante.
- **Idea.** Con pasaporte: es la que lo inspiró; se puede omitir, no cambiar. Sin pasaporte: debe existir y no estar rechazada.
  Si la publicación lleva pasaporte y la edición lo omite (`passportId` = 0), `ideaId` también debe ser 0 (`IdeaMismatch`).
- **Reclamo.** Exige pedido propio, de esa publicación y `Completed`, más la firma del QR. Ni el QR sin compra ni la compra sin
  QR bastan. Un pedido reembolsado, en disputa o `Resolved` por el árbitro **no** permite reclamar.
- **Impacto.** Cada unidad acredita 1/`supply` del pasaporte, a la baja. Es intransferible aunque el NFT se venda. Si el
  pasaporte se revocó, se entrega el NFT sin impacto (`ImpactSkipped`).
- **Recompensa por unidad** = `comisión pagada × rewardShareBps / 10000 / qty`. Inicial 2500 (25 % de la comisión; con comisión
  de 2 %, 0,5 % del precio), tope fijo 5000. La comisión se calcula con el `feeBps` guardado en el pedido al comprar. Así un
  pedido entero devuelve como mucho la mitad de su comisión: comprarse a uno mismo pierde dinero.
- **Fondo.** Es el saldo de `ProductNFT`. Lo aporta cualquiera con
  `token.safeTransferFrom(cuenta, ProductNFT, id, monto, "")`. Si no alcanza (o el token está en pausa), el reclamo sigue y
  `RewardSettled` sale con `paid = false`; **esa recompensa no se paga después**. El admin puede retirar el fondo
  (`withdrawFund`, con evento), pensado para migrar de versión.
- **Pausa** (`PAUSER_ROLE`): detiene crear ediciones y reclamar; las transferencias siguen.
- **Si un QR se pierde o se filtra**, la tienda vuelve a registrar la llave de esa unidad mientras no esté reclamada.

## 3. CO2e evitado estimado

`gramos × factor / 1000`, con el factor del material del lote (leído de `RecyclingBatchNFT`) vigente al declarar los materiales.
Cambiar la tabla no altera pasaportes ya declarados. `setCo2eFactor` es sólo del admin, con tope de 10.000 g/kg.

| Material | g CO2e/kg | Material | g CO2e/kg |
|---|---|---|---|
| PET | 900 | Vidrio | 200 |
| HDPE | 700 | Papel y cartón | 400 |
| LDPE | 600 | Tetrapak | 300 |
| PP | 700 | RAEE | 500 |
| PS | 600 | Baterías | 0 |
| Otro plástico | 500 | Textil | 500 |
| Aluminio | 6000 | Orgánico | 0 |
| Acero | 1200 | Otro | 0 |

**Estos valores no están verificados.** Se eligieron bajos por criterio propio, sin abrir ninguna fuente primaria. Antes de
mostrarlos como dato, alguien con competencia técnica debe contrastarlos (p. ej. EPA WARM, DEFRA, HuellaChile) y ajustarlos con
`setCo2eFactor`.

En la interfaz: decir siempre **"CO2e evitado estimado"**. No es compensación, crédito de carbono ni limpieza certificada. No
descuenta las emisiones de fabricar el producto, que están en `getManufacturingData(passportId).co2eGrams`.

## 4. Interfaz

ABIs: `deployments/abis/ProductNFT.json` y `ProductImpact.json`; también en `make abis` y `pnpm abis`.

**`ProductNFT`**

| Lectura | Devuelve |
|---|---|
| `getEdition(id)` | `(merchant, supply, claimed, passportId, ideaId)`; `supply` 0 = no hay edición |
| `units(id, unidad)` | `(key, claimed)` |
| `claimedOfOrder(orderId)` | Unidades ya reclamadas con el pedido |
| `claimDigest(id, unidad, wallet)`, `uri(id)`, `balanceOf`, `rewardShareBps()`, `paused()` | |

| Evento | Uso |
|---|---|
| `EditionCreated(editionId*, merchant*, passportId*, ideaId, supply, uri)` | Alta de la edición |
| `UnitKeysSet(editionId*, firstUnit, keys[])` | QR registrados o reemplazados |
| `UnitClaimed(editionId*, claimer*, orderId*, unitIndex)` | Recepción validada y dueño asignado |
| `RewardSettled(orderId*, claimer*, tokenId*, amount, paid)` | Recompensa pagada o descartada |
| `FundReceived`, `FundWithdrawn`, `RewardShareUpdated`, `TransferSingle`... | Fondo, parámetros y dueños actuales |

**`ProductImpact`**

| Lectura | Devuelve |
|---|---|
| `impactOf(cuenta)`, `passportImpact(passportId)` | `(recycledGrams, co2eAvoidedGrams)` |
| `editionOfPassport(passportId)`, `authorizedMerchant(passportId)`, `attributedGrams(batchId)`, `co2eFactors(material)` | |
| `checkOrder(orderId, editionId, comprador)` | `(qty, fee, paymentId)` o revierte: sirve para avisar antes de firmar |

| Evento | Uso |
|---|---|
| `MaterialsDeclared(passportId*, manufacturer*, recycledGrams, co2eAvoidedGrams, inputs[])` | Mezcla declarada |
| `MerchantAuthorized(passportId*, merchant*)`, `PassportLinked(passportId*, editionId*, merchant*)` | Vínculo |
| `ImpactCredited(editionId*, claimer*, passportId*, unitIndex, recycledGrams, co2eAvoidedGrams)` | Ciclo cerrado |
| `ImpactSkipped(editionId*, claimer*, passportId*, unitIndex)` | Pasaporte revocado |
| `Co2eFactorUpdated(material*, gramsPerKg)` | Tabla |

(* = indexado.) Un reclamo puede revertir con errores de los dos contratos: decodifica con ambos ABIs.

## 5. Despliegue

```sh
forge build
cd backend
npx tsx scripts/deploy-testnet.ts plan-nft     # mide el gas en la red; no gasta nada
npx tsx scripts/deploy-testnet.ts deploy-nft   # ACCOUNTS_FILE con la cuenta deployer
npx tsx scripts/deploy-testnet.ts verify-nft
```

`ProductImpact(marketplace, dirección futura de ProductNFT, admin)` va primero y `ProductNFT(marketplace, impact, admin)` después;
el segundo revierte si no son pareja. El admin recibe los roles en el constructor y el deployer no tiene ninguno.

Medido el 2026-12-25 con `eth_estimateGas` en Sepolia (tope 16.777.216):

| Contrato | Runtime | Gas |
|---|---|---|
| `ProductImpact` | 7.545 bytes | 12.256.866 |
| `ProductNFT` | 9.885 bytes | 16.098.503 |

Después: fondear `ProductNFT` con REC o TKLN, y añadir los dos contratos al frontend y al indexador.

## 6. Limitaciones

- **La mezcla de materiales es una declaración del fabricante.** El pasaporte no guarda sus lotes, sólo los emite en eventos. El
  contrato impide inventar masa (suma exacta, lotes propios, tope por lote de lo realmente consumido), pero un fabricante puede
  cruzar lotes entre productos suyos, incluidos los de un producto **rechazado**. Probado: un pasaporte de 8 kg de PET declarado
  con el aluminio de un producto rechazado sale con 48.000 g de CO2e en vez de 7.200. El backend debe comparar
  `MaterialsDeclared` con `MaterialUsed` y la interfaz no mostrar el CO2e si difieren.
- **Un pasaporte puede acabar en dos ventas.** Si se vincula a una publicación sin pasaporte en custodia, su dueño puede después
  publicarlo en el catálogo y venderlo a otra persona: un comprador recibe la edición y el impacto; el otro, el pasaporte (y su
  gemelo de `LivingProduct`). El impacto no se acredita dos veces. Recomendado: vender piezas con pasaporte siempre con el
  pasaporte en custodia, y avisar en la interfaz si `editionOfPassport(passportId)` es distinto de 0 y de la publicación que se ve.
- **La tienda puede cambiar la llave después de cobrar.** Con el pedido `Completed` el comprador ya no puede abrir disputa, y sin
  la llave vigente no puede reclamar. La interfaz debe comprobar **antes de confirmar la recepción** que la dirección de la llave
  del QR coincide con `units(edición, unidad).key`; eso detecta un QR falso, no un cambio posterior (queda en `UnitKeysSet`).
- **Los pedidos anteriores a la edición también cuentan.** Crear una edición sobre una publicación con ventas `Completed` permite
  a esos compradores reclamar y cobrar recompensa del fondo. Cada pedido sigue limitado a la mitad de su comisión, pero el fondo
  puede agotarse antes: fondéalo poco a poco.
- **`supply` no se compara con el stock.** Si la tienda vende más unidades que `supply`, o no registra las llaves, esos
  compradores no pueden reclamar. La interfaz debe avisar.
- **El QR prueba posesión de la llave, no del producto.** La tienda la conoce. Si otro comprador de la misma edición ve tu QR,
  puede gastar su cupo en tu unidad; la tienda lo resuelve reemplazando la llave de la unidad que quede libre.
- **La edición se crea sin acuñar.** El token nace en el reclamo del comprador; la tienda no recibe NFT ni puede venderlo en
  mercados externos antes.
- **Vincular el pasaporte es definitivo**, aunque la publicación se cierre sin ventas.
- **Convive con `LivingProduct` e `ImpactLedger`.** El mismo pasaporte puede tener su gemelo 90/10, puntos comunitarios y esta
  edición. Son registros distintos: no sumes sus cifras.
- **La recompensa no crea demanda ni es un rendimiento**: devuelve parte de una comisión y depende de que alguien aporte fondos.
- Sin auditoría externa. No apto para mainnet.
