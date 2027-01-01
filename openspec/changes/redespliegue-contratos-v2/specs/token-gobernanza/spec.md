# Spec Delta

## MODIFIED Requirements

### Requirement: Aprobación de cumplimiento
MUST tener `approveCompliance` de una cuenta con `COMPLIANCE_ROLE` antes de ejecutarse toda propuesta `CenterAdmission` o `FundAllocation`, y toda propuesta con una acción sobre un contrato distinto de la propia gobernanza, sea cual sea su categoría.

#### Scenario: Fondos sin aprobación
- **WHEN** se ejecuta una propuesta `FundAllocation` sin aprobación
- **THEN** la transacción revierte con `ComplianceRequired`

#### Scenario: Categoría que no corresponde a la acción
- **WHEN** se ejecuta sin aprobación una propuesta `Other` que llama a otro contrato
- **THEN** la transacción revierte con `ComplianceRequired`

#### Scenario: Parámetros de la propia DAO
- **WHEN** se ejecuta sin aprobación una propuesta `ProtocolChange` aprobada que llama a `setParams`
- **THEN** la propuesta se ejecuta

#### Scenario: Propuesta de señal
- **WHEN** se ejecuta sin aprobación una propuesta `Other` sin destino
- **THEN** la propuesta se ejecuta
