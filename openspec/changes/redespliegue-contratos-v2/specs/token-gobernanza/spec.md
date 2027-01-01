# Spec Delta

## MODIFIED Requirements

### Requirement: Aprobación de cumplimiento
MUST tener `approveCompliance` de una cuenta con `COMPLIANCE_ROLE` antes de ejecutarse toda propuesta `CenterAdmission` o `FundAllocation`, y toda propuesta que ejecute una acción, sea cual sea su categoría. La única acción exenta SHALL ser `setParams` sobre la propia gobernanza.

#### Scenario: Fondos sin aprobación
- **WHEN** se ejecuta una propuesta `FundAllocation` sin aprobación
- **THEN** la transacción revierte con `ComplianceRequired`

#### Scenario: Categoría que no corresponde a la acción
- **WHEN** se ejecuta sin aprobación una propuesta `Other` que llama a otro contrato
- **THEN** la transacción revierte con `ComplianceRequired`

#### Scenario: Parámetros de la propia DAO
- **WHEN** se ejecuta sin aprobación una propuesta `ProtocolChange` aprobada que llama a `setParams`
- **THEN** la propuesta se ejecuta

#### Scenario: Otra acción sobre la propia DAO
- **WHEN** se ejecuta sin aprobación una propuesta que llama a la propia gobernanza con una función distinta de `setParams`
- **THEN** la transacción revierte con `ComplianceRequired`

#### Scenario: Propuesta de señal
- **WHEN** se ejecuta sin aprobación una propuesta `Other` sin destino
- **THEN** la propuesta se ejecuta

### Requirement: Parámetros de la DAO
`setParams` SHALL ser invocable solo por el propio contrato mediante una propuesta ejecutada, con retraso de 1 h a 14 días, periodo de 1 a 30 días, timelock de 1 a 30 días, quórum de 100 a 10.000 bps y umbral de al menos 1 TKLN.

#### Scenario: Cambio directo
- **WHEN** el admin llama `setParams` directamente
- **THEN** la transacción revierte con `NotGovernance`

#### Scenario: Parámetro bajo el mínimo
- **WHEN** se despliega o se ejecuta `setParams` con un valor menor que su mínimo
- **THEN** la transacción revierte con `InvalidParams`
