# Spec Delta

## MODIFIED Requirements

### Requirement: Creación de publicaciones

`ToKleanCatalog.createListing` SHALL permitirlo sólo a comercios aprobados, con precio y stock mayores que cero, stock de hasta 1.000.000 de unidades, medio de pago aceptado (TKN=1 y REC=2 por defecto) y URI de 1 a 256 bytes, sin pausa activa.

#### Scenario: Publicación válida

- **WHEN** un comercio aprobado publica con precio, stock y URI válidos
- **THEN** se crea la publicación Active y se emite `ListingCreated`

#### Scenario: Pago no habilitado

- **WHEN** se publica con un id de pago no aceptado
- **THEN** revierte con `PaymentNotAccepted`

#### Scenario: Stock sobre el tope

- **WHEN** se publica o se edita con más de 1.000.000 de unidades
- **THEN** revierte con `StockTooHigh`

### Requirement: Reembolsos

El comprador SHALL poder reembolsarse un pedido Paid vencido el plazo de envío (7 días). El vendedor SHALL poder devolver todo el pago en Paid o Shipped. El stock MUST reponerse sólo si aún no se había enviado, y reponerlo MUST NOT impedir el reembolso, sea cual sea el stock declarado.

#### Scenario: Sin envío a tiempo

- **WHEN** pasan 7 días sin envío y el comprador llama `refundUnshipped`
- **THEN** recupera el monto en `claimable` y el stock vuelve

#### Scenario: Devolución con envío

- **WHEN** el vendedor reembolsa un pedido Shipped de producto vinculado
- **THEN** el pago vuelve al comprador y el NFT sigue en custodia con stock 0

#### Scenario: Stock editado al máximo

- **WHEN** el vendedor editó el stock al tope después de la compra y el comprador se reembolsa
- **THEN** recupera el monto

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
