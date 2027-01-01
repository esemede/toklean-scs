# token-gobernanza Specification

## Purpose
Token ERC-1155 de ToKlean (TKLN, REC, POR), faucet de testnet, staking que rinde REC y DAO que vota con el TKLN en stake, tal como están implementados en los contratos y en el frontend.

## Requirements

### Requirement: Tres tokens en un contrato
El contrato `ToKleanToken` SHALL manejar solo los ids 1 (TKLN, llamado `TKN` on-chain), 2 (REC) y 3 (POR), con 18 decimales. Cualquier otro id MUST revertir al emitir, consultar `uri` o fijar tope.

#### Scenario: Id inexistente
- **WHEN** una cuenta con `MINTER_ROLE` emite el id 4
- **THEN** la transacción revierte con `InvalidTokenId`

### Requirement: Emisión y tope de suministro
Solo `MINTER_ROLE` SHALL emitir. La emisión MUST NOT superar `maxSupply` del id cuando es distinto de 0 (TKLN nace con 1.000.000.000; REC y POR sin tope). Solo `DEFAULT_ADMIN_ROLE` puede cambiar el tope, incluso quitarlo, y nunca por debajo del suministro actual.

#### Scenario: Emisión sobre el tope
- **WHEN** una emisión haría que el suministro de TKLN supere su tope
- **THEN** la transacción revierte con `CapExceeded`

#### Scenario: Cuenta sin rol
- **WHEN** una cuenta sin `MINTER_ROLE` llama `mint`
- **THEN** la transacción revierte

### Requirement: Pausa del token
Solo `PAUSER_ROLE` SHALL pausar y reanudar el token. En pausa MUST bloquearse toda transferencia, emisión y quema, lo que incluye hacer y retirar stake, cobrar REC y usar el faucet.

#### Scenario: Retiro de stake con el token en pausa
- **WHEN** el token está en pausa y una cuenta llama `unstake`
- **THEN** la transacción revierte

### Requirement: Faucet de testnet
`TokenFaucet.claim` SHALL entregar la cantidad configurada (inicial 50 TKLN) una vez cada `cooldown` (inicial 24 h) por dirección. El constructor MUST rechazar las redes 1, 10, 56, 137, 8453, 42161 y 43114. Solo su admin puede cambiar cantidad, espera y habilitación.

#### Scenario: Segundo reclamo antes del plazo
- **WHEN** una dirección reclama otra vez antes de que pasen 24 h
- **THEN** la transacción revierte con `CooldownActive`

#### Scenario: Faucet deshabilitado
- **WHEN** el admin lo deshabilitó y alguien llama `claim`
- **THEN** la transacción revierte con `FaucetDisabled`

### Requirement: Stake y retiro de TKLN
El staking SHALL aceptar TKLN solo mediante `stake`, con aprobación de operador previa. MUST rechazar montos 0, transferencias directas y retiros mayores al stake. La pausa del staking bloquea `stake` y `claim`, pero no `unstake`.

#### Scenario: Transferencia directa
- **WHEN** alguien transfiere TKLN directamente al contrato de staking
- **THEN** la transacción revierte con `DirectTransferNotAllowed`

#### Scenario: Retiro con el staking en pausa
- **WHEN** el staking está en pausa, el token no, y una cuenta retira su stake
- **THEN** recupera sus TKLN

### Requirement: Recompensa en REC
El stake SHALL acumular REC de forma lineal según un APR sobre 365 días, emitido al llamar `claim`. El APR MUST NOT superar 50 %, solo lo cambia `PARAMETERS_ROLE` y el cambio no es retroactivo.

#### Scenario: Cambio de APR
- **WHEN** el APR cambia mientras una cuenta tiene stake
- **THEN** lo acumulado antes conserva la tasa anterior

#### Scenario: Nada que cobrar
- **WHEN** una cuenta sin recompensa acumulada llama `claim`
- **THEN** la transacción revierte con `NothingToClaim`

### Requirement: Crear propuestas
`propose` SHALL exigir un título de 1 a 120 bytes y un stake, un segundo antes de la creación, igual o mayor al umbral vigente (inicial 100 TKLN). La votación empieza tras `votingDelay` (inicial 1 día) y dura `votingPeriod` (inicial 5 días).

#### Scenario: Stake insuficiente en el snapshot
- **WHEN** una cuenta hace stake y propone en el mismo bloque sin stake previo
- **THEN** la transacción revierte con `BelowThreshold`

### Requirement: Votación por stake histórico
Cada cuenta SHALL votar como máximo una vez (a favor, en contra o abstención), con peso igual a su stake en el snapshot, solo durante la ventana de votación. No hay delegación.

#### Scenario: Sin poder de voto
- **WHEN** vota una cuenta que no tenía stake en el snapshot
- **THEN** la transacción revierte con `NoVotingPower`

#### Scenario: Voto repetido
- **WHEN** una cuenta vota dos veces la misma propuesta
- **THEN** la segunda transacción revierte con `AlreadyVoted`

### Requirement: Resultado, cola y ejecución
Una propuesta SHALL aprobarse solo si a favor más abstención alcanzan el quórum (inicial 4 % del stake total del snapshot) y a favor supera a en contra. Aprobada, cualquiera la pone en cola y la ejecuta tras el timelock (inicial 2 días); si pasan 14 días desde `eta` queda `Expired`.

#### Scenario: Ejecución anticipada
- **WHEN** se ejecuta una propuesta en cola antes de `eta`
- **THEN** la transacción revierte con `TimelockNotElapsed`

#### Scenario: Empate
- **WHEN** los votos a favor igualan a los votos en contra
- **THEN** la propuesta queda `Defeated`

### Requirement: Aprobación de cumplimiento
Las propuestas declaradas como `CenterAdmission` o `FundAllocation` MUST tener `approveCompliance` de una cuenta con `COMPLIANCE_ROLE` antes de ejecutarse. La categoría la declara el proponente y el contrato no la contrasta con la acción.

#### Scenario: Fondos sin aprobación
- **WHEN** se ejecuta una propuesta `FundAllocation` sin aprobación
- **THEN** la transacción revierte con `ComplianceRequired`

### Requirement: Cancelación y pausa de emergencia
Solo el proponente o `GUARDIAN_ROLE` SHALL cancelar una propuesta no ejecutada ni cancelada. Solo `GUARDIAN_ROLE` activa una pausa de 72 h que bloquea proponer, votar, encolar y ejecutar; tras terminar MUST esperar 7 días para otra.

#### Scenario: Pausa encadenada
- **WHEN** el guardián intenta pausar antes de cumplirse 7 días desde el fin de la pausa anterior
- **THEN** la transacción revierte con `PauseCooldown`

### Requirement: Parámetros de la DAO
`setParams` SHALL ser invocable solo por el propio contrato mediante una propuesta ejecutada, con periodo de 1 h a 30 días, retraso hasta 14 días, timelock hasta 30 días, quórum de 1 a 10.000 bps y umbral mayor que 0.

#### Scenario: Cambio directo
- **WHEN** el admin llama `setParams` directamente
- **THEN** la transacción revierte con `NotGovernance`

### Requirement: Propuestas desde la aplicación
La página `/governance` SHALL crear solo propuestas de señal (`target` 0, sin calldata), subiendo antes la descripción a IPFS y registrando su URI y keccak256. La lectura de propuestas MUST funcionar sin wallet.

#### Scenario: Crear desde la web
- **WHEN** una cuenta con stake suficiente envía el formulario
- **THEN** la propuesta queda on-chain sin acción ejecutable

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
