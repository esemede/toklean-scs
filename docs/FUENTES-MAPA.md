# Fuentes de datos para el mapa de reciclaje

Investigación del 2026-12-31. **Ninguna fuente se abrió ni se descargó:** la red de la sesión bloquea esos hosts. Todo
lo de abajo (URL, campos, fechas, licencias) viene de títulos y resúmenes de un buscador y está **sin verificar** hasta
abrir la fuente. "No consta" = los resúmenes no lo dicen. Sin licencia confirmada, no se importa.
No es asesoría legal. Hoy el mapa usa sólo OpenStreetMap (`docs/API-MAPA.md`).

## Fuentes

### Con puntos (lugares a mostrar)

| Fuente y URL | Publica | Campos | Cobertura / fecha | Formato | Licencia / reutilización | Cómo importar |
|---|---|---|---|---|---|---|
| [OpenStreetMap](https://www.openstreetmap.org) vía Overpass | Comunidad OSM | coordenadas, nombre, materiales, horario, operador (incompletos) | Chile; continua | API | ODbL, con atribución | Ya en producción |
| [Mapa de puntos limpios / reciclaje](https://puntoslimpios.mma.gob.cl/) | MMA | tipo (limpio/verde), dirección, cómo llegar, administrador; materiales | Nacional; en 6 regiones sólo puntos limpios; "referencial"; fecha no consta | Web; descarga o API no constan | **No consta** | Pedir datos y permiso al MMA. No extraer la web sin permiso |
| [Puntos limpios La Reina](https://datos.gob.cl/dataset/puntos-limpios-ubicacion/resource/943bbd94-3efc-4d37-8d19-2c0274663427) | Municipio, en datos.gob.cl | ubicación, materiales | 1 comuna; 2017 (antiguo) | XLSX; CSV/JSON del portal | CC BY (según resumen) | Script; marcar `sin_verificar` por antigüedad |
| [Puntos verdes y limpios, Valparaíso norte](https://hub.arcgis.com/maps/56255c5638714b7faacd4da0e23a71f2_0/about) | Capa en ArcGIS Hub; atribuida a MMA/CEDEUS (autor de la capa sin confirmar) | ubicación; resto no consta | 4 comunas; 2020 | ArcGIS | "Acceso abierto"; licencia no consta | Consulta GeoJSON del servicio, tras confirmar licencia y autor |
| [Listado de instalaciones de RE Simple](https://resimple.cl/wp-content/uploads/2026/01/IRAs-31DIC.25-Actualizado.pdf) | ReSimple (sistema de gestión, no gubernamental) | tipo, región, comuna, dirección, inicio, días, horarios | Sus puntos; al 31-12-2025 | PDF (sin coordenadas, según encabezado) | **No consta** | Pedir permiso y el dato vigente; geocodificar |
| [Puntos Las Condes](https://www.lascondes.cl/georeferencia/puntos-limpios) | Municipio | no consta | 1 comuna | Web | No consta | Pedir permiso |
| [DondeReciclo](https://dondereciclo.cl/app/residuos/) | Vínculo Verde SpA (privada) | puntos por residuo, región, comuna | Nacional | App/web; sin API conocida | Términos propios; no consta permiso | Sólo con acuerdo escrito |

### Gestores, empresas y sistemas REP

| Fuente y URL | Publica | Campos | Cobertura / fecha | Formato | Licencia / reutilización | Cómo importar |
|---|---|---|---|---|---|---|
| [Gestores destinatarios de residuos no peligrosos](https://datosretc.mma.gob.cl/dataset/gestores-destinatarios-de-residuos-no-peligrosos) | MMA (RETC) | residuos recibidos, cantidades, operaciones; coordenadas y dirección no constan | Nacional; datos 2025 | XLSX | **No consta** (un resumen dice "no provista") | Revisar columnas; filtrar a valorización y a personas jurídicas |
| [Sistemas de gestión REP aprobados](https://datosretc.mma.gob.cl/dataset/sistemas-de-gestion-aprobados) | MMA (RETC) | sistemas aprobados (columnas no constan) | Nacional; 6-11-2025 | XLSX | CC BY (según resumen) | Tabla de referencia; no son puntos |
| [Destinatarios de residuos peligrosos](https://datosretc.mma.gob.cl/dataset/transferencias-fuera-de-sitio) | MMA (RETC) | no consta | Nacional | No consta | ODbL (según resumen) | Fase posterior; no mostrar como punto ciudadano |
| [Listados SEREMI de Salud RM](https://seremi13.redsalud.gob.cl/preguntas-frecuentes/listados/) | SEREMI RM | destinatarios autorizados (columnas no constan) | RM; fechado oct-2022 | PDF | No consta | Carga manual; verificar vigencia de cada autorización |
| [Catálogo de empresas de valorización](https://santiagorecicla.mma.gob.cl/wp-content/uploads/2022/09/Catalogo-Valorizacion_sept2022.pdf) | SEREMI MA RM | empresas por material | RM; sep-2022 | PDF | No consta | Carga manual; confirmar que sigan operando |
| [ANIR](https://anir.cl) | Gremio | socios (no hallé directorio completo) | Nacional; directorio 2025-2027 | Web | No consta | Sólo como pista; pedir listado |
| Neuvol, [Valora+](https://valoramas.cl), [SIGA](https://siga-chile.cl/) (neumáticos), GIRO, ProREP | Sistemas de gestión | redes de puntos; no vi listados | No consta | No consta | No consta | Solicitar datos y permiso |

No hallé: capa nacional descargable (ArcGIS/IDE), redes de puntos de aceites lubricantes ni baterías, ni la URL del mapa
"ReChile" (según prensa, del MMA; puede ser el mismo mapa de arriba). Existe un directorio
`arcgis.mma.gob.cl/server/rest/services/IDE` cuyas capas de residuos hay que revisar. El catastro MMA 2018 (7.186
puntos verdes, 98 limpios, según prensa) es antiguo y no hallé descarga.

Sobre licencias: la [guía de datos abiertos](https://wikiguias.digital.gob.cl/Est%C3%A1ndares/Datos-Abiertos) del Estado
indicaría CC0 por defecto para el catálogo de datos abiertos. No asumirlo para webs, PDF ni otros portales.

## Orden de importación recomendado
0. Habilitar los hosts, abrir cada fuente y registrar licencia, fecha y columnas. Es la compuerta del resto.
1. En paralelo (lo hace el usuario): pedir al MMA la base del mapa y permiso de reutilización (correo o Ley de
   Transparencia). Es la fuente con más valor. Pedir lo mismo a ReSimple, GIRO y sistemas de neumáticos.
2. Datasets con licencia abierta confirmada: datos.gob.cl (buscar más comunas) y sistemas REP aprobados.
3. Base MMA y redes REP, cuando haya permiso.
4. RETC destinatarios (industrias), sólo con licencia y ubicación utilizables.
5. Carga manual desde SEREMI y catálogos, verificando punto por punto.

## Modelo de datos propuesto (migración posterior a `0004`)
- `map_source`: `id`, `name`, `publisher`, `url`, `license`, `license_url`, `attribution`, `permission_ref` (correo o
  resolución), `data_date`, `imported_at`, `enabled` (false sin licencia o permiso).
- `map_point`: `id`, `source_id`, `source_ref` (id en origen; único junto a `source_id`), `category` (las actuales),
  `name`, `lat`, `lon`, `geo_method` (`fuente`/`geocodificado`/`manual`), `address`, `comuna`, `region`,
  `materials` (claves OSM `recycling:*`), `rep_products` (`envases`, `neumaticos`, `pilas`, `aee`, `aceites`,
  `baterias`), `opening_hours`, `operator`, `website`, `verification`
  (`sin_verificar`/`fuente_oficial`/`verificado`/`cerrado`), `verified_at`, `seen_at`, `dedup_group`.
- "Acepta según Ley REP": `rep_products` sólo si la fuente lo declara. Un material no prueba que el punto sea parte de un
  sistema de gestión. Mostrar aparte "acepta" y "adherido a sistema X".
- **Deduplicación con OSM:** candidatos a menos de 50 m con categoría compatible; confirmar por nombre u operador y
  materiales; entre 50 y 150 m, revisión manual. Agrupar con `dedup_group` sin sobrescribir filas. Al mostrar:
  `verificado` > oficial reciente > OSM, conservando las atribuciones de todo lo que se muestre.
- **ODbL:** guardar OSM separado y enlazar al servir. Mezclar en una sola base derivada puede obligar a publicarla bajo
  ODbL; revisar antes (`cumplimiento`). Subir datos CC BY a OSM exige además permiso del titular.
- API: hoy `source` y `attribution` son únicos. Agregar, de forma aditiva, `sources[]` y `sourceId`/`verification` por punto.
- Geocodificación: el servicio público Nominatim no es para cargas masivas; elegir uno cuya licencia permita guardar.

## Datos personales
No recolectar nombres, teléfonos, correos, domicilios ni fotos de recicladores de base. Importar lista blanca de columnas.
En RETC y SEREMI puede haber personas naturales como titulares: excluirlas. Un punto operado por recicladores de base se
registra con la organización o el municipio. Revisar con `cumplimiento` la Ley 21.719 (vigencia desde el 1-12-2026).

## Hosts a permitir para descargar
Primera tanda (exactos, sin comodines):
`datos.gob.cl`, `datosretc.mma.gob.cl`, `retc.mma.gob.cl`, `puntoslimpios.mma.gob.cl`, `arcgis.mma.gob.cl`,
`ide.mma.gob.cl`, `santiagorecicla.mma.gob.cl`, `hub.arcgis.com`, `seremi13.redsalud.gob.cl`, `resimple.cl`,
`wikiguias.digital.gob.cl`.

Segunda tanda: `mma.gob.cl`, `economiacircular.mma.gob.cl`, `www.geoportal.cl`, `www.lascondes.cl`, `anir.cl`,
`valoramas.cl`, `siga-chile.cl`, `dondereciclo.cl`, `overpass-api.de`.

El servidor de datos de la capa de ArcGIS Hub puede ser otro host (`services*.arcgis.com`): se sabrá al abrirla.
