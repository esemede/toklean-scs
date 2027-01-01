# Spec Delta

## REMOVED Requirements

### Requirement: Postulación de comercios

**Reason**: cualquier wallet no suspendida puede vender; no hay postulación.
**Migration**: el perfil se crea con `updateProfile`, sin aprobación. Los comercios de la V1 no migran.

### Requirement: Aprobación y suspensión

**Reason**: se elimina la aprobación previa.
**Migration**: la suspensión pasa a "Suspensión de wallets"; la moderación por publicación, a "Denuncias y moderación".

## MODIFIED Requirements

### Requirement: Personalización de la tienda

El perfil `toklean.merchant/1` SHALL ser opcional para vender y admitir nombre (1-80), descripción (1000), país ISO alfa-2, logo, banner, sitio https, contacto, lema (120), hasta 5 enlaces https y políticas de envío y devolución (600), y MUST rechazar campos desconocidos. Toda wallet no suspendida SHALL crearlo y cambiarlo con `updateProfile`.

#### Scenario: Vender sin perfil

- **WHEN** una wallet sin perfil publica un artículo válido
- **THEN** la publicación aparece con su dirección abreviada como vendedor

#### Scenario: Edición de tienda

- **WHEN** una wallet no suspendida guarda un perfil con lema y banner
- **THEN** se sube la metadata, se envía `updateProfile` y la ficha pública los muestra tras indexar

#### Scenario: Campo no permitido

- **WHEN** el perfil incluye una propiedad no definida
- **THEN** el backend responde 422 `invalid_metadata`

### Requirement: Subidas firmadas

El backend SHALL exigir la cabecera `ToKlean <dirección>.<timestamp>.<firma>` (ventana de 300 s, hash del cuerpo) para subir imágenes (PNG, JPEG o WebP por bytes reales, máx. 2 MB) y metadata (máx. 32 KB). La metadata de publicación MUST rechazarse si la wallet está suspendida.

#### Scenario: Imagen SVG

- **WHEN** se sube un archivo que no es PNG, JPEG ni WebP
- **THEN** responde 415 `unsupported_media`

#### Scenario: Publicación sin aprobación

- **WHEN** una wallet no suspendida, sin aprobación de nadie, sube metadata `kind=listing` válida
- **THEN** se acepta

#### Scenario: Wallet suspendida

- **WHEN** una wallet suspendida sube metadata `kind=listing`
- **THEN** responde 403 `seller_suspended`

### Requirement: Creación de publicaciones

El catálogo SHALL permitir `createListing` a toda wallet no suspendida, sin aprobación previa, con precio y stock mayores que cero, stock de hasta 1.000.000 de unidades, medio de pago aceptado y URI de 1 a 256 bytes, sin pausa activa. El único medio de pago aceptado MUST ser TKLN (id 1).

#### Scenario: Publicación válida

- **WHEN** una wallet que nunca interactuó con ToKlean publica con precio, stock y URI válidos
- **THEN** se crea la publicación Active y se emite `ListingCreated`

#### Scenario: Pago no habilitado

- **WHEN** se publica con el id de pago 2
- **THEN** revierte con `PaymentNotAccepted`

#### Scenario: Stock sobre el tope

- **WHEN** se publica o se edita con más de 1.000.000 de unidades
- **THEN** revierte con `StockTooHigh`

### Requirement: Recompensa POR

El marketplace de la compraventa SHALL desplegarse con `porBps` igual a 0 y sin `MINTER_ROLE` en el token, y MUST NOT emitir POR con esa configuración. Si `PARAMETERS_ROLE` lo habilita, SHALL intentar emitir POR al comprador de un producto vinculado por `porBps` del monto (tope 50 %). Un fallo de emisión MUST NOT bloquear el cobro.

#### Scenario: Reventa entre wallets del mismo dueño

- **WHEN** dos wallets se revenden varias veces un pasaporte certificado
- **THEN** los pedidos se completan y no se emite POR

#### Scenario: Emisión correcta

- **WHEN** se completa un pedido de producto vinculado con `porBps` mayor que 0 y permiso de emisión
- **THEN** se emite `PorRewarded` con `minted` verdadero

#### Scenario: Emisión fallida

- **WHEN** `porBps` es mayor que 0 y el marketplace no puede emitir
- **THEN** el pedido se completa y `minted` es falso

## ADDED Requirements

### Requirement: Suspensión de wallets

Solo `MERCHANT_ADMIN_ROLE` SHALL suspender o reintegrar una wallet, con una URI de motivo de 1 a 256 bytes. La suspensión MUST impedir publicar y comprar sus publicaciones, y MUST NOT detener pedidos abiertos ni retiros.

#### Scenario: Compra a una wallet suspendida

- **WHEN** alguien compra una publicación de una wallet suspendida
- **THEN** `reserve` revierte con `ListingNotAvailable`

#### Scenario: Pedido abierto

- **WHEN** se suspende a un vendedor con un pedido Shipped y el comprador confirma
- **THEN** el pedido se completa y el vendedor puede retirar

#### Scenario: Suspensión sin motivo

- **WHEN** el moderador suspende con una URI vacía
- **THEN** la transacción revierte con `InvalidUri`

### Requirement: Artículos admitidos

El índice SHALL mostrar solo publicaciones con metadata `toklean.listing/2` de tipo `used` o `circular`. Un `used` MUST declarar condición, defectos (o que no los tiene) y al menos una foto. Un `circular` MUST tener pasaporte en custodia o una edición de `ProductNFT` vinculada a un pasaporte. Los servicios MUST NOT mostrarse.

#### Scenario: Usado completo

- **WHEN** se publica un usado con condición `good`, foto y defectos descritos
- **THEN** aparece en el listado y se puede filtrar por condición

#### Scenario: Usado sin condición

- **WHEN** se sube la metadata de un usado sin condición
- **THEN** el backend responde 422 `invalid_metadata`

#### Scenario: Circular sin respaldo

- **WHEN** se publica como `circular` sin pasaporte, o con una edición sin pasaporte vinculado
- **THEN** no aparece en el listado público y su vendedor ve qué falta

#### Scenario: Servicio publicado por contrato

- **WHEN** alguien crea un servicio llamando directamente al catálogo
- **THEN** el índice no lo muestra

### Requirement: Declaración del vendedor

La metadata SHALL incluir la declaración de que el bien es propio y no está prohibido, la versión de las reglas aceptadas y si se vende como `occasional` o `business`. La ficha MUST mostrarla como declaración no verificada, y MUST NOT usarla para dar o quitar permisos ni ordenar resultados.

#### Scenario: Sin declaración

- **WHEN** se sube una publicación sin la declaración completa
- **THEN** el backend responde 422 `invalid_metadata`

#### Scenario: Vista del comprador

- **WHEN** un comprador abre la ficha de un vendedor `business`
- **THEN** ve "declara vender de forma habitual" y el rótulo de dato no verificado

### Requirement: Artículos prohibidos

La aplicación SHALL publicar la lista de artículos prohibidos con versión y fecha. Una publicación que coincida con el filtro de términos MUST quedar `in_review`, fuera del listado público, hasta que decida un moderador.

#### Scenario: Coincidencia con el filtro

- **WHEN** se indexa una publicación cuyo título contiene un término restringido
- **THEN** queda `in_review` y su vendedor ve el motivo

#### Scenario: Falso positivo

- **WHEN** el moderador la aprueba
- **THEN** aparece en el listado y la decisión queda registrada

### Requirement: Denuncias y moderación

Toda wallet SHALL poder denunciar una publicación una vez, con firma, categoría y texto de hasta 500 caracteres. Las denuncias MUST NOT ocultar por sí solas. Un moderador distinto del vendedor SHALL ocultar o mostrar con motivo, y el vendedor SHALL poder apelar una vez ante otra cuenta. Toda decisión MUST quedar en un registro público sin el texto ni la identidad del denunciante.

#### Scenario: Muchas denuncias

- **WHEN** veinte wallets denuncian la misma publicación
- **THEN** sube en la cola de moderación y sigue visible

#### Scenario: Publicación oculta

- **WHEN** el moderador la oculta con motivo
- **THEN** sale del listado, su ficha muestra el motivo y la web no permite comprarla

#### Scenario: Apelación ante el mismo moderador

- **WHEN** quien ocultó la publicación intenta resolver la apelación
- **THEN** el backend responde 403 `same_reviewer`

#### Scenario: Límite de la moderación

- **WHEN** se consulta la política de moderación
- **THEN** explica que una publicación oculta aún se puede comprar directamente en el contrato

### Requirement: Entrega sin datos en la cadena

La aplicación MUST NOT escribir en la cadena ni en IPFS direcciones, teléfonos, códigos de seguimiento ni relatos de disputa. `markShipped` y `openDispute` SHALL recibir una referencia neutra, y el detalle SHALL ir al canal privado. La entrega en mano SHALL poder confirmarse sin código de seguimiento.

#### Scenario: Envío con seguimiento

- **WHEN** el vendedor marca el envío con un código
- **THEN** la transacción contiene `toklean:entrega/<pedido>` y el comprador ve el código en el canal privado

#### Scenario: Entrega en mano

- **WHEN** el comprador recibe el objeto y confirma en ese momento
- **THEN** el pedido queda Completed y el vendedor puede retirar

### Requirement: Reputación resistente a colusión

La web SHALL mostrar por vendedor ventas completadas, contrapartes distintas, promedio de valoraciones, disputas perdidas y antigüedad. En el promedio mostrado cada comprador MUST contar una vez, y MUST excluirse los pares de wallets que se compran mutuamente y las cuentas ocultas.

#### Scenario: Compras repetidas del mismo par

- **WHEN** una wallet compra diez veces al mismo vendedor y valora con 5 cada vez
- **THEN** suma una contraparte y una valoración, la más reciente

#### Scenario: Par recíproco

- **WHEN** dos wallets se compran entre sí y se valoran con 5
- **THEN** ninguna de las dos valoraciones entra en el promedio

#### Scenario: Vendedor nuevo

- **WHEN** un vendedor no tiene ventas
- **THEN** se muestra "sin historial", no un promedio

### Requirement: Aviso tributario

Al publicar, la web SHALL informar que el trato tributario depende de la habitualidad, que lo determina la autoridad y que ToKlean no da asesoría. Ningún texto MUST afirmar que una venta está exenta de impuestos ni extender la información de Chile a otro país.

#### Scenario: Formulario de venta

- **WHEN** se abre el formulario en español o en inglés
- **THEN** se ve el aviso con enlace al SII y sin promesa de exención
