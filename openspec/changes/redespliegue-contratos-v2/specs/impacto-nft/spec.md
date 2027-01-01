# Spec Delta

## ADDED Requirements

### Requirement: Evidencia de registro única
Los contratos de árboles, lotes y limpiezas MUST rechazar, al plantar, registrar un lote o finalizar una jornada, un hash de evidencia ya usado para otro registro del mismo contrato. Rechazar un árbol SHALL liberar su evidencia; rechazar un lote no.

#### Scenario: Árbol con evidencia usada
- **WHEN** se planta un árbol con el hash de evidencia de otro árbol no rechazado
- **THEN** la transacción revierte con `EvidenceAlreadyUsed`

#### Scenario: Lote con evidencia usada
- **WHEN** se registra un lote con el hash de registro de otro lote, aunque esté rechazado
- **THEN** la transacción revierte con `EvidenceAlreadyUsed`

#### Scenario: Jornada con evidencia usada
- **WHEN** se finaliza una jornada con la evidencia de otra
- **THEN** la transacción revierte con `EvidenceAlreadyUsed`

#### Scenario: Árbol rechazado
- **WHEN** un verificador rechaza un árbol y se vuelve a plantar con la misma evidencia
- **THEN** el registro se acepta

#### Scenario: Pasos posteriores
- **WHEN** dos lotes se pesan con la misma guía al aceptarlos
- **THEN** ambos pasos se aceptan
