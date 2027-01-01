# administracion-roles Specification

## Purpose
Gobernar operaciones privilegiadas con roles on-chain (`AccessControl`) y ofrecer en `/admin` un panel que muestra a cada wallet solo lo que sus roles permiten, con destinos fijos y verificaciones antes de firmar. La autorización real está en los contratos.

## Requirements

### Requirement: Autorización en los contratos
Las funciones privilegiadas SHALL exigir su rol on-chain y revertir para cualquier otra cuenta, con independencia del panel.

#### Scenario: Llamada directa sin rol
- **WHEN** una cuenta sin `MERCHANT_ADMIN_ROLE` llama `reviewMerchant` fuera del panel
- **THEN** la transacción revierte

### Requirement: Separación de funciones on-chain
Los contratos MUST impedir que el fabricante certifique su propio pasaporte y que una misma cuenta ejerza a la vez como atestador e impugnador de puntos.

#### Scenario: Autocertificación
- **WHEN** el fabricante con `VERIFIER_ROLE` llama `certify` sobre su producto
- **THEN** revierte con `SelfVerification`

### Requirement: Detección de roles y acceso
El panel SHALL leer `hasRole` de la wallet conectada en cada contrato configurado, mostrar solo secciones con al menos una acción permitida y no montar el contenido sin el rol. Una lectura fallida MUST contar como sin rol. El enlace del pie aparece solo con algún rol.

#### Scenario: Wallet sin roles
- **WHEN** una wallet sin roles abre `/admin`
- **THEN** ve el aviso de que no tiene roles y ninguna sección

#### Scenario: Sin wallet
- **WHEN** no hay wallet conectada
- **THEN** se pide conectar

### Requirement: Destinos y red fijos
El panel MUST tomar la dirección destino solo de `config/deployments` y operar solo en Sepolia (11155111); ningún campo permite escribir un destino.

#### Scenario: Red equivocada
- **WHEN** la wallet está en otra red
- **THEN** no se puede revisar ni firmar y se ofrece cambiar de red

### Requirement: Validación de argumentos
El panel SHALL rechazar direcciones cero o con checksum inválido, enteros fuera de límites (factor 0-5.000, comisión 0-1.000 bps, POR y APR 0-5.000 bps, plazos 1-30, 3-60 y 7-90 días), URIs que no sean `https` o `ipfs` y montos sobre topes de interfaz.

#### Scenario: Faucet sobre el tope
- **WHEN** se indica un monto de faucet mayor que 1.000 TKLN
- **THEN** el campo muestra error y no se simula

### Requirement: Simulación y revisión antes de firmar
Cada acción SHALL simularse, estimar gas y mostrar contrato, dirección, función, argumentos, selector y calldata; si revierte MUST NOT enviarse. El gas se fija en la estimación más 25 % y se vuelve a simular antes de firmar.

#### Scenario: Simulación fallida
- **WHEN** la simulación revierte
- **THEN** se muestra el error decodificado y no se abre la firma

#### Scenario: Cambio de cuenta
- **WHEN** cambia la cuenta o la red después de revisar
- **THEN** la revisión se descarta o el envío se aborta

### Requirement: Palabra de confirmación
El panel SHALL exigir escribir `PAUSAR` para pausas, `ADMIN` para conceder, revocar o renunciar `DEFAULT_ADMIN_ROLE` o revocarse a uno mismo, `RENUNCIAR` para otras renuncias y `CONFIRMAR` para acciones sensibles y roles no operativos.

#### Scenario: Conceder rol operativo
- **WHEN** se concede `VERIFIER_ROLE`
- **THEN** no se pide palabra

#### Scenario: Conceder MINTER_ROLE
- **WHEN** se concede `MINTER_ROLE`
- **THEN** el botón de firma se habilita solo al escribir `CONFIRMAR`

### Requirement: Protección del último administrador
El panel MUST bloquear revocar o renunciar `DEFAULT_ADMIN_ROLE` si ninguna otra cuenta conocida lo conservaría o si no puede comprobarlo.

#### Scenario: Único administrador conocido
- **WHEN** el único admin conocido intenta renunciar
- **THEN** la acción se bloquea antes de simular

### Requirement: Verificación posterior
Tras firmar, el panel SHALL esperar el recibo, releer los campos modificados que tengan lectura declarada y avisar a la API (`POST /v1/sync`) en acciones del marketplace; un fallo de relectura se informa sin presentar la transacción como fallida.

#### Scenario: Relectura fallida
- **WHEN** la transacción confirma pero la lectura posterior falla
- **THEN** se indica éxito de la transacción y que no se pudo verificar

### Requirement: Secciones del panel
El panel SHALL ofrecer factores de energía, comercios, roles, pausas (9 contratos, incluido `ProductNFT`, y `emergencyPause` de gobernanza), apelaciones de comunidad y parámetros. No cubre `RuleBook.publish`, `attest` ni `challenge`.

#### Scenario: Aprobar un comercio
- **WHEN** una cuenta con `MERCHANT_ADMIN_ROLE` aprueba un comercio pendiente y firma
- **THEN** se ejecuta `reviewMerchant(account, true)`

#### Scenario: Pausar los NFT de producto
- **WHEN** una cuenta con `PAUSER_ROLE` de `ProductNFT` escribe `PAUSAR` y firma
- **THEN** se ejecuta `pause()` en `ProductNFT` y el panel lo muestra en pausa

### Requirement: Revisión de declaraciones de producción
`/admin/certificaciones` SHALL permitir revisar publicaciones a quien tenga `DEFAULT_ADMIN_ROLE` del registro de comercios o `VERIFIER_ROLE` del pasaporte; la API MUST comprobarlo on-chain, exigir firma de un solo uso y rechazar la revisión de una publicación propia.

#### Scenario: Revisor sin rol
- **WHEN** una cuenta sin esos roles envía una decisión
- **THEN** responde 403 `not_reviewer`

#### Scenario: Publicación propia
- **WHEN** el revisor es el vendedor
- **THEN** responde 403 `self_review`

### Requirement: Administración de los NFT de producto
El panel SHALL ofrecer, solo a quien tenga el rol exigido, gestionar los roles de `ProductNFT` y `ProductImpact`, cambiar la parte de recompensa (0-5.000 bps) y el factor de CO2e estimado (0-10.000 g/kg), y retirar saldo del fondo de recompensas. El retiro y el cambio de recompensa MUST exigir `CONFIRMAR`.

#### Scenario: Conceder un rol
- **WHEN** el admin de `ProductImpact` abre la sección de roles
- **THEN** puede conceder y revocar sus roles con las mismas confirmaciones que en los demás contratos

#### Scenario: Recompensa fuera de rango
- **WHEN** se indican 5.001 bps
- **THEN** el campo muestra error y no se simula

#### Scenario: Retiro del fondo
- **WHEN** el admin prepara `withdrawFund` sin escribir `CONFIRMAR`
- **THEN** el botón de firma sigue deshabilitado

#### Scenario: Cuenta sin rol
- **WHEN** una cuenta sin roles en esos contratos abre el panel
- **THEN** no se le ofrecen sus acciones
