# impacto-nft Specification

## Purpose
Registro verificable de árboles, ideas, lotes de reciclaje y jornadas de limpieza como NFT, con evidencias en IPFS, separación entre quien declara y quien verifica, y vistas públicas en la aplicación.

## Requirements

### Requirement: Roles y pausa comunes
Los contratos de impacto SHALL usar `AccessControl`: solo `DEFAULT_ADMIN_ROLE` concede roles y cambia `imageBaseURI`, y solo `PAUSER_ROLE` pausa. En pausa MUST bloquearse las acciones de registro, verificación y movimiento de NFT.

#### Scenario: Acción en pausa
- **WHEN** un contrato de impacto está en pausa y alguien registra una acción
- **THEN** la transacción revierte

### Requirement: Registro de árbol
Cualquier cuenta SHALL poder registrar un árbol con especie no vacía, coordenadas válidas, fecha no futura (0 = ahora) y hash de evidencia. Recibe el NFT en estado Pendiente y queda fija como plantadora aunque lo transfiera.

#### Scenario: Sin evidencia
- **WHEN** se llama `plant` con hash de evidencia 0
- **THEN** la transacción revierte con `EmptyEvidence`

### Requirement: Verificación independiente del árbol
Solo `VERIFIER_ROLE`, distinto del plantador y del dueño, SHALL aprobar o rechazar un árbol Pendiente con evidencia. Al aprobar fija el CO2 anual estimado, que MUST NOT superar 500 kg.

#### Scenario: Auto-verificación
- **WHEN** el plantador con rol verificador verifica su árbol
- **THEN** la transacción revierte con `SelfVerification`

#### Scenario: Estimación excesiva
- **WHEN** se aprueba con 501 kg/año
- **THEN** la transacción revierte con `Co2EstimateTooHigh`

### Requirement: Seguimiento del árbol
Solo `VERIFIER_ROLE` independiente SHALL registrar controles de un árbol Verificado, Creciendo o Maduro, con salud de 0 a 100 y estado Creciendo, Maduro o Muerto (Maduro no vuelve a Creciendo). El dueño o plantador puede reportar avances, que solo emiten un evento.

#### Scenario: Árbol muerto
- **WHEN** un control marca el árbol como Muerto
- **THEN** su CO2 estimado deja de crecer desde ese momento

### Requirement: Autoría de ideas
`proposeIdea` SHALL exigir título de 1 a 120 bytes y un hash de contenido no repetido. El autor queda fijo y el NFT declara 5 % de regalías ERC-2981.

#### Scenario: Hash repetido
- **WHEN** se registra un hash ya registrado
- **THEN** la transacción revierte con `IdeaAlreadyRegistered`

### Requirement: Respaldo y curaduría de ideas
Una cuenta distinta del autor SHALL respaldar una idea no rechazada una sola vez. Solo `VERIFIER_ROLE` distinto del autor puede pasar una idea Propuesta o En revisión a En revisión, Aprobada o Rechazada.

#### Scenario: Autor se respalda
- **WHEN** el autor llama `endorse`
- **THEN** la transacción revierte con `AuthorCannotEndorse`

### Requirement: Implementaciones de ideas
Solo `VERIFIER_ROLE`, distinto del implementador, SHALL registrar con evidencia una implementación de una idea Aprobada o Implementada.

#### Scenario: Idea no aprobada
- **WHEN** se registra una implementación de una idea Propuesta
- **THEN** la transacción revierte con `InvalidStatus`

### Requirement: Registro de lote
Solo `COLLECTOR_ROLE` SHALL crear un lote con material (16 tipos), peso mayor que 0, origen no vacío y evidencia. RAEE y baterías quedan marcados como peligrosos.

#### Scenario: Cuenta sin rol
- **WHEN** una cuenta sin `COLLECTOR_ROLE` llama `registerCollection`
- **THEN** la transacción revierte

### Requirement: Custodia en dos pasos
La custodia SHALL cambiar solo con `dispatch` del custodio y `acceptBatch` del receptor, siguiendo recolección a acopio, clasificado a reciclador y procesado a fabricante. El receptor MUST tener el rol del destino, y para un peligroso no procesado también `HAZARDOUS_HANDLER_ROLE` al despachar.

#### Scenario: Transferencia libre
- **WHEN** el dueño intenta `transferFrom` de un lote
- **THEN** la transacción revierte con `TransferOnlyViaHandoff`

#### Scenario: Peligroso sin gestor autorizado
- **WHEN** se despacha un lote de baterías a un acopio sin rol de peligrosos
- **THEN** la transacción revierte con `MissingRole`

### Requirement: Balance de masa
Al aceptar, el peso MUST ser mayor que 0 y no superar en más de 2 % el anterior. Al clasificar (acopio) o procesar (reciclador) MUST NOT superar el anterior.

#### Scenario: Peso inflado
- **WHEN** el receptor declara 3 % más que el peso anterior
- **THEN** la transacción revierte con `WeightExceedsTolerance`

### Requirement: Rechazo de lotes
El custodio o un `VERIFIER_ROLE` SHALL poder rechazar con evidencia un lote que no esté consumido, rechazado ni parcialmente consumido.

#### Scenario: Lote usado en parte
- **WHEN** se rechaza un lote con material ya consumido
- **THEN** la transacción revierte con `InvalidStage`

### Requirement: Jornada de limpieza
Solo `ORGANIZER_ROLE` SHALL crear campañas con fin posterior al inicio. Solo `VERIFIER_ROLE` distinto del organizador puede finalizarlas, una vez, desde su fin, con raíz Merkle, total pesado y evidencia.

#### Scenario: Finalizar antes de tiempo
- **WHEN** se finaliza una campaña que no ha terminado
- **THEN** la transacción revierte con `CampaignNotEnded`

### Requirement: Insignia de limpieza intransferible
Cualquiera SHALL poder reclamar, para un participante, su insignia con una prueba Merkle válida, una vez por campaña, sin que la suma de gramos supere el total. La insignia MUST NOT transferirse; su titular puede quemarla.

#### Scenario: Transferencia de insignia
- **WHEN** el titular intenta transferirla
- **THEN** la transacción revierte con `Soulbound`

#### Scenario: Doble reclamo
- **WHEN** se reclama dos veces para el mismo participante y campaña
- **THEN** la transacción revierte con `AlreadyClaimed`

### Requirement: Subida de evidencias a IPFS
`POST /api/ipfs/upload` SHALL exigir un mensaje firmado por wallet con vigencia máxima de 1 h y aceptar hasta 10 MB (por defecto) de JPEG, PNG, WebP, HEIC, JSON, PDF o MP4 cuyo contenido corresponda al tipo. Devuelve CID y keccak256. No exige rol.

#### Scenario: Sin autorización
- **WHEN** llega una subida sin firma válida o expirada
- **THEN** responde 401

#### Scenario: Contenido falso
- **WHEN** los primeros bytes no corresponden al tipo declarado
- **THEN** responde 415

### Requirement: Funciones disponibles en la aplicación
La aplicación SHALL permitir plantar árbol, proponer y respaldar ideas, consultar lotes, consultar sin wallet árboles y productos en `/verificacion`, y a un verificador aprobar o rechazar árboles pendientes. No ofrece pantallas para custodia de lotes, limpiezas, controles ni curaduría.

#### Scenario: Panel sin rol
- **WHEN** una wallet sin `VERIFIER_ROLE` de árbol ni de producto abre el panel
- **THEN** ve un aviso de que no es verificadora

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
