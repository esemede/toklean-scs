# Spec Delta

## MODIFIED Requirements

### Requirement: Creación de edición

`createEdition` SHALL crear una sola edición por publicación, con id igual al de la publicación, suministro mayor que cero, URI de 1 a 256 bytes, sólo para el vendedor de la publicación, que no esté suspendido, y sin pausa. Una publicación con pasaporte en custodia MUST usar suministro 1.

#### Scenario: Edición válida

- **WHEN** el vendedor no suspendido crea la edición
- **THEN** se emite `EditionCreated`

#### Scenario: Duplicada

- **WHEN** se crea otra edición sobre la publicación
- **THEN** revierte con `EditionExists`

#### Scenario: Vendedor suspendido

- **WHEN** una wallet suspendida crea una edición
- **THEN** revierte con `NotMerchant`

## ADDED Requirements

### Requirement: Continuidad de los NFT anteriores

Tras cambiar de contratos, la aplicación SHALL seguir mostrando y permitiendo reclamar los NFT con QR de la versión anterior, con las llaves de la bóveda ligadas a ese contrato.

#### Scenario: Reclamo de un QR anterior

- **WHEN** se abre el QR de una unidad de la versión anterior sin reclamar
- **THEN** la aplicación usa el contrato anterior y el reclamo se completa
