# boveda-produccion-resenas Specification

## Purpose

Entrega digital cifrada de las llaves QR al comprador, declaración de producción de cada publicación (energía, materiales y evidencia) y revisión humana registrada fuera de la cadena.

## Requirements

### Requirement: Peticiones firmadas de un solo uso

Los POST de bóveda y revisión SHALL exigir `ToKlean-Signed` con acción, red, id, hash del cuerpo, nonce y expiración de máximo 300 s, verificando EOA o ERC-1271/6492. El nonce MUST consumirse una sola vez.

#### Scenario: Repetición

- **WHEN** se reenvía una firma ya usada
- **THEN** responde 401 `auth_replay`

#### Scenario: Vigencia excesiva

- **WHEN** la expiración supera 300 s
- **THEN** responde 401 `auth_expired`

### Requirement: Límites de uso

El backend SHALL limitar por hora y por instancia a 120 peticiones por IP, 60 por cuenta y 2000 globales; las verificaciones de wallets de contrato a 30 por IP y 500 globales.

#### Scenario: Cuota agotada

- **WHEN** una cuenta supera 60 peticiones en una hora
- **THEN** responde 429 `rate_limited`

### Requirement: Carga de llaves en la bóveda

Sólo el vendedor SHALL cargar hasta 10 llaves por petición (16 KB), y cada una MUST corresponder a una unidad válida, no reclamada, cuya llave registrada on-chain coincida. La carga MUST ser todo o nada.

#### Scenario: Llave incorrecta

- **WHEN** una llave no coincide con la registrada
- **THEN** responde 422 `key_mismatch` y no guarda ninguna

#### Scenario: No vendedor

- **WHEN** firma otra cuenta
- **THEN** responde 403 `not_seller`

### Requirement: Cifrado en reposo

Las llaves SHALL guardarse cifradas con AES-256-GCM ligadas a red, contrato, edición y unidad. Sin `VAULT_KEY` válida la bóveda MUST responder no disponible.

#### Scenario: Sin clave

- **WHEN** no hay `VAULT_KEY`
- **THEN** responde 503 `vault_unavailable` y `features.vault` es falso

### Requirement: Revelación al comprador

Sólo la wallet compradora de un pedido Shipped o Completed SHALL obtener llaves no reclamadas, hasta cantidad menos reclamadas, contrastadas contra la cadena y asignadas sin compartir unidad entre pedidos.

#### Scenario: Revelar

- **WHEN** el comprador firma con pedido enviado
- **THEN** recibe sus unidades y repetir devuelve las mismas

#### Scenario: Reembolsado

- **WHEN** el pedido está Refunded o Resolved
- **THEN** responde 409 `order_not_deliverable` y libera las unidades

### Requirement: Estado público de la bóveda

`GET /v1/vault/:editionId` SHALL informar totales y estado por unidad sin exponer llaves.

#### Scenario: Consulta

- **WHEN** se consulta una edición sin cargas
- **THEN** responde `digital` falso y ceros

### Requirement: Ocultación en la interfaz

La interfaz MUST NOT guardar llaves en almacenamiento ni en la caché de consultas, SHALL mostrar el QR sólo tras pulsar y ocultarlo a los 60 s o al perder el foco.

#### Scenario: Pérdida de foco

- **WHEN** el QR está visible y la ventana pierde el foco
- **THEN** se oculta

### Requirement: Declaración de producción

El campo opcional `production` SHALL exigir unidades del lote (1 a 1e9), de 1 a 16 fuentes de energía, hasta 30 materiales con porcentaje reciclado y hasta 10 evidencias; MUST rechazar caracteres invisibles, campos desconocidos y URIs que no sean ipfs o https público.

#### Scenario: Evidencia insegura

- **WHEN** una evidencia usa `http://` o un host IP
- **THEN** responde 422 `invalid_metadata`

#### Scenario: Declaración mostrada

- **WHEN** una publicación declara producción
- **THEN** la ficha la presenta como declaración de la tienda con CO2e estimado

### Requirement: Registro de revisiones

Sólo un administrador del registro o un `VERIFIER_ROLE` de pasaportes, distinto del vendedor, SHALL registrar `approved`, `rejected` o `needs_info` (nota máx. 1000) sobre el hash vigente de una declaración indexada.

#### Scenario: Autorrevisión

- **WHEN** el vendedor revisa su publicación
- **THEN** responde 403 `self_review`

#### Scenario: Metadata cambiada

- **WHEN** el hash enviado no es el vigente
- **THEN** responde 409 `metadata_changed`

### Requirement: Consulta de revisiones

Las revisiones SHALL ser públicas y quedar obsoletas (estado `pending`) si cambia la metadata; el listado MUST excluir cerradas y cuentas ocultas, con límite de 1 a 100 (24 por defecto).

#### Scenario: Declaración editada

- **WHEN** la tienda cambia la publicación aprobada
- **THEN** la revisión figura `stale` y el estado `pending`

### Requirement: Revisión sin efecto on-chain

Una revisión SHALL ser sólo un registro del backend y MUST NOT modificar `cleanVerified` ni presentarse como certificación.

#### Scenario: Insignia

- **WHEN** una declaración aprobada se muestra
- **THEN** aparece como revisada, distinta del distintivo de producto limpio
