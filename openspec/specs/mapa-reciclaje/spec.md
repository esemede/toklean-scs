# mapa-reciclaje Specification

## Purpose
Mostrar en Chile dónde entregar o gestionar residuos usando datos comunitarios de OpenStreetMap (ODbL), importados por lotes a D1, servidos por la API y presentados en `/mapa` y en la portada, sin enviar la posición exacta del usuario a ToKlean.

## Requirements

### Requirement: Importación semanal del extracto
El workflow `import-osm` SHALL ejecutarse los lunes y a mano, solo sobre `main`: descarga el extracto de Chile de Geofabrik, comprueba host y `.md5`, genera SQL en un job sin secretos y lo carga a D1 en otro job.

#### Scenario: Integridad fallida
- **WHEN** el md5 no coincide o la descarga se redirige fuera de `download.geofabrik.de`
- **THEN** la importación falla sin generar SQL

### Requirement: Selección y clasificación
La importación SHALL tomar elementos de reciclaje, estaciones de transferencia y chatarrerías, y clasificarlos como `punto_limpio`, `contenedor`, `acopio`, `industria` u `otro`; los materiales son las claves `recycling:*` con valor `yes` (máximo 40).

#### Scenario: Centro de reciclaje
- **WHEN** un elemento tiene `amenity=recycling` y `recycling_type=centre`
- **THEN** su categoría es `punto_limpio`

#### Scenario: Sin tipo
- **WHEN** tiene `amenity=recycling` sin `recycling_type` ni otra etiqueta reconocida
- **THEN** su categoría es `otro`

### Requirement: Saneado y datos personales
La importación MUST quitar HTML y caracteres invisibles, aceptar sitios web solo `http`/`https`, descartar textos que contengan correo o celular chileno y omitir operadores que no se reconozcan como organización.

#### Scenario: Operador que parece persona
- **WHEN** `operator` no contiene ninguna palabra de organización reconocida
- **THEN** el punto se importa sin operador

### Requirement: Activación segura de lotes
Un lote SHALL activarse solo si llega completo; MUST NOT generarse SQL con menos de 100 o más de 10.000 puntos, ni activarse si varía más de ±40 % respecto al vigente salvo `allow_big_change`. Se conservan el lote vigente y el anterior.

#### Scenario: Caída brusca de puntos
- **WHEN** el lote nuevo tiene la mitad de puntos que el vigente y no se permitió el cambio
- **THEN** la carga falla y se sigue sirviendo el lote vigente

### Requirement: Consulta de puntos por celda
`GET /v1/map/points?lat&lon` SHALL reducir las coordenadas a una celda de 0,2 grados y devolver los puntos de la celda y 0,2 grados alrededor, con centro de celda, fecha de los datos, `stale` (más de 45 días), fuente y atribución ODbL.

#### Scenario: Consulta en Santiago
- **WHEN** se piden `lat=-33.4489&lon=-70.6693`
- **THEN** la respuesta indica la celda `{lat:-33.5, lon:-70.7}` y no repite las coordenadas recibidas

#### Scenario: Parámetros inválidos
- **WHEN** falta `lat` o está fuera de rango
- **THEN** responde 400 `invalid_query`

### Requirement: Cobertura limitada a Chile
La API MUST responder 422 `outside_region` fuera de Chile continental e insular aproximado, salvo que `MAP_REGIONS` defina otros cuadros.

#### Scenario: Coordenadas fuera de Chile
- **WHEN** se piden puntos en Madrid
- **THEN** responde 422 `outside_region`

### Requirement: Topes y orden de la respuesta
La respuesta SHALL contener como máximo 500 puntos y 1 MB, priorizando los que no son contenedores y luego los más cercanos al centro de la celda, e indicar `truncated` si se recortó.

#### Scenario: Zona densa
- **WHEN** la zona tiene más de 500 puntos
- **THEN** devuelve 500 o menos con `truncated: true`

### Requirement: Caché y límites de lectura
Cada instancia SHALL cachear hasta 30 celdas por 10 minutos y limitar las lecturas a D1 a 20 por IP y 200 en total por hora; con copia vencida MUST servirla antes que fallar.

#### Scenario: Cupo agotado sin copia
- **WHEN** una IP agotó su cupo y pide una celda no cacheada
- **THEN** responde 429 `rate_limited`

#### Scenario: Sin importación
- **WHEN** no hay ningún lote y no existe copia en memoria
- **THEN** responde 503 `map_unavailable`

### Requirement: Estadísticas del lote vigente
`GET /v1/map/stats` SHALL devolver total, conteo por las cinco categorías, hasta 8 materiales más frecuentes, fecha de datos, fuente y atribución, con caché HTTP de 1 hora.

#### Scenario: Estadísticas disponibles
- **WHEN** existe un lote vigente
- **THEN** `total` es la suma de las cinco categorías

### Requirement: Privacidad de la ubicación en el cliente
El frontend MUST enviar a la API solo coordenadas redondeadas a 1 decimal, calcular las distancias en el dispositivo y pedir la ubicación únicamente al pulsar el botón. La página informa que OpenFreeMap recibe IP y zonas cargadas del mapa base.

#### Scenario: Usar mi ubicación
- **WHEN** el usuario pulsa el botón y concede permiso
- **THEN** la consulta lleva la posición redondeada y se numeran los 5 puntos más cercanos

#### Scenario: Permiso denegado
- **WHEN** el usuario deniega el permiso
- **THEN** se muestra un aviso y se mantiene la zona actual (Santiago por defecto)

### Requirement: Página del mapa con lista alternativa
`/mapa` SHALL ofrecer mapa y lista, filtros por categoría y material, ficha del punto, "Buscar en esta zona" tras mover más de 5 km, aviso de datos comunitarios no verificados y atribución visible. Sin WebGL o sin mapa base la lista MUST seguir funcionando.

#### Scenario: Filtro por material
- **WHEN** se elige un material
- **THEN** se ocultan los puntos que no lo declaran, incluidos los sin información

#### Scenario: Falla el mapa
- **WHEN** el mapa no puede crearse o cargar su estilo
- **THEN** se avisa y la ficha se abre dentro de la lista

### Requirement: Resumen en la portada
La portada SHALL mostrar total, puntos limpios, contenedores, acopio y hasta 5 materiales con fecha y atribución cuando haya estadísticas; sin ellas MUST dejar solo el texto y el enlace a `/mapa`.

#### Scenario: API sin mapa
- **WHEN** `/v1/map/stats` falla
- **THEN** la sección no muestra cifras y conserva el enlace
