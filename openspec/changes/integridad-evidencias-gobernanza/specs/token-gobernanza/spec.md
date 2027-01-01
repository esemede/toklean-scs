# Spec Delta

## ADDED Requirements

### Requirement: Descripción de propuesta comprobada
Al abrir una propuesta, la aplicación SHALL comparar el contenido descargado con el hash on-chain de su descripción. Si no coincide, MUST NOT mostrar el texto y SHALL advertirlo; si no se puede descargar, SHALL decir que no se pudo comprobar.

#### Scenario: Descripción íntegra
- **WHEN** el contenido produce el hash registrado
- **THEN** se muestra el texto con la indicación de comprobado

#### Scenario: Descripción alterada
- **WHEN** el contenido produce otro hash
- **THEN** no se muestra el texto y se advierte que no coincide con lo registrado

### Requirement: Aviso de acción ejecutable sin comité
La aplicación SHALL mostrar el contrato de destino y la función de toda propuesta con acción ejecutable. Si su categoría declarada no exige aprobación de cumplimiento, MUST advertir que se podrá ejecutar sin revisión del comité.

#### Scenario: Acción con categoría sin comité
- **WHEN** una propuesta de categoría `Other` tiene un contrato de destino
- **THEN** se muestran el destino y la advertencia antes de votar

#### Scenario: Propuesta de señal
- **WHEN** la propuesta no tiene destino
- **THEN** se indica que no ejecuta ninguna acción y no hay advertencia
