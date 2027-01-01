# Spec Delta

## ADDED Requirements

### Requirement: Límites de uso de las subidas
Las rutas `POST /api/ipfs/upload`, `POST /v1/media` y `POST /v1/metadata` SHALL limitar las subidas por cuenta y por origen de red (IPv4 o prefijo IPv6 /64) en una ventana deslizante de una hora y MUST responder 429 al superar un límite, sin enviar el archivo al almacenamiento. Los contadores son por instancia, no un total global exacto.

#### Scenario: Cuenta sobre el límite
- **WHEN** una cuenta autorizada supera su máximo de subidas por hora
- **THEN** responde 429 y el archivo no se almacena

#### Scenario: Origen de red sobre el límite
- **WHEN** varias cuentas suben desde el mismo origen de red y superan su máximo por hora
- **THEN** responde 429 y el archivo no se almacena

#### Scenario: Intentos rechazados
- **WHEN** una red agota su máximo de intentos con autorización inválida
- **THEN** los siguientes responden 429 y no consumen el cupo de subidas válidas de esa red

#### Scenario: Uso normal
- **WHEN** una cuenta registra una evidencia con cinco fotos y su documento dentro del límite
- **THEN** todas las subidas se aceptan con una sola autorización de evidencias

#### Scenario: Ventana vencida
- **WHEN** pasa una hora desde las subidas que agotaron el límite
- **THEN** la cuenta puede volver a subir

### Requirement: Valores de los límites de subida
Por hora, `/api/ipfs/upload` SHALL admitir 60 subidas por cuenta, 300 por red, 120 intentos rechazados por red y 1.000 por instancia. `/v1/media` y `/v1/metadata`, en conjunto, SHALL admitir 60 por cuenta (`UPLOADS_PER_HOUR`), 180 por red, 180 rechazados por red y 1.200 por instancia.

#### Scenario: Evidencia 61 de una cuenta
- **WHEN** una cuenta envía su evidencia número 61 en una hora a la misma instancia
- **THEN** responde 429 con `code` `rate_limited` y `retry-after`

#### Scenario: Cupo configurado en el Worker
- **WHEN** cambia `UPLOADS_PER_HOUR`
- **THEN** los límites por red, de rechazos y por instancia del Worker cambian en proporción (3, 3 y 20 veces)
