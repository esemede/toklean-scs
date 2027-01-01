# Spec Delta

## ADDED Requirements

### Requirement: Documento de reglas comprobado
La página de comunidad SHALL permitir comparar el documento de cada versión de reglas con su `docHash` on-chain y mostrar si coincide, no coincide o no se pudo comprobar.

#### Scenario: Versión 1 desplegada
- **WHEN** se comprueba el documento de la versión 1, cuya URI apunta a un commit fijo
- **THEN** se indica que coincide con el `docHash`

#### Scenario: Documento modificado
- **WHEN** el contenido de la URI produce otro hash
- **THEN** se advierte que no coincide

#### Scenario: Origen no comprobable
- **WHEN** la URI no es de IPFS ni de un commit fijo
- **THEN** se indica que no se pudo comprobar
