# plataforma-web Specification

## Purpose
Base común de ToKlean: conexión de wallet, interfaz en español e inglés, dominio canónico, indexador y API `/v1` del Worker (incluidos logs crudos) y subida de archivos y metadatos a IPFS.

## Requirements

### Requirement: Conexión de wallet
El frontend SHALL conectar wallets con Reown AppKit cargado en diferido, con la red de `VITE_PUBLIC_CHAIN_ID` como predeterminada (137 si falta), y MUST mantener desactivada la analítica de AppKit.

#### Scenario: Pulsar Conectar antes de la carga
- **WHEN** el usuario pulsa "Conectar" y AppKit aún no cargó
- **THEN** se carga y se abre el modal

### Requirement: Idiomas es y en
La interfaz SHALL ofrecer español e inglés, eligiendo el idioma guardado, si no el del navegador y si no español, y MUST persistir la elección y reflejarla en `<html lang>`.

#### Scenario: Navegador en inglés sin preferencia
- **WHEN** no hay idioma guardado y el navegador prefiere `en-US`
- **THEN** la interfaz se muestra en inglés

#### Scenario: Cambio manual
- **WHEN** el usuario elige ES
- **THEN** la interfaz cambia y la elección se conserva al recargar

### Requirement: Dominio canónico
La función de Pages SHALL redirigir con 301 `www.toklean.cl` a `toklean.cl` conservando ruta y consulta.

#### Scenario: Visita a www
- **WHEN** se pide `https://www.toklean.cl/mapa?x=1`
- **THEN** responde 301 a `https://toklean.cl/mapa?x=1`

### Requirement: Indexación del marketplace
El cron SHALL ejecutarse cada minuto, indexar con 2 confirmaciones en tramos de 2.000 bloques (máximo 5 por corrida), usar los eventos solo para saber qué cambió y releer el estado de los contratos, persistiéndolo en D1.

#### Scenario: Pedido creado
- **WHEN** aparece `OrderCreated`
- **THEN** se releen el pedido, su publicación y el comercio desde los contratos

### Requirement: Índice de logs crudos
El Worker SHALL guardar sin duplicar los logs de los contratos de `LOGS_ADDRESSES` desde `LOGS_START_BLOCK`, consultando como máximo 10 direcciones por llamada RPC; si un grupo falla, el cursor MUST NOT avanzar.

#### Scenario: Fallo parcial del RPC
- **WHEN** una de las consultas por grupo falla
- **THEN** el tramo completo se reintenta en la corrida siguiente

### Requirement: Endpoint de logs
`GET /v1/logs?address&limit` SHALL devolver los logs más recientes primero, con `fromBlock`, `lastBlock`, `addresses` y `truncated`; `limit` va de 1 a 5.000 (2.000 por defecto). Sin índice responde 404.

#### Scenario: Más resultados que el límite
- **WHEN** hay más logs que `limit`
- **THEN** `truncated` es `true`

#### Scenario: Límite inválido
- **WHEN** `limit=6000`
- **THEN** responde 400 `invalid_query`

### Requirement: Lectura de historial en el cliente
El frontend SHALL leer eventos desde `/v1/logs` y completar desde la cadena solo los bloques posteriores; si la API falla, está truncada o no indexa el contrato, MUST usar la cadena.

#### Scenario: API caída
- **WHEN** `/v1/logs` no responde en 8 segundos
- **THEN** se escanea la cadena

### Requirement: Contrato común de la API
La API SHALL responder JSON con errores `{error:{code,message}}`, 404 en rutas inexistentes y 500 genérico sin detalles internos, y enviar CORS solo a los orígenes configurados, respondiendo `OPTIONS` con 204.

#### Scenario: Origen no permitido
- **WHEN** un sitio ajeno llama desde el navegador
- **THEN** la respuesta no incluye `access-control-allow-origin`

### Requirement: Configuración, salud y sincronización
La API SHALL publicar `/v1/config` (red, contratos, funciones y límites de subida), `/health` (estado del índice en la instancia) y `POST /v1/sync`, que indexa de inmediato compartiendo una sola corrida entre llamadas concurrentes.

#### Scenario: Sincronizar tras una transacción
- **WHEN** el cliente llama `POST /v1/sync`
- **THEN** responde `ok` con `lastBlock` y `head`

### Requirement: Cuentas de prueba ocultas en el marketplace
Los listados de publicaciones, comercios y pedidos y `/v1/stats` MUST excluir las cuentas de `HIDDEN_ACCOUNTS`; las consultas por identificador siguen respondiendo.

#### Scenario: Publicación de cuenta de prueba
- **WHEN** se lista `/v1/listings`
- **THEN** no aparece, pero `/v1/listings/:id` la devuelve

### Requirement: Subida firmada de imágenes y metadatos
`POST /v1/media` (PNG, JPEG o WebP reales, 2 MB) y `POST /v1/metadata` (esquema `listing` o `merchant`, 32 KB) SHALL exigir firma de wallet sobre el SHA-256 con 5 minutos de tolerancia, limitar a 60 por hora por cuenta y fijar en IPFS vía Pinata. Publicar `listing` exige comercio aprobado.

#### Scenario: SVG
- **WHEN** se sube un SVG
- **THEN** responde 415 `unsupported_media`

#### Scenario: Comercio no aprobado
- **WHEN** una cuenta no aprobada sube metadata `listing`
- **THEN** responde 403 `not_merchant`

#### Scenario: Metadata válida
- **WHEN** un comercio aprobado sube metadata que cumple el esquema
- **THEN** se canonicaliza, se guarda y se devuelven `uri` y `uriHash`

### Requirement: Subida de evidencias
`POST /api/ipfs/upload` SHALL exigir autorización firmada de hasta 1 hora y aceptar JPEG, PNG, WebP, HEIC, JSON, PDF o MP4 de hasta 10 MB (configurable) cuyos bytes coincidan con el tipo; devuelve CID, URI y keccak256. Sin `PINATA_JWT` responde 503.

#### Scenario: Tipo falseado
- **WHEN** se declara `image/png` con contenido que no es PNG
- **THEN** responde 415

#### Scenario: Sin autorización
- **WHEN** falta la cabecera firmada o expiró
- **THEN** responde 401

### Requirement: Descarga segura de metadata
El indexador MUST descargar metadata solo de `ipfs://`, del propio backend o de hosts permitidos, sin seguir redirecciones, con tope de 64 KB, y aceptar una URI solo si su keccak256 coincide con el hash on-chain.

#### Scenario: Host no permitido
- **WHEN** la URI es `https` de un host no listado
- **THEN** no se descarga y la metadata queda inválida

### Requirement: Límites de uso de las subidas
Las rutas `POST /api/ipfs/upload`, `POST /v1/media` y `POST /v1/metadata` SHALL limitar las subidas por cuenta y por origen de red (IPv4 o prefijo IPv6 /64) en una ventana deslizante de una hora y MUST responder 429 al superar un límite, sin enviar el archivo al almacenamiento. Los contadores son por instancia, no un total global exacto.

#### Scenario: Cuenta sobre el límite
- **WHEN** una cuenta autorizada supera su máximo de subidas por hora
- **THEN** responde 429 y el archivo no se almacena

#### Scenario: Origen de red sobre el límite
- **WHEN** varias cuentas suben desde el mismo origen de red y superan su máximo por hora
- **THEN** responde 429 y el archivo no se almacena

#### Scenario: Intentos rechazados
- **WHEN** una red agota su máximo de intentos con autorización inválida
- **THEN** los siguientes responden 429 y no consumen el cupo de subidas válidas de esa red

#### Scenario: Uso normal
- **WHEN** una cuenta registra una evidencia con cinco fotos y su documento dentro del límite
- **THEN** todas las subidas se aceptan con una sola autorización de evidencias

#### Scenario: Ventana vencida
- **WHEN** pasa una hora desde las subidas que agotaron el límite
- **THEN** la cuenta puede volver a subir

### Requirement: Valores de los límites de subida
Por hora, `/api/ipfs/upload` SHALL admitir 60 subidas por cuenta, 300 por red, 120 intentos rechazados por red y 1.000 por instancia. `/v1/media` y `/v1/metadata`, en conjunto, SHALL admitir 60 por cuenta (`UPLOADS_PER_HOUR`), 180 por red, 180 rechazados por red y 1.200 por instancia.

#### Scenario: Evidencia 61 de una cuenta
- **WHEN** una cuenta envía su evidencia número 61 en una hora a la misma instancia
- **THEN** responde 429 con `code` `rate_limited` y `retry-after`

#### Scenario: Cupo configurado en el Worker
- **WHEN** cambia `UPLOADS_PER_HOUR`
- **THEN** los límites por red, de rechazos y por instancia del Worker cambian en proporción (3, 3 y 20 veces)

### Requirement: Comprobación de contenido contra el hash on-chain
Junto a las evidencias con hash on-chain que muestra, la aplicación SHALL permitir descargar el contenido y comparar su keccak256 con el registrado. MUST distinguir tres resultados: coincide, no coincide y no se pudo comprobar. Solo descarga de IPFS o de un archivo de GitHub fijado a un commit, hasta 10 MB y 20 segundos.

#### Scenario: Contenido íntegro
- **WHEN** se comprueba una evidencia cuyos bytes producen el hash registrado
- **THEN** se indica que coincide

#### Scenario: Contenido distinto
- **WHEN** los bytes descargados producen otro hash
- **THEN** se advierte que no coincide

#### Scenario: Descarga fallida
- **WHEN** la descarga falla, vence el plazo o supera el tamaño máximo
- **THEN** se indica que no se pudo comprobar, sin afirmar que fue alterado

### Requirement: Errores en el idioma de la interfaz
Los errores propios de la aplicación, los códigos de error de la API y los de la subida de evidencias SHALL mostrarse en el idioma elegido, español o inglés. Un código sin traducción MUST mostrar un mensaje genérico en ese idioma.

#### Scenario: Wallet no disponible en inglés
- **WHEN** la interfaz está en inglés y el modal de conexión no se puede abrir
- **THEN** el aviso aparece en inglés

#### Scenario: Error de la API en inglés
- **WHEN** la interfaz está en inglés y la API responde `rate_limited`
- **THEN** se muestra su traducción al inglés y no el texto en español del servidor

#### Scenario: Código desconocido
- **WHEN** la API responde un código sin traducción
- **THEN** se muestra un mensaje genérico en el idioma elegido

### Requirement: Código en los errores de subida
Las respuestas de error de `POST /api/ipfs/upload` SHALL incluir un `code` estable además del texto `error`.

#### Scenario: Tipo no permitido
- **WHEN** se sube un archivo de un tipo no permitido
- **THEN** responde 415 con `code` y `error`
