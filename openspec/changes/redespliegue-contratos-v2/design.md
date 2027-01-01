# Design

## Context
Requiere contratos nuevos. La CI comprueba que `backend/src/generated/abis.ts` coincida con `src/`, y el backend y la web usan esos ABIs contra lo desplegado. Editar los contratos actuales rompería esa relación.

Gas de creación **medido** con `eth_estimateGas` del initcode en Sepolia, frente al tope de 16.777.216 por transacción. El coste real es de unos 1.600 a 1.660 gas por byte de runtime.

Bloque 12456236, 2027-01-01:

| Contrato | Bytes | Gas de creación | Margen |
|---|---|---|---|
| `TreeNFTV2` | 9.236 | 15.311.208 | 8,7 % |
| `RecyclingBatchNFTV2` | 9.911 | 16.363.733 | 2,5 % |
| `CleanupActionNFTV2` | 9.374 | 15.526.439 | 7,5 % |
| `ToKleanCatalogV2` | 9.895 | 16.322.707 | 2,7 % |
| `ToKleanGovernanceV2` | 8.280 | 13.470.738 | 19,7 % |
| `TreeLib` | 3.075 | 5.003.044 | 70,2 % |
| `BatchLib` | 3.926 | 6.329.874 | 62,3 % |
| `TreeMetadata` | 5.083 | 8.133.318 | 51,5 % |
| `BatchMetadata` | 5.503 | 8.787.657 | 47,6 % |
| `CleanupMetadata` | 3.781 | 6.103.862 | 63,6 % |

## Goals / Non-Goals

**Goals:**
- Corregir las cuatro causas con el cambio mínimo y pruebas.
- Mantener `main` coherente con lo desplegado.
- Que cada despliegue quepa en una transacción de Sepolia.

**Non-Goals:**
- Desplegar o migrar datos.

## Decisions
1. **Archivos nuevos en `src/v2/`**, copiando el contrato y cambiando solo lo necesario. Los actuales, sus ABIs y `gen-abis.mjs` no se tocan. Alternativa: editar en el sitio en una rama que no se fusiona; da un diff más limpio, pero obliga a mantener otra rama. Si el usuario la prefiere, solo cambia la ubicación.
2. **B1, destino fijado al publicar.** `createListing` consulta `getUnit` y guarda en `deliversToLiving` si la unidad estaba registrada. El vendedor pasa el destino que vio (`expectLiving`) y la publicación revierte si no coincide. `getListing` conserva su forma. Alternativa descartada: rechazar la publicación sin registro, porque bloquea a tiendas que no son el fabricante.
3. **B3, regla por acción.** Exige comité si la categoría ya lo exigía o si la propuesta ejecuta una acción. Sólo queda exenta `setParams` sobre la propia DAO, con mínimos en `_validate` (1 h, 1 día, 1 día, 1 %, 1 TKLN). Consecuencia: cambiar el APR del staking por votación pasará a necesitar comité.
4. **B6, evidencia única donde se acredita.** En árboles, que puede registrar cualquiera, se reserva al aprobar: así nadie bloquea el registro ajeno, a cambio de que pueda haber pendientes duplicados que el verificador debe comparar. Alternativas descartadas: reservar al plantar (un tercero puede ocupar el hash) y unicidad por cuenta (la misma evidencia acreditaría dos veces con dos cuentas). En lotes y jornadas, que sólo registran cuentas con rol, se reserva al registrar; para lotes hay liberación excepcional por un segundo verificador, sólo si el lote se rechazó antes de pesarse en el centro: después ya acreditó gramos. No se aplica a pasos posteriores.
5. **B12, stock esperado.** `updateListing` recibe el stock que la tienda vio y revierte si cambió. La reposición por reembolso devuelve unidades reales; satura en el máximo del tipo y el stock declarado tiene tope, para que nunca impida un reembolso.
6. **Cobro independiente de la entrega.** Si el pasaporte no se puede mover al terminar el pedido, queda en `pendingDelivery` y cualquiera lo entrega después; el destinatario ya está fijado.
7. **Reestructuración por tamaño.** El JSON de `tokenURI` pasa a contratos de metadata sin estado, y el historial y las validaciones de árboles y lotes a bibliotecas enlazadas. Lotes y limpiezas cortan la transferencia libre en la entrada; en lotes, aprobar revierte. `statusName` y `stageName` quedan en los contratos de metadata.
8. **Mismo control al despachar y al aceptar un lote.** Los requisitos del receptor, incluida la autorización para material peligroso, se comprueban en ambos pasos con los roles vigentes.

## Decisión pendiente del usuario
- **N2. Entrega directa de una unidad ya registrada.** Hoy, si el fabricante registró la unidad, la publicación sólo puede entregar en `LivingProduct`, aunque la tienda prefiera entregar al comprador. Opciones: mantenerlo, o permitir que la tienda elija la entrega directa. La segunda da autonomía al revendedor, pero ese comprador no obtiene el producto vivo ni las participaciones 90/10. No se cambia hasta que el usuario decida.

## Dependencias del despliegue futuro
- **Catálogo:** obliga a desplegar también `ToKleanMarketplace`, `ProductImpact` y `ProductNFT`, que lo fijan como inmutable. Se conservan registro de comercios, token y `LivingProduct`. El admin concede `MARKETPLACE_ROLE` y `MINTER_ROLE` al marketplace nuevo. Publicaciones y pedidos no migran: se cierran antes.
- **Gobernanza:** independiente. El admin concede `PARAMETERS_ROLE` del staking a la nueva y lo retira a la anterior.
- **Árboles y limpiezas:** independientes. Antes del NFT van su metadata y, en árboles, `TreeLib`.
- **Lotes:** `BatchLib`, `BatchMetadata` y el NFT arrastran `CircularProductNFT` y todo lo que depende de él, incluidos `LivingProduct` e `ImpactLedger`.
- Después: ABIs, `deployments/`, `wrangler.toml`, índice de logs y web (stock y destino esperados, entregas pendientes, aviso de árboles pendientes con la misma evidencia y documentos de registro sin fecha).

## Cierre de la V1 (obligatorio)
La unicidad es por contrato: la V2 no conoce las evidencias registradas en la V1. Para que una evidencia no acredite en ambas, el despliegue de árboles, lotes o limpiezas no se da por terminado sin estos pasos, en este orden:
1. **Inventario.** Cerrar o rechazar lo que esté en curso en la V1 y exportar las evidencias de registro de sus eventos: `TreePlanted`, `StepRecorded` con etapa `Collected` y `CampaignFinalized`.
2. **Retiro de roles en la V1**, antes de conceder los equivalentes en la V2: `VERIFIER_ROLE` en los tres contratos, `COLLECTOR_ROLE` en lotes y `ORGANIZER_ROLE` en limpiezas. Comprobar con `hasRole` cada cuenta que los haya recibido según `RoleGranted`.
3. **Árboles.** Plantar en la V1 no exige rol: retirar el verificador impide acreditar, no registrar. Para impedir también el registro hay que pausar el contrato, lo que bloquea además las transferencias; lo decide el usuario.
4. **Detección en la V2.** El índice compara cada evidencia nueva con las exportadas y avisa en la web. El verificador no aprueba un árbol ni finaliza una jornada con una evidencia de la V1; en lotes, el centro no lo acepta y un verificador lo rechaza. El control es operativo: el contrato no lo impone.
5. **Verificación.** Dejar constancia de las transacciones de retiro y de que ninguna evidencia aparece acreditada en ambas versiones.

Efecto en los lotes en curso (comprobado en `src/RecyclingBatchNFT.sol`): retirar `COLLECTOR_ROLE` y `VERIFIER_ROLE` **no** impide despachar, aceptar, clasificar, procesar ni consumir lotes ya registrados, porque esos pasos dependen de la custodia y de los roles de acopio, reciclador, fabricante y producto. Solo impide registrar lotes nuevos y que un verificador que no es el custodio los rechace; el custodio puede seguir rechazando el suyo. Un lote que siga abierto aún puede acreditar material en la V1; por eso el inventario y el cierre van primero. Detener también su avance exigiría retirar esos otros roles o pausar el contrato, y lo decide el usuario.

## Risks / Trade-offs
- **La unicidad por hash es débil sola:** los documentos actuales incluyen la fecha y su hash siempre cambia. La web deberá generarlos sin fecha, y aun así la misma foto con otros datos pasa. Sigue haciendo falta el verificador.
- La unicidad de árboles depende de que el verificador compare los pendientes con el mismo hash: si aprueba el equivocado, el contrato no permite revertirlo.
- Liberar la evidencia de un lote necesita dos verificadores distintos si lo rechazó uno de ellos. Un lote ya pesado en el centro nunca la libera, aunque el registro fuera erróneo.
- Márgenes de gas estrechos en lotes y catálogo: casi no admiten más código. Hay que volver a medir antes de desplegar.
- Un comprador que recibe el pasaporte directo no obtiene participaciones 90/10.
- El comité podrá frenar acciones externas de la DAO.
- **Amenazas a revisar:** `delegatecall` a las bibliotecas, reentrada, entregas pendientes y propuestas cuyo destino sea la propia gobernanza.
