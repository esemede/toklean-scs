# Spec Delta

## MODIFIED Requirements

### Requirement: Secciones del panel
El panel SHALL ofrecer factores de energía, comercios, roles, pausas (9 contratos, incluido `ProductNFT`, y `emergencyPause` de gobernanza), apelaciones de comunidad y parámetros. No cubre `RuleBook.publish`, `attest` ni `challenge`.

#### Scenario: Aprobar un comercio
- **WHEN** una cuenta con `MERCHANT_ADMIN_ROLE` aprueba un comercio pendiente y firma
- **THEN** se ejecuta `reviewMerchant(account, true)`

#### Scenario: Pausar los NFT de producto
- **WHEN** una cuenta con `PAUSER_ROLE` de `ProductNFT` escribe `PAUSAR` y firma
- **THEN** se ejecuta `pause()` en `ProductNFT` y el panel lo muestra en pausa

## ADDED Requirements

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
