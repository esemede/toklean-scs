# Spec Delta

## ADDED Requirements

### Requirement: Evidencia de registro única
Una evidencia de registro MUST acreditar un solo árbol aprobado, un solo lote y una sola jornada por contrato. En árboles SHALL reservarse al aprobarlos un verificador, y plantar sin aprobación MUST NOT bloquear el registro de otra cuenta. En lotes y jornadas SHALL reservarse al registrar el lote o finalizar la jornada; rechazar un lote no la libera.

#### Scenario: Árbol con evidencia ya aprobada
- **WHEN** se planta o se aprueba un árbol con el hash de evidencia de otro árbol aprobado
- **THEN** la transacción revierte con `EvidenceAlreadyUsed`

#### Scenario: Árboles pendientes con la misma evidencia
- **WHEN** dos cuentas plantan con el mismo hash y el verificador aprueba uno
- **THEN** ambos registros se aceptan, el aprobado reserva la evidencia y el otro sólo se puede rechazar

#### Scenario: Lote con evidencia usada
- **WHEN** se registra un lote con el hash de registro de otro lote, aunque esté rechazado
- **THEN** la transacción revierte con `EvidenceAlreadyUsed`

#### Scenario: Jornada con evidencia usada
- **WHEN** se finaliza una jornada con la evidencia de otra
- **THEN** la transacción revierte con `EvidenceAlreadyUsed`

#### Scenario: Pasos posteriores
- **WHEN** dos lotes se pesan con la misma guía al aceptarlos
- **THEN** ambos pasos se aceptan

### Requirement: Liberación excepcional de evidencia de un lote
Un `VERIFIER_ROLE` distinto del recolector y de quien rechazó el lote SHALL poder liberar su evidencia de registro con `releaseEvidence`, sólo si se rechazó antes de llegar al centro de acopio. MUST emitir `EvidenceReleased` y MUST NOT afectar a otro lote.

#### Scenario: Liberación de un lote rechazado sin pesar
- **WHEN** un segundo verificador libera la evidencia de un lote rechazado antes de llegar al centro
- **THEN** se emite `EvidenceReleased` y otro lote puede registrarse con ella

#### Scenario: Lote ya pesado en el centro
- **WHEN** se pide liberar la evidencia de un lote rechazado después de que el centro lo aceptó
- **THEN** la transacción revierte con `EvidenceAlreadyCredited`

#### Scenario: Liberación no independiente
- **WHEN** la pide el recolector o quien rechazó el lote, aunque tenga el rol
- **THEN** la transacción revierte con `SelfVerification`

#### Scenario: Liberación repetida
- **WHEN** se libera de nuevo un lote cuya evidencia ya usa otro
- **THEN** la transacción revierte con `EvidenceNotHeld`

### Requirement: Autorización vigente al aceptar un lote
Aceptar un lote MUST exigir al receptor los mismos roles que despacharlo, vigentes en ese momento, incluido `HAZARDOUS_HANDLER_ROLE` para material peligroso no procesado.

#### Scenario: Autorización retirada tras el despacho
- **WHEN** el receptor perdió `HAZARDOUS_HANDLER_ROLE` después del despacho y acepta un lote peligroso sin procesar
- **THEN** la transacción revierte con `MissingRole` y el custodio no cambia
