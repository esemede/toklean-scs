# Interfaz de los contratos para backend y frontend

Estado: implementado y probado en la rama; **nada desplegado**. Si este texto y el código difieren, manda el código.

## ABIs
Generadas desde `out/`; no se editan a mano. Las anteriores no cambian.

| Contrato | Backend (`backend/src/generated/abis.ts`) | Web (`toklean-front/src/abi/impact`) |
|---|---|---|
| `OpenSellerRegistry` | `openSellerRegistryAbi` | `openSellerRegistryAbi` |
| `ToKleanCatalogV2` | `toKleanCatalogV2Abi` | `toKleanCatalogV2Abi` |
| `P2PEscrow` | `p2PEscrowAbi` | `p2PEscrowAbi` |

`ToKleanMarketplace`, `ProductImpact` y `ProductNFT` se redespliegan con el mismo código: usan sus ABIs actuales. Si cambia un contrato: `forge build`, `cd backend && pnpm abis` y `make abis`.

## Direcciones
`script/DeployCompraventa.s.sol` agrega estas claves a `deployments/<chainId>.json` sin tocar las de la V1: `OpenSellerRegistry`, `ToKleanCatalogV2`, `ToKleanMarketplaceV2`, `ProductImpactV2`, `ProductNFTV2` y `compraventaStartBlock`. En las tres que repiten nombre, `V2` indica la dirección nueva, no otro código. Los esquemas y `check:alignment` todavía no las conocen. `P2PEscrow` no tiene script ni clave (fase 2; se sugiere `P2PEscrow` y `p2pStartBlock`).

## Convenciones
- TKLN es el id 1 del token y tiene 18 decimales. El contrato desplegado lo llama `TKN`.
- Los ids empiezan en 1; 0 no existe. Los tiempos van en segundos.
- Los enum llegan como número, en el orden de las tablas.
- Las URI llevan de 1 a 256 bytes y **nunca** datos personales.

---

## Fase 1: `OpenSellerRegistry`

| Función | Quién | Nota |
|---|---|---|
| `updateProfile(string profileURI)` | cualquier wallet no suspendida | opcional; no hace falta para vender |
| `setSuspended(address account, bool suspended, string reasonURI)` | `MERCHANT_ADMIN_ROLE` | motivo obligatorio también al reintegrar; nadie decide sobre su propia wallet |
| `isApproved(address) → bool` | vista | **significa "no suspendida"**, no "verificada" |
| `getMerchant(address) → Merchant` | vista | misma forma que en la V1 |
| `ratingOf(address) → (uint256 average100, uint256 count)` | vista | se puede inflar: no mostrarlo como puntaje |
| `recordSale`, `recordRating` | `MARKETPLACE_ROLE` | sólo el marketplace |

`Merchant { status, completedSales, ratingCount, ratingSum, since, profileHash }`
- `status` sólo vale **2 `Approved`** o **4 `Suspended`**. Una wallet sin actividad da 2.
- `since` es el primer perfil o la primera venta; 0 = sin actividad.
- `profileHash` es `keccak256` de la URI; 0 = sin perfil.

| Evento | Cambio respecto de la V1 |
|---|---|
| `MerchantApplied(address indexed merchant, string profileURI)` | igual; ahora significa "perfil creado o cambiado" |
| `MerchantSuspended(address indexed merchant, bool suspended, address indexed by, string reasonURI)` | **topic distinto**: agrega `reasonURI` |
| `SaleRecorded(address indexed merchant, uint32 completedSales)` | igual |
| `Rated(address indexed merchant, uint8 score)` | igual |

Ya no existen `applyAsMerchant`, `reviewMerchant`, `MerchantReviewed`, `NotMerchant`, `NotPending` ni `AlreadyRegistered` en el registro.

Errores: `ZeroAddress()`, `InvalidUri()`, `InvalidScore(uint8)`, `AccountSuspended(address)`, `NotSuspended(address)`, `SelfReview()`.

**Vendedores sin perfil:** pueden no emitir ningún evento del registro antes de publicar. El índice debe crear al vendedor desde `ListingCreated`.

### Catálogo y marketplace con este registro
- `createListing` y `createEdition` de una wallet suspendida revierten con `NotMerchant(address)`; comprarle, con `ListingNotAvailable(uint256)`.
- Publicar con el id de pago 2 revierte con `PaymentNotAccepted(2)`.
- `createListing(kind, paymentId, price, stock, metadataURI, hasProduct, productTokenId, expectLiving)` y `updateListing(listingId, price, expectedStock, stock, metadataURI)` llevan parámetros nuevos respecto del catálogo V1.
- El contrato acepta servicios, metadata antigua y artículos ocultos: filtrarlos es tarea del índice.
- Referencias en la cadena: `markShipped(id, "toklean:entrega/<id>")` y `openDispute(id, "toklean:disputa/<categoría>")`.

---

## Fase 2: `P2PEscrow`

### Enumeraciones
| | 0 | 1 | 2 | 3 | 4 | 5 |
|---|---|---|---|---|---|---|
| `Side` | `Sell` | `Buy` | | | | |
| `OfferStatus` | `Active` | `Paused` | `Closed` | | | |
| `TradeStatus` | `AwaitingPayment` | `Paid` | `Disputed` | `Released` | `Cancelled` | `Resolved` |

Los estados 0 a 2 de una operación están abiertos; 3 a 5 son finales.

### Estructuras
`getOffer(uint256) → Offer`
| Campo | Tipo | Nota |
|---|---|---|
| `maker` | address | |
| `side`, `status` | uint8 | |
| `paymentWindow` | uint32 | 1.800 a 86.400 segundos |
| `remaining` | uint128 | TKLN (wei) por tomar. Puede ser 0 con la oferta `Active`: mostrarla como agotada |
| `priceMilli` | uint96 | milésimas de peso por TKLN entero (1.000 pesos = `1000000`) |
| `minClp`, `maxClp` | uint64 | pesos enteros |
| `payoutCommitment` | bytes32 | 0 en ofertas de compra |

`getTrade(uint256) → Trade`
| Campo | Tipo | Nota |
|---|---|---|
| `buyer`, `seller` | address | el comprador es quien paga pesos |
| `clp` | uint64 | pesos enteros pactados |
| `status` | uint8 | |
| `deadline` | uint64 | en 0 y 1, límite para pagar; en `Disputed`, desde cuándo puede actuar el escalamiento |
| `tkln` | uint128 | wei retenidos |
| `offerId` | uint128 | |
| `payoutCommitment` | bytes32 | siempre presente |
| `receiptCommitment` | bytes32 | 0 hasta `markPaid` |

### Ofertas
| Función | Quién | Condiciones |
|---|---|---|
| `createOffer(uint8 side, uint128 amount, uint96 priceMilli, uint64 minClp, uint64 maxClp, uint32 paymentWindow, bytes32 payoutCommitment) → offerId` | no suspendida | `Sell` deposita `amount` y exige compromiso; `Buy` no deposita y exige compromiso **0** |
| `takeOffer(uint256 offerId, uint64 clp, bytes32 payoutCommitment) → tradeId` | no suspendida, distinta del creador | sobre `Sell`: compromiso **0**; sobre `Buy`: quien toma deposita y manda su compromiso |
| `setOfferPaused(uint256 offerId, bool paused)` | creador | |
| `closeOffer(uint256 offerId)` | creador | definitivo; acredita lo no tomado |

`tkln = clp * 10^21 / priceMilli`, hacia abajo. Quien deposita necesita antes `token.setApprovalForAll(p2p, true)`.

### Operaciones
| Función | Quién | Desde | Hacia |
|---|---|---|---|
| `markPaid(uint256 tradeId, bytes32 receiptCommitment)` | comprador | 0 | `Paid` |
| `release(uint256 tradeId)` | vendedor | 0, 1, 2 | `Released`; todo al comprador |
| `cancelTrade(uint256 tradeId)` | comprador | 0, 1, 2 | `Cancelled` |
| `cancelExpired(uint256 tradeId)` | cualquiera, con `block.timestamp >= deadline` | 0 | `Cancelled` |
| `openDispute(uint256 tradeId)` | comprador o vendedor | 1 | `Disputed` |
| `resolve(uint256 tradeId, uint256 buyerBps, string rulingURI)` | `ARBITER_ROLE`; también `ESCALATION_ROLE` desde `deadline` (14 días) | 2 | `Resolved` |
| `withdraw(address account)` | cualquiera; paga a `account` | | |

Al cancelar, los TKLN vuelven a `remaining` si la oferta es de venta y no está cerrada. En otro caso pasan a `claimable[seller]`. En ofertas de compra **no** se repone `remaining`.

Otras vistas: `offerCount()`, `tradeCount()`, `claimable(address)`, `unpaidTrades(address)`, `maxClpPerTrade()`, `maxUnpaidTrades()`, `paused()`, `token()`, `registry()`, `hasRole(bytes32,address)`.

Administración: `setLimits(uint64 maxClpPerTrade, uint32 maxUnpaidTrades)` con `PARAMETERS_ROLE`; `pause()` y `unpause()` con `PAUSER_ROLE`.

### Eventos
Dicen **qué cambió**; el detalle se relee del contrato.

| Evento | Qué releer |
|---|---|
| `OfferCreated(uint256 indexed offerId, address indexed maker, uint8 side, uint256 amount)` | `getOffer`; `amount` es el monto inicial y **sólo está aquí** |
| `OfferStatusChanged(uint256 indexed offerId, uint8 status)` | `getOffer` |
| `TradeOpened(uint256 indexed tradeId, uint256 indexed offerId, address indexed buyer, address seller, uint256 tkln)` | `getTrade` y `getOffer(offerId)` |
| `TradeStatusChanged(uint256 indexed tradeId, uint8 status, address indexed by)` | `getTrade`; con `Cancelled`, también `getOffer(trade.offerId)` |
| `DisputeResolved(uint256 indexed tradeId, uint256 buyerBps, string rulingURI)` | reparto y acta, que **sólo están aquí**; va tras el `TradeStatusChanged` con `Resolved` |
| `Withdrawn(address indexed account, uint256 amount)` | `claimable(account)` |
| `LimitsUpdated(uint64 maxClpPerTrade, uint32 maxUnpaidTrades)` | límites |

No hay evento propio de pago, liberación, cancelación ni disputa: se distinguen por `status`. La hora de cada cambio es la del bloque.

`seller` no está indexado en `TradeOpened`. El historial de una wallet sale del índice, no de filtrar logs.

### Errores
Ninguno lleva argumentos salvo `MainnetNotAllowed(uint256 chainId)`.

| Error | Cuándo |
|---|---|
| `AccountSuspended` | quien crea, quien toma o el creador de la oferta está suspendido |
| `ZeroAmount` | monto o precio 0, o los pesos no alcanzan para 1 wei |
| `InvalidLimits` | mínimo 0, mínimo > máximo, sobre el límite global o pesos fuera de rango |
| `InvalidWindow` | plazo fuera de 30 minutos a 24 horas |
| `InvalidCommitment` | falta un compromiso, o sobra donde debe ir 0 |
| `OfferNotAvailable` | oferta pausada o cerrada |
| `InsufficientOffer` | se piden más TKLN de los disponibles |
| `SelfTrade` | el creador toma su oferta |
| `TooManyOpenTrades` | el **comprador** ya tiene el máximo sin pagar; en ofertas de compra es el creador |
| `InvalidTradeStatus` | la acción no vale en ese estado |
| `TooEarly` | aún no vence el plazo de pago o de escalamiento |
| `NotMaker`, `NotBuyer`, `NotSeller`, `NotParty` | cuenta equivocada |
| `ArbiterIsParty` | quien resuelve es comprador o vendedor |
| `InvalidBps`, `InvalidUri` | reparto sobre 10.000 o acta inválida |
| `UnknownOffer`, `UnknownTrade` | id inexistente |
| `RoleConflict` | la cuenta reuniría `ARBITER_ROLE` y `ESCALATION_ROLE` |
| `NothingToWithdraw`, `DirectTransferNotAllowed`, `ZeroAddress` | |

De OpenZeppelin: `EnforcedPause()` y `AccessControlUnauthorizedAccount(address,bytes32)`. Del token, al depositar: `ERC1155MissingApprovalForAll` y `ERC1155InsufficientBalance`.

### Compromisos
El contrato sólo exige que no sean cero; **no conoce el formato**. Backend y web deben usar el mismo:

```
compromiso = keccak256(concat(sal, datos))
sal   = 32 bytes aleatorios, una por compromiso
datos = bytes UTF-8 del JSON exacto que se guarda cifrado (no volver a serializar)
```

La sal se guarda cifrada junto a los datos. En una oferta de venta, el mismo compromiso sirve para todas sus operaciones.

### Lo que la web debe cuidar
- **Plazo vencido:** ocultar los datos de cobro y no invitar a pagar. Cualquiera puede cancelar desde `deadline`, aunque el comprador haya transferido sin declararlo.
- Declarar el pago apenas se transfiere: es lo que impide la cancelación por vencimiento.
- `release` y `cancelTrade` son irreversibles. `cancelTrade` después de pagar devuelve los TKLN al vendedor.
- Terminar una operación no envía los TKLN: queda el paso `withdraw`.
- Un `Paid` sin disputa no vence nunca. Ofrecer la disputa a ambas partes.
- La pausa del contrato no impide terminar ni retirar; la del token sí detiene retiros y depósitos.
