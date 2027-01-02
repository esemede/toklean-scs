# Spec Delta

## ADDED Requirements

### Requirement: Datos permitidos

El canal privado SHALL guardar, por pedido u operación, datos de entrega, seguimiento, datos de cobro y titular del pagador simulados, comprobantes simulados y pruebas de disputa. MUST rechazar tipos no definidos y MUST NOT ofrecer mensajes libres fuera de una disputa.

#### Scenario: Tipo desconocido

- **WHEN** se envía un dato de un tipo no definido
- **THEN** responde 422 `invalid_body`

### Requirement: Cifrado en reposo y ubicación

Los datos SHALL guardarse en D1 cifrados con AES-256-GCM y una clave `TRADE_DATA_KEY` distinta de la bóveda, ligados a red, contrato, tipo, operación y autor. MUST NOT enviarse a la cadena, IPFS, registros ni analítica. Sin clave válida el canal MUST responder no disponible.

#### Scenario: Fila copiada a otra operación

- **WHEN** se copia el cifrado de una operación en otra
- **THEN** el descifrado falla y no se entrega nada

#### Scenario: Sin clave

- **WHEN** falta `TRADE_DATA_KEY`
- **THEN** responde 503 `private_channel_unavailable`

### Requirement: Escritura por una parte

Solo una parte del pedido u operación, o el creador de una oferta para sus propios datos, comprobados en la cadena y con firma de un solo uso, SHALL escribir. El canal MUST aceptar solo el tipo que corresponde a su rol y MUST NOT permitir cambiar los datos de cobro después de tomada la operación.

#### Scenario: Cuenta ajena

- **WHEN** firma una wallet que no es parte
- **THEN** responde 403 `not_party`

#### Scenario: Cambio de la cuenta de cobro

- **WHEN** el vendedor intenta reemplazar sus datos con la operación abierta
- **THEN** responde 409 `payout_locked`

### Requirement: Lectura por la contraparte

Solo la contraparte SHALL leer los datos, con firma de un solo uso y estado leído de la cadena: la dirección de entrega, desde `Paid`; los datos de cobro, desde que toma la operación. Terminada la operación, la lectura de ambos MUST cerrarse.

#### Scenario: Dirección de entrega

- **WHEN** el vendedor consulta un pedido Paid
- **THEN** recibe la dirección que dejó el comprador

#### Scenario: Oferta sin tomar

- **WHEN** alguien pide los datos de cobro sin haber tomado la oferta
- **THEN** responde 403 `not_party`

#### Scenario: Operación terminada

- **WHEN** la contraparte pide la dirección de un pedido Completed
- **THEN** responde 409 `record_closed`

### Requirement: Acceso del árbitro

Una cuenta con rol de árbitro, que no sea parte, SHALL leer los datos solo mientras exista una disputa abierta. Cada acceso MUST registrarse con cuenta, fecha y operación, y las partes SHALL poder ver ese registro.

#### Scenario: Sin disputa

- **WHEN** el árbitro pide datos de una operación sin disputa
- **THEN** responde 403 `no_open_dispute`

#### Scenario: Con disputa

- **WHEN** lee las pruebas de una disputa abierta
- **THEN** las recibe y las partes ven el acceso

### Requirement: Pruebas de disputa

Cada parte SHALL aportar texto de hasta 2.000 caracteres y hasta 3 imágenes PNG, JPEG o WebP de 500 KB. El backend MUST rechazar imágenes con metadatos EXIF, que la web SHALL quitar antes de enviar.

#### Scenario: Imagen con ubicación

- **WHEN** llega una imagen con EXIF a la API
- **THEN** responde 422 `exif_present`

### Requirement: Retención y transparencia

Los datos SHALL borrarse 30 días después de terminar la operación, o 180 si hubo disputa. La web MUST explicar quién puede leerlos, hasta cuándo, y que el operador de ToKlean tiene la capacidad técnica de descifrarlos.

#### Scenario: Borrado programado

- **WHEN** pasan 30 días desde que terminó una operación sin disputa
- **THEN** la fila cifrada ya no existe

#### Scenario: Aviso previo

- **WHEN** un usuario va a guardar su dirección
- **THEN** ve el aviso antes de firmar, sin la expresión "cifrado de extremo a extremo"
