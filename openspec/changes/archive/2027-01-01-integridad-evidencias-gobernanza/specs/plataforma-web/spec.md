# Spec Delta

## ADDED Requirements

### Requirement: Comprobación de contenido contra el hash on-chain
Junto a las evidencias con hash on-chain que muestra, la aplicación SHALL permitir descargar el contenido y comparar su keccak256 con el registrado. MUST distinguir tres resultados: coincide, no coincide y no se pudo comprobar. Solo descarga de IPFS o de un archivo de GitHub fijado a un commit, hasta 10 MB y 20 segundos.

#### Scenario: Contenido íntegro
- **WHEN** se comprueba una evidencia cuyos bytes producen el hash registrado
- **THEN** se indica que coincide

#### Scenario: Contenido distinto
- **WHEN** los bytes descargados producen otro hash
- **THEN** se advierte que no coincide

#### Scenario: Descarga fallida
- **WHEN** la descarga falla, vence el plazo o supera el tamaño máximo
- **THEN** se indica que no se pudo comprobar, sin afirmar que fue alterado
