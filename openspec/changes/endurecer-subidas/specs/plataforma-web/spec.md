# Spec Delta

## ADDED Requirements

### Requirement: Límites de uso de las subidas
Las rutas `POST /api/ipfs/upload`, `POST /v1/media` y `POST /v1/metadata` SHALL limitar las subidas por cuenta y por origen de red en una ventana de una hora y MUST responder 429 al superar el límite, sin enviar el archivo al almacenamiento.

#### Scenario: Cuenta sobre el límite
- **WHEN** una cuenta autorizada supera su máximo de subidas por hora
- **THEN** responde 429 y el archivo no se almacena

#### Scenario: Origen de red sobre el límite
- **WHEN** varias cuentas suben desde el mismo origen de red y superan su máximo por hora
- **THEN** responde 429 y el archivo no se almacena

#### Scenario: Uso normal
- **WHEN** una cuenta registra una evidencia con cinco fotos y su documento dentro del límite
- **THEN** todas las subidas se aceptan con una sola autorización de evidencias

#### Scenario: Ventana vencida
- **WHEN** pasa una hora desde las subidas que agotaron el límite
- **THEN** la cuenta puede volver a subir
