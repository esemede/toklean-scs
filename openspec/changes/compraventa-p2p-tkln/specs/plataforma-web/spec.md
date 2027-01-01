# Spec Delta

## MODIFIED Requirements

### Requirement: Subida firmada de imágenes y metadatos
`POST /v1/media` (PNG, JPEG o WebP reales, 2 MB) y `POST /v1/metadata` (esquema `listing` o `merchant`, 32 KB) SHALL exigir firma de wallet sobre el SHA-256 con 5 minutos de tolerancia, limitar a 60 por hora por cuenta y fijar en IPFS vía Pinata. Publicar `listing` MUST NOT exigir aprobación previa, pero MUST rechazar a una wallet suspendida.

#### Scenario: SVG
- **WHEN** se sube un SVG
- **THEN** responde 415 `unsupported_media`

#### Scenario: Comercio no aprobado
- **WHEN** una wallet sin aprobación y no suspendida sube metadata `listing` válida
- **THEN** se acepta

#### Scenario: Wallet suspendida
- **WHEN** una wallet suspendida sube metadata `listing`
- **THEN** responde 403 `seller_suspended`

#### Scenario: Metadata válida
- **WHEN** una wallet no suspendida sube metadata que cumple el esquema
- **THEN** se canonicaliza, se guarda y se devuelven `uri` y `uriHash`

## ADDED Requirements

### Requirement: Aviso de prototipo
La compraventa, el intercambio y el faucet SHALL mostrar que son un prototipo en Sepolia, que los TKLN no tienen valor y que nunca se canjearán ni migrarán a una red con valor. El intercambio MUST mostrar de forma permanente "pesos simulados: no transfieras dinero real".

#### Scenario: Página del intercambio
- **WHEN** se abre en español o en inglés, con o sin wallet
- **THEN** el aviso es visible y no se puede cerrar

#### Scenario: Pantalla de pago
- **WHEN** el comprador llega al paso de pagar
- **THEN** ve la cuenta rotulada "SIMULADO" y el botón "Simular transferencia"

### Requirement: Afirmaciones sobre la compraventa
Los textos MUST NOT afirmar que las ventas están exentas de impuestos, que el intercambio está autorizado por la CMF, que los usados compensan emisiones ni que una venta cumple la Ley REP. Toda cifra de CO2e SHALL decir "estimado".

#### Scenario: Revisión de textos
- **WHEN** se revisan los textos en es y en antes de publicar
- **THEN** no contienen esas afirmaciones
