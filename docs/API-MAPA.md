# API: mapa de reciclaje

`GET /v1/map/points?lat=<-90..90>&lon=<-180..180>`: puntos de reciclaje de OpenStreetMap cerca de una ubicación, leídos de la
capa importada a D1 (ver "Importación"; no se consulta ningún servicio externo al responder). Es
aditivo: un Worker anterior responde `404 not_found`. CORS igual que el resto de la API (`CORS_ORIGINS`).

## Celda y privacidad
- El servidor reduce las coordenadas a una celda de 0,2° y sólo usa la celda: la consulta a D1, la caché en memoria y la
  respuesta no contienen las coordenadas recibidas. El código no las registra.
- Sólo se sirve Chile (ver "Región"); fuera responde 422 `outside_region`.
- `cell` es el **centro** de la celda (p. ej. `-33.4489, -70.6693` da `{ "lat": -33.5, "lon": -70.7 }`).
- Se cubre la celda y 0,2° alrededor (un cuadro de 0,6° x 0,6°), recortado en los polos y el antimeridiano (no lo cruza).
- Las coordenadas viajan en la query string, visible para la infraestructura de Cloudflare (p. ej. `wrangler tail`).
  Recomendación al cliente: redondear antes de enviar (1 decimal basta).

## Región
Por defecto, Chile continental (lat -56 a -17.4, lon -76 a -66) e islas: Isla de Pascua, Salas y Gómez, Desventuradas,
Juan Fernández y Diego Ramírez. Los cuadros son aproximados (el continental incluye franjas de países vecinos) y no
incluyen la Antártica. `MAP_REGIONS` (variable del Worker) los reemplaza, pero la capa
importada sólo tiene Chile: `sur,oeste,norte,este` separados por `;`. Un valor inválido impide
arrancar el backend (en el Worker, toda la API): pruébalo antes de desplegar.

## Respuesta 200
```json
{
  "cell": { "lat": -33.5, "lon": -70.7 },
  "generatedAt": "2026-12-31T12:00:00.000Z",
  "stale": false,
  "source": "OpenStreetMap",
  "attribution": "© OpenStreetMap contributors (ODbL)",
  "truncated": false,
  "items": [
    { "id": "node/123", "category": "punto_limpio", "name": null, "lat": -33.45, "lon": -70.66,
      "materials": ["glass_bottles", "paper"], "address": null, "openingHours": null, "operator": null,
      "website": null, "phone": null, "osmUrl": "https://www.openstreetmap.org/node/123" }
  ]
}
```
- La atribución ODbL **debe mostrarse** junto a los datos.
- `items`: máximo 500 y 1 MB serializado. Si hay más (`truncated: true`) se conservan primero los que no son contenedores y, después, los
  más cercanos al centro de la celda. El cliente calcula la distancia al usuario.
- `materials`: claves OSM `recycling:*` con valor `yes`, sin el prefijo.
- Textos de terceros saneados (sin HTML ni caracteres invisibles, longitudes acotadas). `website` sólo `http`/`https`.
  Aun así, muéstralos como texto, nunca como HTML.
- `generatedAt`: fecha de los datos del extracto importado (no la hora de la consulta).
- `stale: true`: esos datos tienen más de 45 días (la importación semanal está fallando).

## Errores
| Estado | `error.code` | Cuándo |
|---|---|---|
| 400 | `invalid_query` | `lat`/`lon` ausentes o fuera de rango |
| 404 | `not_found` | El backend no sirve el mapa (p. ej. el servidor Node de desarrollo: el mapa necesita D1) |
| 422 | `outside_region` | Coordenadas fuera de la región servida |
| 429 | `rate_limited` | Demasiadas celdas sin copia en memoria |
| 503 | `map_unavailable` | No hay ninguna importación, o D1 falla y no hay copia en memoria |

## Métricas: `GET /v1/map/stats`
Agregados de todo el lote vigente (sólo `osm`), sin parámetros. Aditivo (un Worker anterior responde `404 not_found`).
```json
{
  "total": 3,
  "byCategory": { "punto_limpio": 1, "contenedor": 1, "acopio": 1, "industria": 0, "otro": 0 },
  "materials": [{ "key": "paper", "count": 2 }],
  "dataDate": "2026-12-31T12:00:00.000Z",
  "source": "OpenStreetMap",
  "attribution": "© OpenStreetMap contributors (ODbL)"
}
```
- `materials`: como máximo 8, de mayor a menor (empates por clave). Claves OSM `recycling:*` sin el prefijo, igual que en
  `/points`. `count` es el número de puntos que declaran el material.
- `dataDate`: fecha de los datos del extracto importado. No hay `stale`.
- La atribución ODbL **debe mostrarse** junto a las cifras.
- `503 map_unavailable` sin importación, o si D1 falla y no hay copia en memoria.
- `Cache-Control: public, max-age=3600`. Cada instancia agrega una vez por lote y cada 10 minutos lee sólo qué lote está
  vigente: un punto borrado a mano (ver "Retirar un punto") sigue contado hasta el lote siguiente o hasta que la
  instancia se recicle.

## Categorías (en este orden de prioridad)
| Etiquetas OSM | `category` |
|---|---|
| `amenity=recycling` + `recycling_type=centre` | `punto_limpio` |
| `amenity=recycling` + `recycling_type=container` | `contenedor` |
| `shop=scrap_yard`, `industrial=scrap_yard`, `amenity=waste_transfer_station` | `acopio` |
| `industrial=recycling`, `craft` o `man_made` que contenga `recycl` | `industria` |
| resto (p. ej. `amenity=recycling` sin `recycling_type`) | `otro` |

## Caché y límites
- Los datos están en D1 (`map_points`, `map_sources`; migraciones `0005` y `0006`). Cada instancia del Worker guarda en memoria las
  últimas 30 celdas durante 10 minutos.
- Lecturas a D1 (celdas sin copia en memoria): 20 por IP y 200 en total por hora, **por instancia**.
- `map_cache` (migración `0004`, caché de la antigua consulta a Overpass) queda sin uso; no se borra para poder volver
  al Worker anterior.

## Importación
- Origen: [extracto de Chile de Geofabrik](https://download.geofabrik.de/south-america/chile.html), derivado de
  OpenStreetMap (ODbL), actualizado a diario. Se comprueba con su `.md5`. Una descarga por ejecución; semanal como máximo.
- `scripts/osm-filter.py` (pyosmium) selecciona `amenity=recycling|waste_transfer_station`, `shop=scrap_yard`,
  `industrial=recycling|scrap_yard`, `craft`/`man_made` que contenga `recycl`. Vías y relaciones: centro de su caja.
  `scripts/import-osm.ts` aplica el saneado de `src/map/normalize.ts` y genera `map-points.sql` y `summary.json`.
- Sin datos personales: no se leen las etiquetas de correo; se descarta cualquier texto (también nombre, horario,
  dirección, sitio web y materiales) que contenga un correo o un celular chileno, y los operadores que no se reconozcan
  como organización. El nombre del lugar podría contener el nombre de una persona.
- El SQL es idempotente: inserta un lote nuevo y lo activa sólo si llegó completo. Conserva el lote vigente y el
  anterior; los demás se borran.
- Topes: menos de 100 puntos (`--min-points`, entero >= 1) o más de 10.000 (fijo) no generan SQL. Si el número de
  puntos varía más de ±40 % respecto al lote vigente, la carga falla con `NOT NULL constraint failed: map_sources.batch`
  y se sigue sirviendo el vigente; para aceptarlo, revisar el porqué y relanzar a mano con `allow_big_change`
  (`--allow-big-change` en local).
- Cada punto escribe unas 6 filas (tabla e índices, alta y baja): vigilar la cuota diaria de D1 (100.000 filas
  escritas en el plan gratuito).
- Workflow `.github/workflows/import-osm.yml` (lunes y manual, sólo sobre `main`): el job `build` no tiene entorno ni
  secretos y publica el artefacto `map-points` (`map-points.sql`, `summary.json`); el job `load`, en un runner limpio
  con sólo wrangler (`backend/tools/wrangler`), aplica las migraciones pendientes y carga.

### Secretos
| Entorno de GitHub | Secretos | Permisos del token |
|---|---|---|
| `production-d1` (import-osm, job `load`) | `CLOUDFLARE_API_TOKEN`, `CLOUDFLARE_ACCOUNT_ID` | sólo D1:Edit |
| `production` (deploy-worker) | los mismos nombres, con otro token | ver la cabecera de `deploy-worker.yml` |

`production-d1` hay que crearlo antes de la primera ejecución, limitado a la rama `main`. El job `build` no usa secretos.
El permiso D1:Edit alcanza a toda la base (no sólo al mapa): revisar el artefacto si se exige aprobación.

### Orden de la primera puesta en marcha
1. Crear `production-d1` y sus secretos.
2. Ejecutar `import-osm` (aplica las migraciones y carga). El Worker anterior sigue funcionando: las tablas son nuevas.
3. Ejecutar `deploy-worker`. El mapa arranca ya con datos.
- Otra fuente: añadir filas con otro `source` y su fila en `map_sources`; el Worker hoy sólo sirve `osm` y habrá que
  ampliar la consulta y la atribución.

A mano, desde `backend/` (lo remoto modifica producción: requiere aprobación). La API responde 503 hasta que haya una
importación, así que el orden es migrar, cargar y después desplegar. El entorno Python usa
`scripts/requirements-osm.txt` (Linux x86_64; en otro sistema, `pip install osmium==4.4.0`):
```bash
python3 -m venv ~/.venvs/osm && ~/.venvs/osm/bin/pip install --require-hashes --only-binary :all: -r scripts/requirements-osm.txt
OSM_PYTHON=~/.venvs/osm/bin/python pnpm map:import --out /tmp/osm
pnpm exec wrangler d1 migrations apply toklean-marketplace --remote
pnpm exec wrangler d1 execute toklean-marketplace --remote --file /tmp/osm/map-points.sql
pnpm worker:release --keep-secrets
```
En local, cambiar `--remote` por `--local` (sin el despliegue).

## Volver al lote anterior
Con aprobación del usuario. Intercambia el lote vigente y el anterior (repetirlo deshace el cambio; la memoria del
Worker dura 10 minutos). La próxima importación vuelve a reemplazarlo: desactivar antes el workflow si el origen sigue mal.
```bash
pnpm exec wrangler d1 execute toklean-marketplace --remote --command "UPDATE map_sources SET batch = previous_batch, data_date = previous_data_date, previous_batch = batch, previous_data_date = data_date WHERE source = 'osm' AND previous_batch IS NOT NULL"
```

## Retirar un punto
Corregirlo en OpenStreetMap y relanzar `import-osm` (el extracto tarda hasta un día en reflejarlo). Si urge, con
aprobación del usuario (la próxima importación lo repone si sigue en OSM; la memoria del Worker dura 10 minutos):
```bash
pnpm exec wrangler d1 execute toklean-marketplace --remote --command "DELETE FROM map_points WHERE source = 'osm' AND id = 'node/123'"
```
