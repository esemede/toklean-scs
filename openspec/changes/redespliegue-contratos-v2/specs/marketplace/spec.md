# Spec Delta

## MODIFIED Requirements

### Requirement: Gestión de publicaciones

Sólo el vendedor SHALL editar precio, stock y URI, pausar, reanudar o cerrar una publicación no cerrada. La edición MUST indicar el stock esperado y revertir si no es el vigente. Cerrar MUST devolver el NFT custodiado y MUST rechazarse para productos vinculados con pedidos abiertos.

#### Scenario: Cierre con pedido abierto

- **WHEN** el vendedor cierra un producto vinculado con `openOrders` mayor que cero
- **THEN** revierte con `HasOpenOrders`

#### Scenario: Stock de producto vinculado

- **WHEN** el vendedor intenta cambiar el stock de un producto vinculado
- **THEN** revierte con `ProductStockMustBeOne`

#### Scenario: Compra antes de la edición

- **WHEN** el vendedor edita esperando 10 unidades y una compra dejó 7
- **THEN** revierte con `StockChanged` y la publicación no cambia

#### Scenario: Reembolso tras editar

- **WHEN** hay 3 unidades en pedidos pagados, el vendedor edita el stock de 7 a 8 y los 3 pedidos se reembolsan sin envío
- **THEN** el stock queda en 11
