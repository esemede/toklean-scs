# Design

## Context
Requiere contratos nuevos. La CI comprueba que `backend/src/generated/abis.ts` coincida con `src/`, y el backend y la web usan esos ABIs contra lo desplegado. Editar los contratos actuales rompería esa relación.

Tamaño de los contratos desplegados (medido en Sepolia el 2027-01-01) y gas de despliegue **calculado** con 1.542 gas/byte (`docs/GUIA-PROYECTO.md`), frente al tope de 16.777.216 por transacción en Sepolia:

| Contrato | Bytes | Gas calculado | ¿Cabe? |
|---|---|---|---|
| `ToKleanCatalog` | 8.536 | 13,2 M | Sí |
| `ToKleanGovernance` | 7.809 | 12,0 M | Sí |
| `CleanupActionNFT` | 12.798 | 19,7 M | No |
| `TreeNFT` | 14.531 | 22,4 M | No |
| `RecyclingBatchNFT` | 18.336 | 28,3 M | No |

## Goals / Non-Goals

**Goals:**
- Corregir las cuatro causas con el cambio mínimo y pruebas.
- Mantener `main` coherente con lo desplegado.

**Non-Goals:**
- Reducir los contratos de impacto para que quepan en Sepolia.

## Decisions
1. **Archivos nuevos en `src/v2/`**, copiando el contrato y cambiando solo lo necesario. Los actuales, sus ABIs y `gen-abis.mjs` no se tocan. Alternativa: editar en el sitio en una rama que no se fusiona; da un diff más limpio, pero obliga a mantener otra rama. Si el usuario la prefiere, solo cambia la ubicación.
2. **B1, destino fijado al publicar.** `createListing` consulta `getUnit` y guarda en un mapa aparte si la unidad estaba registrada. Al entregar, va a `LivingProduct` solo en ese caso; si no, al comprador. No se decide al entregar: el fabricante podría registrar una llave propia entre la compra y la entrega. `getListing` conserva su forma. Alternativa descartada: rechazar la publicación, porque bloquea a tiendas que no son el fabricante.
3. **B3, regla por acción.** Exige comité si la categoría ya lo exigía, o si hay destino y no es la propia gobernanza. Los parámetros de la DAO siguen siendo decisión de los votantes. Consecuencia: cambiar el APR del staking por votación pasará a necesitar comité.
4. **B6, evidencia de registro única por contrato**, en `plant`, `registerCollection` y `finalizeCampaign`. Un componente común guarda hash y registro que lo usó. No se aplica a pasos posteriores: una guía de pesaje puede cubrir varios lotes. Al rechazar un árbol se libera su evidencia, para poder corregir el registro; en lotes rechazados no se libera.
5. **B12, stock esperado.** `updateListing` recibe el stock que la tienda vio y revierte si cambió. La reposición por reembolso no cambia: devuelve unidades reales.

## Dependencias del despliegue futuro
- **Catálogo:** obliga a desplegar también `ToKleanMarketplace`, `ProductImpact` y `ProductNFT`, que lo fijan como inmutable. Se conservan registro de comercios, token y `LivingProduct`. El admin concede `MARKETPLACE_ROLE` y `MINTER_ROLE` al marketplace nuevo. Publicaciones y pedidos no migran: se cierran antes.
- **Gobernanza:** independiente. El admin concede `PARAMETERS_ROLE` del staking a la nueva y lo retira a la anterior.
- **Árboles y limpiezas:** independientes, pero hoy no caben en Sepolia.
- **Lotes:** arrastran `CircularProductNFT` y todo lo que depende de él.
- Después: ABIs, `deployments/`, `wrangler.toml`, índice de logs y web (stock esperado, destino del pasaporte y documentos de registro sin fecha).

## Risks / Trade-offs
- **La unicidad por hash es débil sola:** los documentos actuales incluyen la fecha y su hash siempre cambia. La web deberá generarlos sin fecha, y aun así la misma foto con otros datos pasa. Sigue haciendo falta el verificador.
- Un tercero puede copiar el hash de un árbol antes de que se confirme y hacerlo revertir; quien planta vuelve a intentarlo con otro documento.
- Un comprador que recibe el pasaporte directo no obtiene participaciones 90/10.
- El comité podrá frenar acciones externas de la DAO.
- **Amenazas a revisar:** que la entrega nunca bloquee el cobro, reentrada, y propuestas cuyo destino sea la propia gobernanza.
