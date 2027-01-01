# pasaporte-energia Specification

## Purpose
Pasaporte digital de producto fabricado con material reciclado trazado, con energía declarada por tipo, cálculo on-chain de emisiones estimadas y certificación por un auditor independiente.

## Requirements

### Requirement: Quién fabrica
Solo `MANUFACTURER_ROLE` SHALL crear un pasaporte, con el contrato sin pausa, destinatario no nulo, nombre no vacío, masa mayor que 0, hash del informe y, si indica una idea inspiradora, que esa idea exista.

#### Scenario: Cuenta sin rol
- **WHEN** una cuenta sin `MANUFACTURER_ROLE` llama `manufacture`
- **THEN** la transacción revierte

### Requirement: Material reciclado trazado
El pasaporte SHALL declarar de 1 a 20 insumos de lotes. Cada lote MUST pertenecer al fabricante, estar Procesado o En fabricante y tener saldo suficiente; los gramos se descuentan on-chain. El reciclado total MUST NOT superar la masa del producto.

#### Scenario: Material ya usado
- **WHEN** se pide más que el saldo disponible del lote
- **THEN** la transacción revierte con `InsufficientMaterial`

#### Scenario: Reciclado mayor que la masa
- **WHEN** la suma de insumos supera la masa declarada
- **THEN** la transacción revierte con `RecycledExceedsMass`

### Requirement: Cálculo de energía y emisiones
El contrato SHALL calcular energía total, porcentaje renovable y emisiones de la energía a partir de usos por tipo (renovable, red, diésel, bencina, leña, otra) con los factores vigentes, y sumar las emisiones de proceso declaradas. Las cifras de consumo son autodeclaradas.

#### Scenario: Energía de red
- **WHEN** se declaran 10 kWh de red con factor 480 y sin emisiones de proceso
- **THEN** el pasaporte guarda 4.800 g de CO2e estimado y 0 % renovable

### Requirement: Tabla de factores
`EnergyFactors` SHALL iniciar en 30, 480, 850, 1000, 400 y 800 g CO2e/kWh. Solo su admin puede cambiar un factor, con máximo 5.000. Un cambio MUST NOT alterar las emisiones ya guardadas.

#### Scenario: Factor fuera de rango
- **WHEN** el admin fija 5.001
- **THEN** la transacción revierte con `FactorTooHigh`

#### Scenario: Cambio posterior
- **WHEN** cambia un factor después de fabricar
- **THEN** el CO2e del pasaporte existente no cambia

### Requirement: Certificación independiente
Solo `VERIFIER_ROLE` distinto del fabricante SHALL certificar un producto Declarado, y MUST cumplir los criterios vigentes: al menos 30 % reciclado, 50 % renovable y como máximo 2.000 g CO2e por kg (valores iniciales).

#### Scenario: Criterios no cumplidos
- **WHEN** se intenta certificar un producto con 20 % reciclado
- **THEN** la transacción revierte con `CriteriaNotMet`

#### Scenario: Fabricante como auditor
- **WHEN** el fabricante intenta certificar su producto
- **THEN** la transacción revierte con `SelfVerification`

### Requirement: Rechazo y revocación
Un `VERIFIER_ROLE` independiente SHALL, con evidencia, rechazar un producto Declarado o revocar uno Certificado. Rechazado y Revocado son finales.

#### Scenario: Revocación
- **WHEN** un auditor desaprueba un producto Certificado
- **THEN** queda Revocado y no puede volver a certificarse

### Requirement: Cambio de criterios
Solo `DEFAULT_ADMIN_ROLE` SHALL cambiar los criterios, con porcentajes de hasta 100 %. El cambio MUST NOT modificar el estado ya certificado; `meetsCleanCriteria` evalúa con los criterios vigentes.

#### Scenario: Criterios más estrictos
- **WHEN** el admin sube el mínimo de reciclado sobre el de un producto Certificado
- **THEN** sigue Certificado y `meetsCleanCriteria` devuelve falso

### Requirement: Datos del pasaporte
Masa, reciclado, estado y datos de fabricación SHALL leerse con `getProduct` y `getManufacturingData`; nombre, URI del informe, insumos y energía por tipo se publican en eventos. `tokenURI` devuelve solo `imageBaseURI`, sin metadatos JSON.

#### Scenario: Consulta de nombre
- **WHEN** un cliente necesita el nombre de un pasaporte
- **THEN** lo obtiene del evento `ProductManufactured`

### Requirement: Fabricar desde la aplicación
El formulario de `/nft` (herramientas, trazabilidad) SHALL validar los datos, mostrar una vista previa del cálculo, subir el informe a IPFS y acuñar el pasaporte a la propia wallet, sin idea inspiradora.

#### Scenario: Lote repetido en el formulario
- **WHEN** se indica dos veces el mismo lote
- **THEN** el formulario no envía la transacción

### Requirement: Consulta y auditoría pública
`/verificacion` SHALL mostrar sin wallet el veredicto, los tres criterios, los datos de fabricación y la cadena de custodia de los lotes; solo cuentas con `VERIFIER_ROLE` ven acciones de auditoría.

#### Scenario: Producto declarado
- **WHEN** alguien consulta un producto aún no auditado
- **THEN** ve si cumple o no los criterios sin presentarlo como certificado
