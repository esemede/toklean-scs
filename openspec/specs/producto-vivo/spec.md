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
