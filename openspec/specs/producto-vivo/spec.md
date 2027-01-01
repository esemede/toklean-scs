# producto-vivo Specification

## Purpose

Gemelo digital de un producto físico con pasaporte: el comprador reclama con una llave QR participaciones ERC-1155 (90 % comprador, 10 % fabricante) y los titulares registran la vida del producto.

## Requirements

### Requirement: Registro de la unidad

`LivingProduct.register` SHALL permitir sólo al fabricante del pasaporte registrarlo una única vez, con dirección de llave no nula y URI no vacía.

#### Scenario: Registro válido

- **WHEN** el fabricante registra su pasaporte con llave y URI
- **THEN** se emite `UnitRegistered`

#### Scenario: Segundo registro

- **WHEN** se vuelve a registrar el mismo pasaporte
- **THEN** revierte con `AlreadyRegistered`

### Requirement: Actualización de metadata

Sólo el productor registrado SHALL cambiar la URI de su unidad, que MUST no quedar vacía.

#### Scenario: No productor

- **WHEN** otra cuenta llama `setUri`
- **THEN** revierte con `NotProducer`

### Requirement: Entrega del pasaporte

Cuando el catálogo tiene configurado `LivingProduct`, al completarse una venta o al entregarse por disputa, el pasaporte SHALL quedar en custodia de ese contrato y no en la cuenta del comprador.

#### Scenario: Venta completada

- **WHEN** el comprador confirma un pedido con pasaporte
- **THEN** el pasaporte pasa a `LivingProduct`

### Requirement: Reclamo con llave del QR

`claim` SHALL exigir unidad registrada, no reclamada, pasaporte en custodia del contrato y firma EIP-191 de la llave sobre red, contrato, pasaporte y cuenta que reclama.

#### Scenario: Reclamo válido

- **WHEN** se presenta la firma correcta con el pasaporte custodiado
- **THEN** el reclamante recibe 90 participaciones y el productor 10

#### Scenario: Antes de la entrega

- **WHEN** se reclama sin que el pasaporte esté en custodia
- **THEN** revierte con `NotSoldYet`

#### Scenario: Firma copiada

- **WHEN** otra cuenta reutiliza la firma vista en la mempool
- **THEN** revierte con `BadClaimSignature`

### Requirement: Cuota del productor bloqueada

Las participaciones en la cuenta del productor MUST ser intransferibles; las del comprador SHALL ser transferibles.

#### Scenario: Transferencia del productor

- **WHEN** el productor intenta transferir participaciones
- **THEN** revierte con `ProducerSharesLocked`

#### Scenario: Reventa

- **WHEN** el comprador transfiere participaciones
- **THEN** la transferencia se ejecuta

### Requirement: Eventos de trazabilidad

Cualquier titular de participaciones SHALL agregar eventos (Note, Resale, Repair, Disposal, Recovery) con hash y URI de evidencia. Sólo un Recovery del productor MUST marcar la unidad como recuperada.

#### Scenario: Recuperación

- **WHEN** el productor agrega `Recovery`
- **THEN** `recovered` queda verdadero y se emite `TraceAdded`

#### Scenario: Sin participaciones

- **WHEN** una cuenta sin saldo agrega un evento
- **THEN** revierte con `NotHolder`

### Requirement: Llave del QR en el fragmento

La aplicación SHALL generar la llave en el navegador, registrar sólo su dirección y entregar el enlace `/living/<id>#k=<llave>` mostrado una vez; MUST retirar el fragmento de la URL al cargar y conservar la llave sólo en memoria.

#### Scenario: Apertura del QR

- **WHEN** se abre un enlace con `#k=`
- **THEN** un script de `index.html` quita el fragmento y la página ofrece reclamar

#### Scenario: Activación

- **WHEN** el fabricante activa un pasaporte
- **THEN** la evidencia se sube a IPFS, se envía `register` y se muestra el QR

### Requirement: Unidad activada para vender en la web
Cuando el catálogo entrega los pasaportes a `LivingProduct`, la aplicación MUST NOT enviar la publicación ni la compra de un pasaporte cuya unidad no esté registrada, y SHALL indicar que debe activarla su fabricante. Si no puede comprobarlo, MUST NOT continuar.

#### Scenario: Publicar sin activar
- **WHEN** una tienda elige un pasaporte sin unidad registrada
- **THEN** no puede publicarlo y ve que el fabricante debe activarlo primero

#### Scenario: Comprar sin activar
- **WHEN** un comprador abre una publicación con pasaporte sin unidad registrada
- **THEN** el botón de compra está deshabilitado y se explica el motivo

#### Scenario: Comprobación fallida
- **WHEN** no se puede leer el estado de la unidad
- **THEN** no se envía la compra y se ofrece reintentar

#### Scenario: Unidad activada
- **WHEN** el pasaporte tiene su unidad registrada
- **THEN** se puede publicar y comprar como hasta ahora

### Requirement: Aviso de venta sin activar
La aplicación SHALL señalar al fabricante los pasaportes que están en custodia de `LivingProduct` sin unidad registrada, y al comprador de un pedido completado si su producto ya se puede reclamar.

#### Scenario: Fabricante con venta pendiente
- **WHEN** el fabricante abre su panel y un pasaporte vendido no tiene unidad registrada
- **THEN** aparece marcado como vendido sin activar y puede activarlo

#### Scenario: Comprador a la espera
- **WHEN** el comprador ve un pedido completado cuyo pasaporte no tiene unidad registrada
- **THEN** se le informa que falta la activación del fabricante

### Requirement: Descripción veraz de la entrega
Los textos de la aplicación SHALL explicar que el pasaporte vendido queda en custodia y que el comprador recibe el 90 % de las participaciones al reclamar con el QR. MUST NOT afirmar que el pasaporte se transfiere a la cuenta del comprador.

#### Scenario: Ficha de publicación
- **WHEN** se abre en español o en inglés una publicación con pasaporte
- **THEN** el texto describe la custodia y el reclamo con QR

#### Scenario: Formulario de venta
- **WHEN** la tienda vincula un pasaporte
- **THEN** la ayuda del campo describe la custodia y no promete un envío al comprador
