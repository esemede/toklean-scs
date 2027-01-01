# Spec Delta

## MODIFIED Requirements

### Requirement: Entrega del pasaporte

Al publicar un pasaporte, el catálogo SHALL fijar su destino: `LivingProduct` si está configurado y la unidad ya está registrada; en otro caso, el comprador. El vendedor MUST indicar el destino que espera. Al completarse la venta o entregarse por disputa, el pasaporte MUST ir a ese destino, aunque la unidad se registre después.

#### Scenario: Venta completada

- **WHEN** el comprador confirma un pedido cuyo pasaporte tenía la unidad registrada al publicarse
- **THEN** el pasaporte pasa a `LivingProduct`

#### Scenario: Unidad no registrada

- **WHEN** el comprador confirma un pedido cuyo pasaporte no tenía unidad registrada al publicarse
- **THEN** el pasaporte pasa a la cuenta del comprador

#### Scenario: Registro posterior a la publicación

- **WHEN** el fabricante registra la unidad después de publicarse y el pedido se completa
- **THEN** el pasaporte pasa a la cuenta del comprador

#### Scenario: Destino distinto del esperado

- **WHEN** el vendedor publica esperando un destino y el registro de la unidad lo cambió
- **THEN** revierte con `PassportDestinationChanged` y el pasaporte sigue siendo suyo

## ADDED Requirements

### Requirement: Entrega pendiente del pasaporte

Si el pasaporte no se puede mover al terminar el pedido, el cobro MUST completarse y la entrega SHALL quedar pendiente, con el mismo destino, hasta que alguien llame a `completeDelivery`.

#### Scenario: Pasaportes en pausa

- **WHEN** se completa un pedido con `CircularProductNFT` en pausa
- **THEN** el vendedor cobra, `pendingDelivery` guarda el destino y `completeDelivery` lo entrega al reanudar

### Requirement: Coherencia de LivingProduct

`setLiving` MUST rechazar un `LivingProduct` que use un contrato de pasaportes distinto del catálogo.

#### Scenario: Pasaportes distintos

- **WHEN** el admin configura un `LivingProduct` de otros pasaportes
- **THEN** revierte con `LivingMismatch`
