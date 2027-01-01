# marketplace Specification

## Purpose

Marketplace sostenible en Sepolia: registro y personalización de tiendas, catálogo, pedidos con pago en escrow, disputas, reembolsos, comisiones y reputación, con contratos inmutables como fuente de verdad y un índice de lectura en el backend.

## Requirements

### Requirement: Postulación de comercios

`ToKleanMerchantRegistry.applyAsMerchant` SHALL dejar la cuenta en estado Pending sólo si no está registrada o fue rechazada, guardando el hash del perfil. La URI MUST tener de 1 a 256 bytes.

#### Scenario: Nueva postulación

- **WHEN** una cuenta sin registro envía una URI válida
- **THEN** queda Pending y se emite `MerchantApplied`

#### Scenario: Postulación repetida

- **WHEN** una cuenta Pending, Approved o Suspended vuelve a postular
- **THEN** la transacción revierte con `AlreadyRegistered`

### Requirement: Aprobación y suspensión

Sólo `MERCHANT_ADMIN_ROLE` SHALL aprobar o rechazar comercios Pending, suspender Approved y reintegrar Suspended. La suspensión MUST impedir publicar y comprar sus publicaciones, sin detener los pedidos abiertos.

#### Scenario: Rechazo y reintento

- **WHEN** el administrador rechaza un comercio pendiente
- **THEN** queda Rejected y puede volver a postular

#### Scenario: Comercio suspendido

- **WHEN** alguien intenta comprar una publicación de un comercio suspendido
- **THEN** `reserve` revierte con `ListingNotAvailable`

### Requirement: Personalización de la tienda

El perfil `toklean.merchant/1` SHALL admitir nombre (1-80), descripción (1000), país ISO alfa-2, logo, banner, sitio https, contacto, lema (120), hasta 5 enlaces https y políticas de envío y devolución (600), y MUST rechazar campos desconocidos. Un comercio Pending o Approved SHALL cambiarlo con `updateProfile`.

#### Scenario: Edición de tienda

- **WHEN** un comercio aprobado guarda un perfil con lema y banner
- **THEN** se sube la metadata, se envía `updateProfile` y la ficha pública los muestra tras indexar

#### Scenario: Campo no permitido

- **WHEN** el perfil incluye una propiedad no definida
- **THEN** el backend responde 422 `invalid_metadata`

### Requirement: Subidas firmadas

El backend SHALL exigir la cabecera `ToKlean <dirección>.<timestamp>.<firma>` (ventana de 300 s, hash del cuerpo) para subir imágenes (PNG, JPEG o WebP por bytes reales, máx. 2 MB) y metadata (máx. 32 KB). La metadata de publicación MUST provenir de un comercio aprobado.

#### Scenario: Imagen SVG

- **WHEN** se sube un archivo que no es PNG, JPEG ni WebP
- **THEN** responde 415 `unsupported_media`

#### Scenario: Publicación sin aprobación

- **WHEN** una cuenta no aprobada sube metadata `kind=listing`
- **THEN** responde 403 `not_merchant`

### Requirement: Creación de publicaciones

`ToKleanCatalog.createListing` SHALL permitirlo sólo a comercios aprobados, con precio y stock mayores que cero, medio de pago aceptado (TKN=1 y REC=2 por defecto) y URI de 1 a 256 bytes, sin pausa activa.

#### Scenario: Publicación válida

- **WHEN** un comercio aprobado publica con precio, stock y URI válidos
- **THEN** se crea la publicación Active y se emite `ListingCreated`

#### Scenario: Pago no habilitado

- **WHEN** se publica con un id de pago no aceptado
- **THEN** revierte con `PaymentNotAccepted`

### Requirement: Custodia del producto limpio

Una publicación con pasaporte SHALL exigir tipo Product, stock 1 y un `CircularProductNFT` propio y Certified, y MUST dejarlo en custodia del catálogo. Si pierde la certificación, la compra MUST revertir.

#### Scenario: Custodia

- **WHEN** el vendedor publica con su pasaporte certificado
- **THEN** el NFT pasa al catálogo y `isCleanVerified` es verdadero

#### Scenario: Certificación revocada

- **WHEN** se intenta comprar tras revocar el pasaporte
- **THEN** revierte con `ProductNotCertified`

### Requirement: Gestión de publicaciones

Sólo el vendedor SHALL editar precio, stock y URI, pausar, reanudar o cerrar una publicación no cerrada. Cerrar MUST devolver el NFT custodiado y MUST rechazarse para productos vinculados con pedidos abiertos.

#### Scenario: Cierre con pedido abierto

- **WHEN** el vendedor cierra un producto vinculado con `openOrders` mayor que cero
- **THEN** revierte con `HasOpenOrders`

#### Scenario: Stock de producto vinculado

- **WHEN** el vendedor intenta cambiar el stock de un producto vinculado
- **THEN** revierte con `ProductStockMustBeOne`

### Requirement: Compra en escrow

`buy` SHALL reservar stock y transferir precio por cantidad al contrato, dejando el pedido Paid con plazo de envío y la comisión vigente fijada. MUST rechazar cantidad cero, autocompra, stock insuficiente, publicación no activa y precio mayor que `maxUnitPrice`.

#### Scenario: Compra correcta

- **WHEN** un comprador con saldo y aprobación compra una unidad
- **THEN** se crea el pedido Paid y se emite `OrderCreated`

#### Scenario: Precio cambiado

- **WHEN** el precio sube por encima de `maxUnitPrice` antes de ejecutarse
- **THEN** revierte con `PriceTooHigh`

### Requirement: Envío y liberación del pago

El vendedor SHALL marcar Shipped un pedido Paid con URI de 1 a 256 bytes, iniciando la ventana de confirmación (14 días). El comprador SHALL poder confirmar desde Paid o Shipped; vencida la ventana, cualquiera SHALL poder liberar un pedido Shipped.

#### Scenario: Confirmación

- **WHEN** el comprador confirma la recepción
- **THEN** el pedido queda Completed, se acredita al vendedor menos la comisión y se cuenta la venta

#### Scenario: Liberación anticipada

- **WHEN** un tercero llama `releaseAfterTimeout` antes del plazo
- **THEN** revierte con `TooEarly`

### Requirement: Reembolsos

El comprador SHALL poder reembolsarse un pedido Paid vencido el plazo de envío (7 días). El vendedor SHALL poder devolver todo el pago en Paid o Shipped. El stock MUST reponerse sólo si aún no se había enviado.

#### Scenario: Sin envío a tiempo

- **WHEN** pasan 7 días sin envío y el comprador llama `refundUnshipped`
- **THEN** recupera el monto en `claimable` y el stock vuelve

#### Scenario: Devolución con envío

- **WHEN** el vendedor reembolsa un pedido Shipped de producto vinculado
- **THEN** el pago vuelve al comprador y el NFT sigue en custodia con stock 0

### Requirement: Disputas

El comprador SHALL poder disputar un pedido Shipped antes de vencer la confirmación. Sólo `ARBITER_ROLE` SHALL resolverlo, repartiendo 0-10000 pb al comprador y decidiendo el NFT. Sin resolución en 30 días, el comprador SHALL poder recuperar todo.

#### Scenario: Resolución parcial

- **WHEN** el árbitro resuelve con 5000 pb
- **THEN** el comprador recibe la mitad y el vendedor el resto menos comisión, con estado Resolved

#### Scenario: Árbitro inactivo

- **WHEN** vence la ventana y el comprador llama `claimDisputeTimeout`
- **THEN** recupera el monto total y el pedido queda Refunded

#### Scenario: Disputa tardía

- **WHEN** el comprador disputa tras vencer la confirmación
- **THEN** revierte con `TooLate`

### Requirement: Comisiones y retiros

Los pagos SHALL acumularse en `claimable` y retirarse con `withdraw`, ejecutable por cualquiera y siempre hacia el dueño. La comisión MUST calcularse con la tasa guardada al comprar, con tope del 10 %, y acreditarse a la tesorería.

#### Scenario: Retiro

- **WHEN** se llama `withdraw(vendedor, id)` con saldo acreditado
- **THEN** los tokens van al vendedor y el saldo queda en cero

#### Scenario: Sin saldo

- **WHEN** se llama `withdraw` sin saldo
- **THEN** revierte con `NothingToWithdraw`

### Requirement: Recompensa POR

Al completar la venta de un producto vinculado, el marketplace SHALL intentar emitir POR al comprador por `porBps` del monto (tope 50 %). Un fallo de emisión MUST NOT bloquear el cobro.

#### Scenario: Emisión correcta

- **WHEN** se completa un pedido de producto vinculado con permiso de emisión
- **THEN** se emite `PorRewarded` con `minted` verdadero

#### Scenario: Emisión fallida

- **WHEN** el marketplace no puede emitir
- **THEN** el pedido se completa y `minted` es falso

### Requirement: Valoraciones

El comprador SHALL poder valorar de 1 a 5 una sola vez cada pedido Completed; el registro MUST acumular suma y cantidad del vendedor.

#### Scenario: Valoración válida

- **WHEN** el comprador valora con 5 un pedido completado
- **THEN** se emite `Rated` y cambia el promedio

#### Scenario: Segunda valoración

- **WHEN** vuelve a valorar el mismo pedido
- **THEN** revierte con `AlreadyRated`

### Requirement: Parámetros administrables

`PARAMETERS_ROLE` SHALL cambiar comisión, POR, tesorería y ventanas sólo dentro de envío 1-30 días, confirmación 3-60 y resolución 7-90. Los cambios MUST NOT alterar la comisión ni el POR de pedidos existentes.

#### Scenario: Ventana fuera de rango

- **WHEN** se configura un envío de 31 días
- **THEN** revierte con `InvalidWindow`

### Requirement: Pausa de emergencia

La pausa del catálogo SHALL bloquear publicar y comprar, y MUST NOT bloquear envío, liberación, reembolso, disputa ni retiro.

#### Scenario: Compra en pausa

- **WHEN** alguien compra con el catálogo pausado
- **THEN** la compra revierte

#### Scenario: Confirmación en pausa

- **WHEN** el comprador confirma un pedido abierto con la pausa activa
- **THEN** el pedido se completa

### Requirement: Índice y catálogo por API

El backend SHALL releer del contrato lo que los eventos marquen como cambiado, esperando 2 confirmaciones, y servir publicaciones, comercios, pedidos y estadísticas. La metadata MUST aceptarse sólo si coincide con el hash on-chain y cumple el esquema.

#### Scenario: Búsqueda

- **WHEN** se consulta `/v1/listings` con texto, categoría y precio
- **THEN** devuelve sólo coincidencias, por defecto las comprables, con un límite máximo de 50

#### Scenario: Metadata inválida

- **WHEN** la metadata descargada no cumple el esquema
- **THEN** la publicación queda `invalid` y no aparece en el listado

### Requirement: Cuentas de prueba ocultas

Las cuentas de `HIDDEN_ACCOUNTS` MUST excluirse de los listados de publicaciones y comercios y de las estadísticas, sin cambiar la cadena ni las consultas por id o por cuenta.

#### Scenario: Estadísticas

- **WHEN** una cuenta oculta tiene ventas
- **THEN** `/v1/stats` no las suma y `/v1/listings/:id` sigue respondiendo

### Requirement: Liberación automática opcional

El keeper SHALL liberar pedidos vencidos o enviar fondos acreditados sólo si hay clave y el modo correspondiente está activado; en la configuración desplegada ambos MUST estar apagados por defecto.

#### Scenario: Keeper apagado

- **WHEN** vence la confirmación con `KEEPER_AUTO_RELEASE=false`
- **THEN** el pedido sigue Shipped hasta que alguien envíe la transacción

### Requirement: Edición sin pérdida de datos
Al guardar una edición desde la aplicación, la metadata nueva SHALL conservar sin cambios los campos entregados por la API que la tienda no modificó, incluidas imágenes adicionales, condición, CO2e estimado y certificaciones. Si una imagen entregada no se puede conservar, MUST NOT enviarse la transacción. Limitación conocida: las imágenes adicionales que la API omite por su origen no llegan a la aplicación y se pierden sin aviso al cambiar los textos o la producción.

#### Scenario: Cambio de descripción
- **WHEN** la tienda cambia solo la descripción de una publicación con tres imágenes, condición y certificaciones
- **THEN** la metadata nueva difiere de la anterior solo en la descripción

#### Scenario: Imagen no recuperable
- **WHEN** una de las imágenes no se puede convertir en una URI permitida
- **THEN** la edición se detiene con un mensaje y la publicación no cambia

#### Scenario: Cambio de precio o stock
- **WHEN** la tienda cambia solo el precio o el stock
- **THEN** se reutiliza la URI vigente y no se sube metadata nueva

### Requirement: Stock vigente al editar
Antes de pedir la firma de una edición, la aplicación SHALL releer el stock on-chain. Si la tienda no lo cambió, MUST enviar el vigente; si lo cambió y el vigente difiere del mostrado, MUST detenerse y mostrar el valor nuevo.

#### Scenario: Venta mientras se edita el precio
- **WHEN** se venden 3 de 10 unidades mientras la tienda edita solo el precio
- **THEN** la edición se envía con stock 7

#### Scenario: Venta mientras se edita el stock
- **WHEN** la tienda escribe un stock nuevo y el stock on-chain cambió desde que abrió el formulario
- **THEN** no se pide firma y se muestra el stock vigente

#### Scenario: Pedidos abiertos
- **WHEN** la publicación tiene pedidos abiertos
- **THEN** el formulario aclara que el stock son unidades disponibles y que un reembolso antes del envío las repone

### Requirement: Retiro de saldo en POR
El panel de retiro SHALL mostrar y permitir retirar el saldo acreditado en TKLN, REC y POR.

#### Scenario: Saldo en POR
- **WHEN** una cuenta tiene saldo acreditado en POR
- **THEN** ve el monto y puede retirarlo

### Requirement: Origen del banner
El backend MUST rechazar la metadata de una tienda cuyo banner esté en un host no permitido, con la misma regla que el logo.

#### Scenario: Banner en un host ajeno
- **WHEN** se sube un perfil con un banner en un host no permitido
- **THEN** responde 422 `invalid_media_uri` y no se guarda
