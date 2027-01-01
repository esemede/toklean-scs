# Spec Delta

## ADDED Requirements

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
