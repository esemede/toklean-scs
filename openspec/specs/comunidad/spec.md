# comunidad Specification

## Purpose
Reglas versionadas on-chain (`RuleBook`), libro de puntos de impacto verificados e intransferibles (`ImpactLedger`), ranking y vista pública de la comunidad. La emisión de REC existe en el contrato pero está apagada en el despliegue de Sepolia.

## Requirements

### Requirement: Versiones de reglas inmutables
`RuleBook` SHALL guardar versiones numeradas (hash del documento y parámetros) que no se editan; solo `GOVERNOR_ROLE` MUST poder publicar, y la última publicada es la vigente de inmediato. La URI del documento se emite únicamente en `RulesPublished`.

#### Scenario: Publicación por el gobernador
- **WHEN** una cuenta con `GOVERNOR_ROLE` publica un `docHash` distinto de cero con parámetros válidos
- **THEN** se crea la versión `n+1`, `activeVersion()` devuelve `n+1` y las anteriores siguen consultables

#### Scenario: Publicación rechazada
- **WHEN** publica una cuenta sin el rol, o el `docHash` es cero
- **THEN** la transacción revierte (`EmptyDocHash` en el segundo caso)

### Requirement: Límites duros de parámetros
`RuleBook` MUST rechazar con `InvalidParam(i)`: pesos o bonos sobre 10.000 bps, `maxPointsPerKg` fuera de 1-100.000, época fuera de 1-90 días, impugnación fuera de 1-30 días, tasa sobre 1 REC por punto, presupuesto sobre 1.000.000 REC o tope por productor fuera de 1-10.000 bps.

#### Scenario: Ventana de impugnación demasiado corta
- **WHEN** se publica una versión con `challengeWindow` de 1 hora
- **THEN** la transacción revierte con `InvalidParam(22)`

### Requirement: Atestación de puntos
`ImpactLedger.attest` SHALL admitir puntos solo de una cuenta con `ATTESTER_ROLE` sobre un pasaporte certificado, con puntos mayores que 0 y no mayores que `maxPointsPerKg * recycledGrams / 1000` de la versión vigente. La atestación queda `Pending` y guarda esa versión.

#### Scenario: Puntos dentro del tope
- **WHEN** un atestador atesta un pasaporte certificado con puntos dentro del tope
- **THEN** se emite `Attested` con puntos, versión, intento, hash y URI de evidencia

#### Scenario: Puntos sobre el tope o pasaporte no certificado
- **WHEN** los puntos superan el tope o el pasaporte no está `Certified`
- **THEN** revierte con `PointsAboveCap` o `NotCertified`

#### Scenario: Atestación duplicada
- **WHEN** el pasaporte ya tiene una atestación `Pending` o `Final`
- **THEN** revierte con `AlreadyAttested`

### Requirement: Separación de funciones en puntos
`ImpactLedger` MUST impedir que atestador sea el fabricante, tenga `CHALLENGER_ROLE` o haya impugnado ese pasaporte, y que impugnador tenga `ATTESTER_ROLE`, sea el atestador o sea el productor.

#### Scenario: Autoatestación
- **WHEN** el fabricante del pasaporte, con `ATTESTER_ROLE`, intenta atestarlo
- **THEN** revierte con `SelfAttestation`

#### Scenario: Cuenta con ambos roles
- **WHEN** una cuenta con `ATTESTER_ROLE` y `CHALLENGER_ROLE` intenta atestar o impugnar
- **THEN** revierte con `AttesterIsChallenger` o `ChallengerIsAttester`

### Requirement: Impugnación y reintentos
`challenge` SHALL permitir a `CHALLENGER_ROLE` revocar una atestación pendiente hasta el último segundo de su ventana. El atestador impugnado MUST NOT volver a atestar ese pasaporte y, tras 3 impugnaciones, nadie puede hacerlo.

#### Scenario: Impugnación en plazo
- **WHEN** un impugnador impugna dentro de la ventana
- **THEN** la atestación pasa a `Revoked` y se emite `Challenged`

#### Scenario: Impugnación fuera de plazo
- **WHEN** la ventana ya cerró
- **THEN** revierte con `ChallengeWindowClosed`

#### Scenario: Cupo agotado
- **WHEN** el pasaporte acumula 3 impugnaciones y se intenta atestar de nuevo
- **THEN** revierte con `TooManyChallenges`

### Requirement: Anulación y finalización
Cualquiera SHALL poder anular una atestación pendiente si el pasaporte dejó de estar certificado o el atestador perdió su rol, y finalizarla solo tras la ventana, con pasaporte certificado y atestador vigente. Al finalizar se suman puntos al fabricante; no existe función para transferirlos ni restarlos.

#### Scenario: Finalización
- **WHEN** la ventana cerró y se cumplen las condiciones
- **THEN** `pointsOf(productor)` aumenta, se emite `Finalized` y los puntos quedan pendientes de conversión

#### Scenario: Finalización anticipada
- **WHEN** se llama `finalize` con la ventana abierta
- **THEN** revierte con `ChallengeWindowOpen`

#### Scenario: Atestador revocado
- **WHEN** el atestador perdió `ATTESTER_ROLE` y alguien llama `voidAttestation`
- **THEN** la atestación pasa a `Revoked` sin contar como impugnación y se emite `Voided`

### Requirement: Apelación por el administrador
`DEFAULT_ADMIN_ROLE` de `ImpactLedger` SHALL poder reiniciar el contador de impugnaciones de una atestación `Revoked` (`resetChallenges`) y rehabilitar a un atestador en un pasaporte (`pardon`), emitiendo `ChallengesReset` o `Pardoned`.

#### Scenario: Rehabilitar a quien no fue impugnado
- **WHEN** se llama `pardon` para un atestador sin impugnación en ese pasaporte
- **THEN** revierte con `NotChallenged`

### Requirement: Conversión de puntos en REC limitada
`claimRec` SHALL permitir solo al productor convertir puntos pendientes a la tasa vigente al reclamar, sin exceder el presupuesto de la ventana ni `presupuesto * producerCapBps / 10000` por productor; lo que no cabe queda pendiente. Si no cabe ni un punto MUST revertir con `BudgetExhausted`.

#### Scenario: Presupuesto parcial
- **WHEN** el margen de la ventana alcanza para parte de los puntos pendientes
- **THEN** se emite REC por esa parte a la dirección `to` y el resto sigue pendiente

#### Scenario: Reclamo de un tercero
- **WHEN** reclama una cuenta distinta del productor
- **THEN** revierte con `NotProducer`

### Requirement: Emisión de REC apagada
La versión 1 desplegada MUST tener `epochRecBudget = 0`, y el script de despliegue no concede `MINTER_ROLE` a `ImpactLedger`; en esa configuración no se emite REC (verificado en Sepolia el 2027-01-01).

#### Scenario: Reclamo con la emisión apagada
- **WHEN** un productor con puntos pendientes llama `claimRec`
- **THEN** la transacción revierte con `BudgetExhausted` y no se emite REC

### Requirement: API de comunidad
La API SHALL exponer `/v1/community/{rules,points/:address,ranking,attestations,alerts}`: reglas (hasta 20 versiones) y puntos se leen del contrato; historial y ranking, de hasta 5.000 logs por contrato, cacheados 15 s, con `lastBlock` y `truncated`. `limit` va de 1 a 200 (50 por defecto). Sin la fase configurada MUST responder 404.

#### Scenario: Consulta de reglas
- **WHEN** se pide `/v1/community/rules`
- **THEN** responde la versión activa, los parámetros como texto y la `uri` tomada de `RulesPublished`

#### Scenario: Límite inválido
- **WHEN** se pide `limit=500`
- **THEN** responde 400 `invalid_query`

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

### Requirement: Alertas de eventos sensibles
El cron del Worker SHALL escribir una línea `ALERT` en sus registros por cada `RulesPublished`, `ChallengesReset`, `Pardoned`, `RoleGranted` o `RoleRevoked` nuevo de `RuleBook` o `ImpactLedger`.

#### Scenario: Concesión de rol
- **WHEN** el índice lee un `RoleGranted` de `ImpactLedger`
- **THEN** se registra `ALERT impactLedger.RoleGranted` con bloque, transacción y argumentos

### Requirement: Página de comunidad de solo lectura
La página `/comunidad` SHALL mostrar puntos de la wallet conectada, ranking (20), reglas (hasta 5 versiones), atestaciones (20) e insignias visuales (umbrales 1, 100, 1.000 y 10.000 puntos on-chain) sin ofrecer acciones de escritura; ante un 404 MUST indicar que no está disponible.

#### Scenario: Sin wallet conectada
- **WHEN** se abre `/comunidad` sin wallet
- **THEN** no se consultan puntos personales y se invita a conectar

#### Scenario: Backend sin la fase
- **WHEN** la API responde 404
- **THEN** cada sección muestra un aviso de no disponible, no un error

### Requirement: Estado de una atestación anulada
La API SHALL informar `voided` para un pasaporte cuyo último cambio de estado fue `Voided`, sin contarlo como impugnación, y la página de comunidad SHALL mostrarlo como anulado.

#### Scenario: Atestación anulada
- **WHEN** una atestación pendiente se anula
- **THEN** la API devuelve `status: "voided"`, no aumenta las impugnaciones y la página muestra "Anulada"

#### Scenario: Nueva atestación
- **WHEN** el pasaporte se vuelve a atestar tras la anulación
- **THEN** la API devuelve `status: "pending"`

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
