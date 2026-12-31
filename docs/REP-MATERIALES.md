# Materiales del mapa de reciclaje y Ley REP (Ley 20.920)

**Fecha de consulta: 2026-12-31. No es asesoría legal.** Lo marcado "validar con abogado" requiere criterio jurídico.

**Límite de la verificación.** Todo se obtuvo con búsqueda web, que entrega extractos y resúmenes: **no se leyó ningún texto normativo completo**.
Niveles usados:
- **[O]** fuente oficial (BCN, MMA, Diario Oficial, Tribunal Ambiental), vista solo en extracto.
- **[S]** fuente secundaria (prensa, consultora, gremio). Sin confirmar en fuente primaria.
- **[SC]** sin confirmar: inferencia o dato no encontrado. No mostrarlo como hecho.

## 1. Tres ideas que la app no debe mezclar

1. **Producto prioritario** (sujeto a la REP) no significa que tenga **metas vigentes**.
2. La categoría REP es del **material**, no del **punto**. Que un punto reciba vidrio no prueba que pertenezca a un sistema de gestión, que esté autorizado ni que cumpla la ley.
3. Lo que un punto recibe lo dice el **operador o el dato de OSM**, no la ley. Sin dato no significa "no recibe".

## 2. Estado por producto prioritario

| Producto | Norma | Estado al 2026-12-31 | Subcategorías | Nivel |
|---|---|---|---|---|
| Envases y embalajes | DS 12/2020 MMA (publicado 16-03-2021) | Metas vigentes (desde el 16-10-2023) | Domiciliarios: cartón para líquidos, metal, papel y cartón, plástico, vidrio (residual "otros" en la propuesta de 2020). No domiciliarios: metal, papel y cartón, plástico | [O] decreto; fecha de inicio de metas y residual [SC] |
| Neumáticos | DS 8/2019 MMA (publicado 20-01-2021) | Metas vigentes (desde el 20-01-2023) | A: aro menor de 57" salvo 45, 49 y 51"; B: 45, 49, 51" y 57" o más. Excluidos bicicleta, silla de ruedas y similares | [O]; la exclusión se vio en versiones previas al texto final [SC] |
| Aparatos eléctricos y electrónicos (AEE) | DS 22/2025 MMA (publicado 07-05-2026) | Decreto publicado; metas todavía no exigibles (comenzarían 24 meses después de publicado) | Intercambio de temperatura; paneles fotovoltaicos; otros AEE | [O]; plazo de 24 meses [S] |
| Pilas | DS 22/2025 MMA | Igual que AEE | Categoría única "pilas": menos de 5 kg, según el decreto | [O] |
| Baterías | Anteproyecto, Res. Ex. 821/2026 | **En trámite.** Consulta pública cerrada el 30-04-2026; no se encontró decreto posterior | Anteproyecto: plomo-ácido e ion litio (con metas), otras (sin metas) | [O]; estado posterior [SC] |
| Aceites lubricantes | DS 47/2023 MMA | **Anulado** por el 2.º Tribunal Ambiental (06-08-2026). Sigue siendo prioritario, **sin metas vigentes** | No mostrar | [O] boletín del tribunal y [S]; no se verificó si la sentencia está firme o fue recurrida [SC] |
| Textiles | Res. Ex. 3.914/2025 (declaración); Res. Ex. 1.064/2026 (inicia decreto) | Prioritario, **decreto de metas en elaboración** | Preliminares: prendas de vestir, textiles del hogar, entre otras | [O]; alcance de calzado [SC] |
| Diarios, periódicos y revistas | Mencionados en el requerimiento de información Res. Ex. 6.792/2026 | Prioritarios **sin metas ni obligaciones asociadas** | No aplica | [S]; norma que los declara [SC] |

La Res. Ex. 6.792/2026 pide a productores declarar lo introducido al mercado en 2025, con plazo 31-12-2026 ([S]). No afecta al mapa.

## 3. Taxonomía para la app

`rep_status`: `meta_vigente` · `decreto_sin_meta_exigible` · `prioritario_sin_meta` · `no_prioritario` · `no_determinado`.

| id | Categoría REP / subcategoría | `rep_status` | Ejemplos cotidianos | No asumir que se acepta |
|---|---|---|---|---|
| `env_vidrio` | Envases / vidrio | `meta_vigente` | Botellas y frascos | Espejos, ventanas, loza, cerámica, ampolletas, vasos |
| `env_plastico` | Envases / plástico | `meta_vigente` | Botellas PET, envases de detergente, potes, film de empaque | Juguetes, mangueras, cubiertos; no todos los puntos reciben todos los plásticos (incluido el plumavit) |
| `env_papel_carton` | Envases / papel y cartón | `meta_vigente` | Cajas de cartón, envoltorios de papel | Papel higiénico, servilletas sucias, papel con grasa o comida |
| `env_carton_liquidos` | Envases / cartón para líquidos | `meta_vigente` | Caja de leche o jugo | Vasos de papel plastificado [SC] |
| `env_metal` | Envases / metal | `meta_vigente` | Latas de bebida y conservas | Aerosoles con contenido, tarros con pintura o químicos, chatarra |
| `papel_prensa` | Diarios, periódicos y revistas | `prioritario_sin_meta` | Diarios, revistas | Libros y cuadernos (no son prensa) |
| `neumaticos` | Neumáticos | `meta_vigente` | Neumáticos de auto, moto [SC], camión | Neumáticos de bicicleta y silla de ruedas (excluidos), cámaras [SC] |
| `aee` | AEE (tres subcategorías) | `decreto_sin_meta_exigible` | Celular, computador, microondas, refrigerador, panel solar | Aparatos desarmados o sin componentes; lámparas y tubos sin confirmación del operador |
| `pilas` | Pilas | `decreto_sin_meta_exigible` | AA, AAA, botón | Baterías de auto o de gran formato |
| `baterias` | Baterías (anteproyecto) | `prioritario_sin_meta` | Batería de auto, de bicicleta eléctrica | No mezclar con pilas. Manipulación peligrosa: preguntar al operador |
| `aceite_lubricante` | Aceites lubricantes | `prioritario_sin_meta` | Aceite de motor usado | **Aceite de cocina**. No va en contenedores domiciliarios |
| `textiles` | Textiles | `prioritario_sin_meta` | Ropa, sábanas, toallas | Calzado, textiles húmedos o contaminados |

Notas:
- Los envases de aceite lubricante se tratan como envases de sustancias peligrosas en el DS 12 ([O]); no van con el plástico domiciliario.
- Un envase con restos de químicos puede ser residuo peligroso según el DS 148/2003 de Salud; los de plaguicidas lo son salvo triple lavado ([O]).
- El DS 12 remite a un catálogo oficial de qué es envase y qué no (Res. Ex. 1.026/2021 [O]). Ante la duda sobre un objeto, manda el catálogo; verificar su versión vigente.
- La columna "No asumir" son **recomendaciones de prudencia**, no exclusiones legales, salvo donde se indica.

## 4. Lo que NO es producto prioritario REP

No aparecen en la lista de productos prioritarios que publica el MMA (`no_prioritario`). Pueden reciclarse igual y tener otras normas:

| Material | Comentario |
|---|---|
| Orgánicos, restos de jardín | Los aborda la Estrategia Nacional de Residuos Orgánicos, aparte de la REP ([O]). Hubo un proyecto de ley ingresado en 2023; estado [SC] |
| Aceite de cocina usado | No confundir con aceite lubricante |
| Escombros, madera, muebles | Otras normas [SC]. Los envases y pallets de madera no tienen subcategoría con meta [SC] |
| Medicamentos | Régimen sanitario, no REP [SC]. No sugerir dejarlos en puntos de reciclaje |
| Residuos peligrosos en general | DS 148/2003 MINSAL ([O]) |
| Chatarra que no es envase ni AEE | Metal reciclable fuera de la categoría envases |
| Libros, cuadernos | No son envases ni prensa |

**Textiles sí son prioritarios** (desde 2025), pero sin metas. No presentarlos como "no REP".

## 5. Mapeo desde OSM (`recycling:*`)

El backend entrega las claves con valor `yes`, sin prefijo. El wiki de OSM es documentación comunitaria ([S]) y no refleja la ley chilena.

| Clave OSM | id | Confianza y nota |
|---|---|---|
| `glass_bottles` | `env_vidrio` | Directa |
| `glass` | `env_vidrio` | Puede incluir vidrio que no es envase |
| `plastic_bottles`, `pet`, `plastic_packaging` | `env_plastico` | Directa; no generalizar a "todo plástico" |
| `plastic`, `polystyrene` | `env_plastico` | Solo es REP la parte que es envase |
| `paper`, `cardboard` | `env_papel_carton` | Solo es REP la parte que es envase (`paper` incluye papel de oficina) |
| `newspaper`, `magazines` | `papel_prensa` | Directa |
| `beverage_cartons` | `env_carton_liquidos` | Directa |
| `cartons` | `env_carton_liquidos` | Ambigua: los mapeadores mezclan cartón y multicapa |
| `cans` | `env_metal` | Directa |
| `metal`, `aluminium` | `env_metal` | Puede incluir metal que no es envase |
| `scrap_metal` | ninguno (`no_determinado`) | Chatarra |
| `tyres` | `neumaticos` | Verificar que no sea solo bicicleta |
| `batteries` | `pilas` | **Ambigua**: rotular "Pilas (confirmar si recibe baterías)" |
| `car_batteries` | `baterias` | Directa |
| `electrical_items`, `electrical_appliances`, `small_appliances`, `small_electrical_appliances`, `white_goods`, `mobile_phones`, `computers` | `aee` | Conservar la etiqueta específica: recibir celulares no implica línea blanca |
| `printer_cartridges`, `light_bulbs`, `low_energy_bulbs`, `fluorescent_tubes` | `no_determinado` | Pertenencia a AEE sin confirmar en el DS 22 |
| `engine_oil` | `aceite_lubricante` | Directa |
| `oil` | `no_determinado` | **Ambigua**: cocina o motor |
| `cooking_oil` | no REP | |
| `clothes`, `textiles` | `textiles` | |
| `shoes` | `no_determinado` | Alcance en textiles sin confirmar |
| `organic`, `green_waste`, `garden_waste`, `wood`, `furniture`, `rubble`, `medicines`, `hazardous_waste` | no REP | |
| `books` | no REP | |
| `waste` | ninguno | Basura: no es reciclaje; no contarlo como material aceptado |
| cualquier otra | `no_determinado` | Mostrar sin rótulo REP |

`src/locales/map/es.json` (frontend) no tiene rótulo para `oil`, `cartons` ni `low_energy_bulbs`.

## 6. Mapeo desde nombres comunes (búsqueda en la app)

| El usuario escribe | id |
|---|---|
| botella de vidrio, frasco | `env_vidrio` |
| botella plástica, PET, envase de yogur, bolsa de empaque | `env_plastico` |
| plumavit, aislapol | `env_plastico` (aceptación poco común: confirmar) |
| caja de cartón | `env_papel_carton` |
| tetrapak, caja de leche | `env_carton_liquidos` |
| lata, tarro de conserva | `env_metal` |
| diario, revista | `papel_prensa` |
| neumático, rueda | `neumaticos` |
| celular, notebook, tele, refri, lavadora, cargador, cable | `aee` |
| pila, pila botón | `pilas` |
| batería de auto | `baterias` |
| batería de celular o notebook | preguntar al operador (clasificación [SC]) |
| aceite de motor | `aceite_lubricante` |
| aceite de cocina, fritura | no REP |
| ropa, sábanas | `textiles` |
| zapatillas, ampolleta, cartucho | `no_determinado` |
| cáscaras, pasto, ramas | no REP (orgánicos) |
| remedios, escombros, mueble | no REP |

## 7. Obligaciones relevantes para informar al público

| Hecho | Norma y fuente | Nivel |
|---|---|---|
| El consumidor debe entregar el residuo de un producto prioritario al sistema de gestión, según las condiciones que este informe. Los consumidores industriales pueden valorizar por sí mismos o con gestores registrados e informar | Ley 20.920, art. 34 | [O] |
| Los decretos pueden exigir a los sistemas de gestión informar a comercializadores, gestores y consumidores, incluida la tarifa de gestión | Ley 20.920 (artículo exacto [SC]) | [O] |
| Ciertos comercializadores (según superficie) deben acordar con un sistema de gestión la recepción sin costo, no condicionada a una compra | Ley 20.920 y decretos (artículo, superficie y aplicación por producto [SC]) | [O] extracto |

No usar el art. 34 para decir al usuario que está incumpliendo: su aplicación depende de que exista sistema de gestión y condiciones informadas (validar con abogado).

## 8. Sistemas de gestión

**No se encontró una lista oficial vigente a 2026.** No mostrarla en la app ni marcar puntos como "autorizados" o "REP".

| Sistema | Ámbito | Lo encontrado |
|---|---|---|
| ReSimple | Envases domiciliarios | Aprobado según informes del MMA 2023 [O] |
| GIRO | Envases domiciliarios | Aprobado según informes del MMA 2023 [O] |
| ProREP | Envases no domiciliarios | Luz verde del TDLC [S]; aprobación MMA [SC] |
| Neuvol, Valora Más | Neumáticos | Planes aprobados según informe del MMA 2023 [O] |
| Campo Limpio | Envases agroindustriales [SC] | Solo en un blog [S] |
| TRAEE | AEE y pilas | En formación, operación prevista 2028 [S] |

Antes de publicar cualquier nombre: confirmar la resolución vigente en economiacircular.mma.gob.cl.

## 9. Textos para el usuario

| Clave | es | en |
|---|---|---|
| `accepted` | Aceptado según el operador o los datos del mapa. Confirma antes de ir. | Accepted according to the operator or map data. Check before you go. |
| `noData` | Sin información de materiales. No significa que no reciba. | No material information. It does not mean nothing is accepted. |
| `repNote` | La categoría describe el material según la Ley REP (20.920). No acredita que este punto esté autorizado ni que alguien cumpla la ley. | The category describes the material under Chile's EPR law (20.920). It does not certify that this site is authorised or that anyone complies with the law. |
| `meta_vigente` | Producto prioritario REP con metas vigentes | EPR priority product with targets in force |
| `decreto_sin_meta_exigible` | Producto prioritario REP; decreto publicado, metas aún no exigibles | EPR priority product; decree published, targets not yet enforceable |
| `prioritario_sin_meta` | Producto prioritario REP, sin metas vigentes | EPR priority product, no targets in force |
| `no_prioritario` | No es producto prioritario REP. Puede reciclarse según el punto. | Not an EPR priority product. It may still be recycled, depending on the site. |
| `no_determinado` | Categoría REP no determinada | EPR category not determined |
| `hazard` | Puede ser peligroso: pregunta al operador cómo entregarlo. | May be hazardous: ask the operator how to hand it in. |
| `ambiguousBatteries` | Pilas. Confirma si reciben baterías. | Household batteries. Check whether larger batteries are accepted. |
| `disclaimer` | Información orientativa al {{date}}. No es asesoría legal. | Guidance as of {{date}}. Not legal advice. |

Evitar: "punto certificado", "punto REP", "cumple la ley", "tu reciclaje queda acreditado", cifras de impacto sin método.

## 10. Requisitos de producto

| Requisito | Quién |
|---|---|
| Tabla única material -> id -> `rep_status`, con fecha de revisión visible (`{{date}}`) | `frontend` (o `backend` si se sirve por API) |
| Clave desconocida o ambigua -> `no_determinado`; nunca inferir materiales por categoría del punto ni por nombre del local | `frontend`, `backend` |
| Puntos sin materiales: mostrar `noData` | `frontend` |
| Puntos agregados desde investigación propia: guardar fuente, URL y fecha por punto y por material; respetar la licencia de la fuente (ODbL en OSM) | `backend` |
| No cargar datos personales (recicladores de base, teléfonos particulares) sin consentimiento y base legal | `backend`; validar con abogado |
| No declarar un punto apto para residuos peligrosos sin autorización verificada | `backend`, `frontend` |
| Pruebas: paridad es/en y casos `batteries`, `oil`, `waste`, clave desconocida | `qa` |
| Revisar la tabla de la sección 2 antes de publicar y luego cada 3 meses | `cumplimiento` |

## 11. Pendiente de confirmar en fuente primaria

1. Si la sentencia que anuló el DS 47/2023 está firme y si el MMA inició un nuevo decreto.
2. Fecha exacta en que serán exigibles las metas del DS 22.
3. Estado del decreto de baterías después del 30-04-2026.
4. Norma que declara prioritarios a diarios, periódicos y revistas.
5. Texto final de exclusiones del DS 8 y catálogo de envases vigente.
6. Si lámparas, cartuchos y baterías de equipos portátiles entran en AEE, pilas o baterías; si el calzado entra en textiles.
7. Lista vigente de sistemas de gestión autorizados.

**Validar con abogado:** los textos de la sección 9; si publicar un directorio de puntos genera alguna obligación o responsabilidad para ToKlean; el uso de datos de operadores; y las frases sobre obligaciones del consumidor.

## 12. Fuentes (consultadas el 2026-12-31)

Oficiales:
- Ley 20.920: https://www.bcn.cl/leychile/navegar?idNorma=1090894
- MMA, Ley REP: https://economiacircular.mma.gob.cl/ley-rep/
- DS 12/2020: https://www.bcn.cl/leychile/navegar?idNorma=1157019
- Manual Ley REP (MMA): https://economiacircular.mma.gob.cl/wp-content/uploads/2025/07/4.-Manual-Ley-REP.pdf
- Catálogo de envases: https://economiacircular.mma.gob.cl/wp-content/uploads/2021/09/resolucion-exenta-1026-catalogo-envases.pdf
- DS 8/2019: https://www.bcn.cl/leychile/navegar?idNorma=1154847
- DS 22/2025: https://www.bcn.cl/leychile/navegar?idNorma=1223902 y https://www.diariooficial.interior.gob.cl/publicaciones/2026/05/07/44443/01/2805526.pdf
- Baterías: https://economiacircular.mma.gob.cl/wp-content/uploads/2026/02/1.-RE-821-2026-Aprueba-Anteproyecto-REP-Baterias.pdf y https://economiacircular.mma.gob.cl/wp-content/uploads/2026/04/RE-1824-2026-amplia-plazo-consulta-publica-baterias-09.04.2026.pdf
- Textiles: https://economiacircular.mma.gob.cl/wp-content/uploads/2025/07/RE-3914-2025-Declara-Textiles-1.pdf y https://economiacircular.mma.gob.cl/wp-content/uploads/2026/03/Resol.-1064_2026-Inicia-elaboracion-DS-y-convoca-a-COA-1.pdf
- 2.º Tribunal Ambiental, boletín N.º 7: https://tribunalambiental.cl/wp-content/uploads/2026/10/Boletin_2TA_N%C2%B0_7.pdf
- DS 148/2003: https://www.bcn.cl/leychile/navegar?idNorma=226458
- Estrategia de Residuos Orgánicos: https://mma.gob.cl/ministerio-del-medio-ambiente-presenta-estrategia-nacional-de-residuos-organicos-que-propone-ambiciosa-meta-de-reciclaje/

Secundarias:
- https://leyrep.cl/productos-prioritarios-ley-rep/
- https://radar-circular.cl/producto/alu
- https://www.induambiente.com/actualidad/noticias/2-tribunal-ambiental-anulo-decreto-rep-para-aceites-lubricantes-usados-por-vicios-de-ilegalidad
- https://www.paiscircular.cl/economia-circular/ministerio-del-medio-ambiente-solicita-a-productores-la-informacion-de-todos-los-productos-prioritarios-de-la-ley-rep-ingresados-al-pais-en-2025/
- https://dflive.cl/ley-rep-tribunal-de-la-libre-competencia-da-luz-verde-a-prorep-primer-sistema-de-gestion-de-envases-y-embalajes-no-domiciliario/
- https://sustentable.cl/2026/10/28/reciclaje-electronico-en-chile-22-marcas-conforman-el-primer-sistema-colectivo-bajo-la-ley-rep/
- https://wiki.openstreetmap.org/wiki/Template:Map_Features:recycling
