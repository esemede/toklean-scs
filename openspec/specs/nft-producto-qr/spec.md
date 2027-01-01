# nft-producto-qr Specification

## Purpose

Venta de un NFT como producto del marketplace: edición ERC-1155 ligada a una publicación, reclamo tras la compra con la llave de un QR, impacto material estimado por pasaporte y recompensa limitada a la comisión.

## Requirements

### Requirement: Declaración de materiales

Sólo el fabricante SHALL declarar una vez los lotes y gramos de su pasaporte. La suma MUST igualar `recycledGrams`, los lotes MUST ser suyos y lo atribuido a cada lote no superar lo consumido.

#### Scenario: Declaración válida

- **WHEN** los gramos suman lo reciclado del pasaporte
- **THEN** se fijan gramos y CO2e estimado y se emite `MaterialsDeclared`

#### Scenario: Suma distinta

- **WHEN** los gramos no coinciden
- **THEN** revierte con `MaterialsMismatch`

### Requirement: Autorización de tienda

El fabricante SHALL autorizar (o revocar con la dirección cero) a una tienda para vincular su pasaporte.

#### Scenario: Tienda no autorizada

- **WHEN** una tienda distinta del fabricante crea edición con el pasaporte sin autorización
- **THEN** revierte con `PassportNotAuthorized`

### Requirement: Creación de edición

`createEdition` SHALL crear una sola edición por publicación, con id igual al de la publicación, suministro mayor que cero, URI de 1 a 256 bytes, sólo para el vendedor comercio aprobado y sin pausa. Una publicación con pasaporte en custodia MUST usar suministro 1.

#### Scenario: Edición válida

- **WHEN** el vendedor aprobado crea la edición
- **THEN** se emite `EditionCreated`

#### Scenario: Duplicada

- **WHEN** se crea otra edición sobre la publicación
- **THEN** revierte con `EditionExists`

### Requirement: Vínculo de pasaporte e idea

Un pasaporte SHALL vincularse a una sola edición para siempre, si está Certified, con materiales declarados y en poder válido (catálogo por esa publicación, o tienda o fabricante). La idea MUST ser la que lo inspiró o, sin pasaporte, no estar rechazada.

#### Scenario: Pasaporte reutilizado

- **WHEN** se vincula un pasaporte ya usado
- **THEN** revierte con `PassportAlreadyLinked`

#### Scenario: Idea ajena

- **WHEN** se declara una idea distinta de la que inspiró el pasaporte
- **THEN** revierte con `IdeaMismatch`

### Requirement: Registro de llaves de QR

El vendedor de la edición SHALL registrar de 1 a 100 direcciones de llave por transacción y MUST poder reemplazar las de unidades no reclamadas.

#### Scenario: Reemplazo

- **WHEN** se vuelve a registrar una unidad libre
- **THEN** la llave nueva sustituye a la anterior y se emite `UnitKeysSet`

#### Scenario: Unidad reclamada

- **WHEN** se intenta cambiar una reclamada
- **THEN** revierte con `UnitAlreadyClaimed`

### Requirement: Reclamo de unidad

`claim` SHALL exigir pedido propio de esa publicación en estado Completed, cupo de unidades del pedido y firma de la llave sobre red, contrato, edición, unidad y reclamante; MUST acuñar 1 ERC-1155.

#### Scenario: Reclamo válido

- **WHEN** el comprador presenta pedido completado y firma correcta
- **THEN** recibe la unidad y se emite `UnitClaimed`

#### Scenario: Pedido no completado

- **WHEN** el pedido está Paid, Shipped, Disputed, Refunded o Resolved
- **THEN** revierte con `OrderNotCompleted`

#### Scenario: Cupo agotado

- **WHEN** se reclaman más unidades que la cantidad comprada
- **THEN** revierte con `OrderFullyClaimed`

### Requirement: Impacto por cuenta

Con pasaporte Certified, cada unidad SHALL acreditar 1/suministro de gramos y CO2e estimado, redondeado a la baja, en un registro intransferible. Si no está certificado MUST entregarse el NFT sin impacto.

#### Scenario: Acreditación

- **WHEN** se reclama una unidad de un pasaporte certificado
- **THEN** `impactOf` aumenta y se emite `ImpactCredited`

#### Scenario: Pasaporte revocado

- **WHEN** se reclama tras la revocación
- **THEN** se emite `ImpactSkipped`

### Requirement: Factores de CO2e estimado

El administrador SHALL fijar factores por material, con tope de 10000 g/kg; el cambio MUST NOT alterar pasaportes ya declarados. La interfaz SHALL presentar el valor como estimado.

#### Scenario: Factor excesivo

- **WHEN** se fija un factor mayor que 10000
- **THEN** revierte con `FactorTooHigh`

### Requirement: Recompensa por reclamo

La recompensa SHALL ser comisión del pedido por `rewardShareBps` (2500 inicial, tope 5000) entre la cantidad, en el token del pedido y desde el saldo del contrato. Sin fondo, el reclamo MUST completarse y la recompensa descartarse.

#### Scenario: Sin fondo

- **WHEN** el contrato no tiene saldo suficiente
- **THEN** se emite `RewardSettled` con `paid` falso

### Requirement: Pausa y fondo

La pausa SHALL bloquear sólo crear ediciones y reclamar. Sólo el administrador SHALL retirar el fondo de recompensas.

#### Scenario: Pausa

- **WHEN** se intenta reclamar en pausa
- **THEN** la transacción revierte y las transferencias siguen posibles

### Requirement: Enlace de reclamo

El QR SHALL ser `/nft/reclamar/<edición>/<unidad>#k=<llave>`; la aplicación MUST generar las llaves en el navegador, retirar el fragmento al cargar y calcular localmente el digest a firmar.

#### Scenario: Enlace abierto

- **WHEN** el comprador abre el QR con wallet en la red correcta
- **THEN** la página comprueba llave, unidad y pedidos antes de permitir firmar

### Requirement: Comprobación antes de confirmar

Para pedidos con edición, la interfaz SHALL pedir pegar el enlace del QR y comparar la llave con la registrada antes de confirmar la recepción, permitiendo continuar sólo con aceptación expresa si no se verifica.

#### Scenario: Llave distinta

- **WHEN** el enlace pegado no coincide con la llave registrada
- **THEN** se bloquea la confirmación y se sugiere disputar

### Requirement: Contraste de materiales en la interfaz

La interfaz SHALL mostrar el impacto como verificado sólo si `MaterialsDeclared` coincide lote a lote con `MaterialUsed` y el pasaporte está certificado.

#### Scenario: Discrepancia

- **WHEN** los lotes declarados difieren de los consumidos
- **THEN** no se muestran las cifras como verificadas

### Requirement: Bloqueo de pasaporte en conflicto

La interfaz SHALL impedir comprar una publicación cuyo pasaporte esté vinculado a la edición de otra publicación o no se pueda comprobar.

#### Scenario: Conflicto

- **WHEN** `editionOfPassport` apunta a otra publicación
- **THEN** el botón de compra queda deshabilitado
