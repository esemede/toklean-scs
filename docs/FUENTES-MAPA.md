# Fuentes de datos para el mapa de reciclaje

Investigación y verificación del 2026-12-31. **Verificado** = abierto en la fuente ese día (`curl`, sólo lectura).
**No verificado** = sólo título o resumen de un buscador. Sin licencia abierta no se descarga ni se importa.
No es asesoría legal. Hoy el mapa usa sólo OpenStreetMap (`docs/API-MAPA.md`). Nada se importó a la base.

## Resultado
- **Puntos de entrega ciudadana confirmados y con licencia abierta: ninguno.** La fuente que los tiene (MMA puntos
  limpios) no publica licencia.
- **Establecimientos con coordenadas y licencia CC BY (RETC, declaraciones 2024):** 673 personas jurídicas entre
  instalaciones de recepción y almacenamiento (IRAR) y destinatarios finales; 538 sin contar los que sólo eliminan;
  214 si además se exige rubro "Gestores de residuos". Son industria/acopio: **no consta que reciban al público** (hay
  mineras y fábricas que declaran sus propios residuos).

## Verificado en la fuente
RETC = portal de datos abiertos del MMA. La licencia es la que muestra cada ficha (sin versión).

| Fuente | Licencia (texto de la ficha) | Fecha | Formato y campos | Coordenadas y registros |
|---|---|---|---|---|
| [IRAR, residuos no peligrosos](https://datosretc.mma.gob.cl/dataset/instalacion-de-recepcion-y-almacenamiento-de-residuos-no-peligrosos) | "Creative Commons Attribution" | 2020-2024; ficha 13-01-2026 | XLSX/CSV. Razón social, RUT, establecimiento, rubro, comuna, región, latitud, longitud, LER, tratamiento, toneladas | 2024: 14.830 filas, 202 establecimientos, todos con coordenadas; 194 personas jurídicas |
| [Destinatarios finales, no peligrosos](https://datosretc.mma.gob.cl/dataset/destinatarios-de-residuos-industriales-no-peligrosos) | "Creative Commons Attribution" | 2014-2024; ficha 6-05-2026 | Igual que IRAR | 2024: 39.395 filas, 520 establecimientos, todos con coordenadas; 485 jurídicas |
| [Destinatarios de residuos peligrosos](https://datosretc.mma.gob.cl/dataset/transferencias-fuera-de-sitio) | "Open Data Commons Open Database License (ODbL)" | 2006-2025; ficha 2-11-2026 | XLSX/CSV. Razón social, RUT, lat, long, comuna, tipo de residuo | 2025: 13.773 filas, 91 establecimientos con coordenadas; 88 jurídicas |
| [Sistemas de gestión REP aprobados](https://datosretc.mma.gob.cl/dataset/sistemas-de-gestion-aprobados) | "Creative Commons Attribution" | recurso "06-11-2025" | XLSX. Nombre, producto, categoría, tipo, fecha de aprobación | 35 filas; sin coordenadas (no son puntos) |
| [Gestores destinatarios, no peligrosos](https://datosretc.mma.gob.cl/dataset/gestores-destinatarios-de-residuos-no-peligrosos) | "No se ha provisto de una licencia" | 2025; ficha 7-10-2026 | XLSX | No descargado: columnas y registros sin ver |
| [Mapa de puntos limpios](https://puntoslimpios.mma.gob.cl/) (MMA) | No publica (no hallé términos en la página) | No consta | Mapa web; su código consulta `/api/points/geo?lat&lon&distance`: tipo, lat, lng, materiales, dirección, administrador | Sí tiene coordenadas; total desconocido (no se consultó el dato). La página lo declara "referencial" |
| [Santiago Recicla, mapa](https://santiagorecicla.mma.gob.cl/mapa/) | No hallé licencia | - | Incrusta el mapa anterior; la página "Donde reciclo" lista 54 empresas por nombre | No es fuente aparte |
| [Catálogo de valorización RM](https://santiagorecicla.mma.gob.cl/wp-content/uploads/2022/09/Catalogo-Valorizacion_sept2022.pdf) | No hallé licencia | archivo del 13-01-2026, catálogo sep-2022 | PDF (281 kB) | No descargado |
| [ReSimple, listado de instalaciones](https://resimple.cl/wp-content/uploads/2026/01/IRAs-31DIC.25-Actualizado.pdf) | El sitio dice "Todos los derechos reservados"; sus [términos](https://resimple.cl/terminos-y-condiciones/) (de la app) reservan sus contenidos | al 31-12-2025 | PDF | Existe; no descargado. Requiere permiso escrito |
| [IDE MMA](https://ide.mma.gob.cl/condiciones-de-uso) | Condiciones: información "de carácter referencial"; no otorgan licencia de reutilización | - | [Visor Economía Circular](https://ide.mma.gob.cl/sinia/map/9): no identifiqué capas de puntos (cargan dinámicamente) | Sin verificar |

IRAR 2024 por material (establecimientos jurídicos): envases (LER 15 01) 96, aparatos eléctricos (16 02, 20 01 35/36)
24, neumáticos (16 01 03) 11, pilas/baterías (16 06, 20 01 33/34) 2. Destinatarios: 138, 32, 32 y 5. Declarar un
residuo no implica pertenecer a un sistema de gestión REP.

Antes de importar RETC: filtrar personas naturales (usé RUT < 50.000.000; una E.I.R.L. puede llevar nombre de persona),
decidir qué rubros mostrar, comprobar coordenadas y etiquetar como "industria/acopio, consultar antes de ir".

## No accesible o no verificado
- **datos.gob.cl:** responde con un desafío anti-bots (AWS WAF, HTTP 202) y no se intentó eludirlo; además su
  `robots.txt` excluye `/api/`. La Reina (CC BY, 2017) y otros datasets quedan sin verificar; bajarlos a mano desde un navegador.
- **arcgis.mma.gob.cl:** HTTP 403. No verificado.
- Sin abrir (hosts no habilitados o fuera de esta ronda): [OpenStreetMap](https://www.openstreetmap.org) (ODbL, ya en
  producción), [capa ArcGIS Valparaíso](https://hub.arcgis.com/maps/56255c5638714b7faacd4da0e23a71f2_0/about) (2020),
  [SEREMI de Salud RM](https://seremi13.redsalud.gob.cl/preguntas-frecuentes/listados/),
  [Las Condes](https://www.lascondes.cl/georeferencia/puntos-limpios), [DondeReciclo](https://dondereciclo.cl/app/residuos/)
  (privado), [ANIR](https://anir.cl), [Valora+](https://valoramas.cl), [SIGA](https://siga-chile.cl/).
- No hallé una capa nacional descargable de puntos limpios, ni redes de aceites lubricantes o baterías.

`datosretc.mma.gob.cl` pide `Crawl-Delay: 10` y excluye `/api/`: usar los enlaces de descarga de cada ficha.

## Orden de importación recomendado
1. Pedir al MMA la base de puntos limpios y permiso de reutilización (correo o Ley de Transparencia). Es la fuente con
   más valor ciudadano. Pedir lo mismo a ReSimple, GIRO y los sistemas de neumáticos.
2. RETC IRAR y destinatarios (CC BY), como capa aparte "industria/acopio", tras los filtros de arriba.
3. Sistemas de gestión aprobados, como directorio.
4. Datasets municipales de datos.gob.cl, bajados a mano y con licencia confirmada.
5. Base MMA y redes REP, cuando haya permiso. Carga manual desde SEREMI y catálogos, verificando punto por punto.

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

## Hosts
Habilitados y usados: `datosretc.mma.gob.cl`, `retc.mma.gob.cl`, `puntoslimpios.mma.gob.cl`, `ide.mma.gob.cl`,
`santiagorecicla.mma.gob.cl`, `resimple.cl`. Habilitados pero bloqueados por el propio sitio: `datos.gob.cl`,
`arcgis.mma.gob.cl`. Pendientes si se quiere verificar lo demás: `hub.arcgis.com`, `seremi13.redsalud.gob.cl`,
`www.lascondes.cl`, `anir.cl`, `valoramas.cl`, `siga-chile.cl`.
