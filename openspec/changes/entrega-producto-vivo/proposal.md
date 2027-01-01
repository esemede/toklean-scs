# Proposal

## Why
Al completarse la venta, el pasaporte va siempre a `LivingProduct` (`ToKleanCatalog.finish`; `living()` medido en Sepolia el 2027-01-01). Si el fabricante no activó la unidad, el comprador no recibe participaciones ni QR, y el fabricante aún puede registrar una llave propia y reclamarlas. Además, la interfaz promete que el pasaporte "viaja" al comprador, lo que no ocurre. Cubre B1 (mitigación) y B2.

## What Changes
- La web deja de ofrecer publicar y comprar un pasaporte cuya unidad viva no está activada, y explica quién debe activarla.
- El fabricante ve qué pasaportes ya vendidos siguen sin activar; el comprador ve el estado en su pedido.
- Los textos dicen lo que ocurre: el pasaporte queda en custodia y el comprador recibe el 90 % de las participaciones al reclamar con el QR.

**Material o residuo:** cualquier producto circular con pasaporte.
**Ley REP:** sin efecto. El registro no reemplaza las obligaciones del productor (Ley 20.920).
**Fuera de alcance:** la corrección en contrato (`redespliegue-contratos-v2`), reemplazar llaves, sacar pasaportes de la custodia y avisos por correo.

## Capabilities

### New Capabilities

Ninguna.

### Modified Capabilities
- `producto-vivo`: condiciones para publicar y comprar desde la web, avisos tras la venta y textos de entrega.

## Impact
- Solo `toklean-front`: publicación, compra, pedidos, activación y textos es/en.
- Sin contratos ni backend. Publicable ahora.
- Sin afectados hoy: los 2 pasaportes emitidos siguen en poder del fabricante y ninguno tiene unidad activada (medido el 2027-01-01).
