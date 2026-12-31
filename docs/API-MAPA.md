# API: mapa de reciclaje

`GET /v1/map/points?lat=<-90..90>&lon=<-180..180>`: puntos de reciclaje de OpenStreetMap cerca de una ubicación. Es
aditivo: un Worker anterior responde `404 not_found`. CORS igual que el resto de la API (`CORS_ORIGINS`).

## Celda y privacidad
- El servidor reduce las coordenadas a una celda de 0,2° y sólo usa la celda: la consulta a Overpass, la caché (D1) y la
  respuesta no contienen las coordenadas recibidas. El código no las registra.
- Sólo se sirve Chile (ver "Región"); fuera responde 422 `outside_region`.
- `cell` es el **centro** de la celda (p. ej. `-33.4489, -70.6693` da `{ "lat": -33.5, "lon": -70.7 }`).
- Se cubre la celda y 0,2° alrededor (un cuadro de 0,6° x 0,6°), recortado en los polos y el antimeridiano (no lo cruza).
- Las coordenadas viajan en la query string, visible para la infraestructura de Cloudflare (p. ej. `wrangler tail`).
  Recomendación al cliente: redondear antes de enviar (1 decimal basta).

## Región
Por defecto, Chile continental (lat -56 a -17.4, lon -76 a -66) e islas: Isla de Pascua, Salas y Gómez, Desventuradas,
Juan Fernández y Diego Ramírez. Los cuadros son aproximados (el continental incluye franjas de países vecinos) y no
incluyen la Antártica. `MAP_REGIONS` los reemplaza: `sur,oeste,norte,este` separados por `;`. Un valor inválido impide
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
- `stale: true`: dato con más de 7 días que no se pudo renovar.

## Errores
| Estado | `error.code` | Cuándo |
|---|---|---|
| 400 | `invalid_query` | `lat`/`lon` ausentes o fuera de rango |
| 404 | `not_found` | El backend no sirve el mapa |
| 422 | `outside_region` | Coordenadas fuera de la región servida |
| 429 | `rate_limited` | Demasiadas celdas sin caché (y no hay dato vencido que servir) |
| 503 | `map_unavailable` | No hay caché y Overpass falla |

## Categorías (en este orden de prioridad)
| Etiquetas OSM | `category` |
|---|---|
| `amenity=recycling` + `recycling_type=centre` | `punto_limpio` |
| `amenity=recycling` + `recycling_type=container` | `contenedor` |
| `shop=scrap_yard`, `industrial=scrap_yard`, `amenity=waste_transfer_station` | `acopio` |
| `industrial=recycling`, `craft` o `man_made` que contenga `recycl` | `industria` |
| resto (p. ej. `amenity=recycling` sin `recycling_type`) | `otro` |

## Caché y protección de Overpass
- D1 `map_cache` (migración `0004`), TTL 7 días; se conservan las 500 celdas consultadas más
  recientemente y las filas sin renovar en 90 días se borran. El servidor Node usa memoria.
- Una consulta a la vez por celda, 20 por IP y 200 en total por hora (sólo celdas sin caché vigente). Tras un fallo, la
  celda espera 60 s. Estos límites son **por instancia** del Worker, no globales.
- Consulta con `timeout` de 20 s (la petición se corta a los 25 s), respuesta máxima 4 MB, máximo 1000 elementos
  (si se alcanza, `truncated: true` y la prioridad se aplica sólo a los recibidos),
  `User-Agent: toklean-map/1.0 (+https://toklean.cl)`, sin seguir redirecciones. Una respuesta cortada (`remark`) no se cachea.
- `OVERPASS_URL` (por defecto `https://overpass-api.de/api/interpreter`). Respeta la política de uso de la instancia.

## Purgar una celda
Para retirar un dato erróneo o que no debe mostrarse sin esperar el TTL. Modifica datos de producción: requiere
aprobación del usuario.

1. Si el error está en OpenStreetMap, corrígelo allí primero: la purga vuelve a descargar lo que OSM tenga (Overpass
   puede tardar unos minutos en reflejarlo).
2. La clave es `floor(lat*5):floor(lon*5)` (p. ej. `-33.45, -70.66` da `-168:-354`). El punto también puede estar en
   las celdas vecinas (cada una cubre 0,2° alrededor); para hallarlas todas, busca por su `id`.
3. Desde `backend/`:
```bash
pnpm exec wrangler d1 execute toklean-marketplace --remote --command "SELECT cell FROM map_cache WHERE data LIKE '%\"node/123\"%'"
pnpm exec wrangler d1 execute toklean-marketplace --remote --command "DELETE FROM map_cache WHERE cell = '-168:-354'"
```
La siguiente petición a la celda consulta Overpass de nuevo. Las respuestas ya entregadas pueden seguir en la caché del
navegador hasta 5 minutos. En el servidor Node la caché está en memoria: se purga reiniciándolo.
