# Spec Delta

## MODIFIED Requirements

### Requirement: Autorización en los contratos
Las funciones privilegiadas SHALL exigir su rol on-chain y revertir para cualquier otra cuenta, con independencia del panel.

#### Scenario: Llamada directa sin rol
- **WHEN** una cuenta sin `MERCHANT_ADMIN_ROLE` llama `setSuspended` fuera del panel
- **THEN** la transacción revierte

### Requirement: Secciones del panel
El panel SHALL ofrecer factores de energía, moderación de la compraventa, disputas del intercambio, roles, pausas (incluidos `ProductNFT`, `P2PEscrow` y `emergencyPause` de gobernanza), apelaciones de comunidad y parámetros. No cubre `RuleBook.publish`, `attest` ni `challenge`, y MUST NOT ofrecer la aprobación de vendedores.

#### Scenario: Aprobar un comercio
- **WHEN** una cuenta con `MERCHANT_ADMIN_ROLE` abre la moderación
- **THEN** no hay cola ni acción de aprobación, porque vender no la exige

#### Scenario: Suspender una wallet
- **WHEN** una cuenta con `MERCHANT_ADMIN_ROLE` suspende a un vendedor con motivo y firma
- **THEN** se ejecuta `setSuspended` y el panel muestra la wallet suspendida

#### Scenario: Pausar los NFT de producto
- **WHEN** una cuenta con `PAUSER_ROLE` de `ProductNFT` escribe `PAUSAR` y firma
- **THEN** se ejecuta `pause()` en `ProductNFT` y el panel lo muestra en pausa

#### Scenario: Pausar el intercambio
- **WHEN** una cuenta con `PAUSER_ROLE` de `P2PEscrow` escribe `PAUSAR` y firma
- **THEN** no se pueden crear ni tomar ofertas y las operaciones abiertas continúan

## ADDED Requirements

### Requirement: Moderadores y árbitros separados
La API SHALL comprobar en la cadena el rol de quien modera o arbitra y MUST rechazar que decida sobre una publicación, pedido u operación propia. El panel SHALL advertir si una cuenta reúne los roles de moderador y árbitro.

#### Scenario: Moderar lo propio
- **WHEN** un moderador intenta decidir sobre su publicación
- **THEN** responde 403 `self_review`

#### Scenario: Roles reunidos
- **WHEN** una cuenta tiene `MERCHANT_ADMIN_ROLE` y `ARBITER_ROLE`
- **THEN** el panel muestra una advertencia de separación de funciones
