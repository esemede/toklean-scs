# Spec Delta

## MODIFIED Requirements

### Requirement: Ranking reproducible desde eventos
El ranking SHALL sumar los puntos de los eventos `Finalized` por productor, ordenar de mayor a menor con desempate por dirección e informar la cantidad de pasaportes. MUST excluir las cuentas de `HIDDEN_ACCOUNTS` antes de numerar las posiciones; los puntos por cuenta no cambian.

#### Scenario: Dos finalizaciones de un productor
- **WHEN** existen dos eventos `Finalized` del mismo productor
- **THEN** aparece una sola fila con la suma de puntos y 2 pasaportes

#### Scenario: Cuenta de prueba con más puntos
- **WHEN** una cuenta oculta tiene más puntos que las demás
- **THEN** no aparece y la primera cuenta visible ocupa la posición 1

#### Scenario: Puntos de una cuenta oculta
- **WHEN** se consulta `/v1/community/points/:address` de una cuenta oculta
- **THEN** responde sus puntos on-chain

## ADDED Requirements

### Requirement: Estado de una atestación anulada
La API SHALL informar `voided` para un pasaporte cuyo último cambio de estado fue `Voided`, sin contarlo como impugnación, y la página de comunidad SHALL mostrarlo como anulado.

#### Scenario: Atestación anulada
- **WHEN** una atestación pendiente se anula
- **THEN** la API devuelve `status: "voided"`, no aumenta las impugnaciones y la página muestra "Anulada"

#### Scenario: Nueva atestación
- **WHEN** el pasaporte se vuelve a atestar tras la anulación
- **THEN** la API devuelve `status: "pending"`
