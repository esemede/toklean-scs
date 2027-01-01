# Spec Delta

## MODIFIED Requirements

### Requirement: Contadores de impacto estimados
El panel SHALL calcular los totales desde eventos on-chain y presentar el CO2e como estimación. El material reciclado y su CO2e MUST sumar solo el peso de salida registrado al procesar lotes que no fueron rechazados. El peso declarado al registrar lotes se muestra aparte, sin CO2e.

#### Scenario: Lote rechazado
- **WHEN** un lote procesado y sin consumir es rechazado después
- **THEN** sus kilos dejan de sumar en el material reciclado y en el CO2e

#### Scenario: Lote solo registrado
- **WHEN** un lote se registra y no se ha procesado
- **THEN** suma en lo declarado, pero no en el material reciclado ni en el CO2e

#### Scenario: Lote procesado
- **WHEN** un lote declarado con 100 kg sale del proceso con 80 kg
- **THEN** el material reciclado suma 80 kg

## ADDED Requirements

### Requirement: Hash de idea reproducible
La aplicación SHALL calcular el hash de una idea solo a partir de título, categoría, descripción y adjuntos, de modo que el mismo contenido produzca el mismo hash con independencia de la fecha, la cuenta o el orden de los adjuntos. Si ya está registrado, MUST informarlo sin pedir la firma del registro.

#### Scenario: Mismo contenido en otro momento
- **WHEN** dos cuentas envían el mismo título, categoría, descripción y adjuntos en fechas distintas
- **THEN** obtienen el mismo hash y a la segunda se le indica la idea existente

#### Scenario: Contenido distinto
- **WHEN** cambia una palabra de la descripción
- **THEN** el hash es distinto

### Requirement: Aviso de evidencia repetida
El panel del verificador SHALL enlazar la evidencia de cada árbol pendiente y advertir si su documento o alguna de sus fotos coincide exactamente con la de otro de los 100 árboles más recientes, según los hashes y CID declarados en los documentos. La consulta de un lote SHALL advertir si el hash o la URI de su evidencia de registro coincide con la de otro lote (la URI, entre los 100 más recientes). El aviso MUST NOT decidir por el verificador.

#### Scenario: Foto repetida
- **WHEN** dos árboles tienen documentos distintos que incluyen la misma foto
- **THEN** el panel avisa e identifica el otro árbol

#### Scenario: Comparación incompleta
- **WHEN** no se puede leer la evidencia de algún árbol
- **THEN** el panel indica cuántas quedaron sin comparar

#### Scenario: Lote con evidencia repetida
- **WHEN** se consulta un lote cuyo hash de registro ya usó otro lote
- **THEN** se muestra el aviso con el identificador del otro lote
