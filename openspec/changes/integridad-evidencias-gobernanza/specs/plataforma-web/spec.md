# Spec Delta

## ADDED Requirements

### Requirement: Comprobación de contenido contra el hash on-chain
Junto a cada evidencia cuyo hash está on-chain, la aplicación SHALL permitir descargar el contenido y comparar su keccak256 con el registrado. MUST distinguir tres resultados: coincide, no coincide y no se pudo comprobar.

#### Scenario: Contenido íntegro
- **WHEN** se comprueba una evidencia cuyos bytes producen el hash registrado
- **THEN** se indica que coincide

#### Scenario: Contenido distinto
- **WHEN** los bytes descargados producen otro hash
- **THEN** se advierte que no coincide

#### Scenario: Descarga fallida
- **WHEN** la descarga falla, vence el plazo o supera el tamaño máximo
- **THEN** se indica que no se pudo comprobar, sin afirmar que fue alterado
