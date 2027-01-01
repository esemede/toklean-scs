# Spec Delta

## MODIFIED Requirements

### Requirement: Entrega del pasaporte

Al publicar un pasaporte, el catálogo SHALL fijar su destino: `LivingProduct` si está configurado y la unidad ya está registrada; en otro caso, el comprador. Al completarse la venta o entregarse por disputa, el pasaporte MUST ir a ese destino, aunque la unidad se registre después.

#### Scenario: Venta completada

- **WHEN** el comprador confirma un pedido cuyo pasaporte tenía la unidad registrada al publicarse
- **THEN** el pasaporte pasa a `LivingProduct`

#### Scenario: Unidad no registrada

- **WHEN** el comprador confirma un pedido cuyo pasaporte no tenía unidad registrada al publicarse
- **THEN** el pasaporte pasa a la cuenta del comprador

#### Scenario: Registro posterior a la publicación

- **WHEN** el fabricante registra la unidad después de publicarse y el pedido se completa
- **THEN** el pasaporte pasa a la cuenta del comprador y el fabricante no puede reclamarlo
