# Spec Delta

## ADDED Requirements

### Requirement: Errores en el idioma de la interfaz
Los errores propios de la aplicación, los códigos de error de la API y los de la subida de evidencias SHALL mostrarse en el idioma elegido, español o inglés. Un código sin traducción MUST mostrar un mensaje genérico en ese idioma.

#### Scenario: Wallet no disponible en inglés
- **WHEN** la interfaz está en inglés y el modal de conexión no se puede abrir
- **THEN** el aviso aparece en inglés

#### Scenario: Error de la API en inglés
- **WHEN** la interfaz está en inglés y la API responde `rate_limited`
- **THEN** se muestra su traducción al inglés y no el texto en español del servidor

#### Scenario: Código desconocido
- **WHEN** la API responde un código sin traducción
- **THEN** se muestra un mensaje genérico en el idioma elegido

### Requirement: Código en los errores de subida
Las respuestas de error de `POST /api/ipfs/upload` SHALL incluir un `code` estable además del texto `error`.

#### Scenario: Tipo no permitido
- **WHEN** se sube un archivo de un tipo no permitido
- **THEN** responde 415 con `code` y `error`
