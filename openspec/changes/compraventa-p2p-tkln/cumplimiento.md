# Revisión de cumplimiento: compraventa y P2P en TKLN

**No es asesoría legal.** Revisión del 2027-01-01 (tarea 0.2 y `integridad-evidencias-gobernanza` 5.1).

## Resultado

- **No hay bloqueo para desarrollar** las fases 1 y 2 en la rama, sin desplegar.
- **Antes de publicar la fase 1 en toklean.cl:** resolver B1 a B3.
- **Fase 3 (dinero real):** sigue bloqueada (`design.md`).
- **La tarea 0.2 queda parcial:** no se pudo abrir ninguna página oficial. Todo lo de fuentes externas viene de extractos de un buscador. Nadie ha leído el texto vigente completo.

| # | Asunto | Requisito | Quién |
|---|---|---|---|
| B1 | La dirección de entrega del canal privado es un dato personal **real**, aunque los pesos sean simulados. No se encontraron páginas de privacidad ni de términos en la web | El usuario elige: (a) en el prototipo solo datos de entrega ficticios, con rótulo (recomendado, coherente con el banco simulado); o (b) datos reales con política de privacidad, responsable identificado, canal para pedir acceso y borrado, y términos, revisados por abogado | usuario, `frontend`, `backend` |
| B2 | Las fotos de publicaciones van a IPFS, públicas y permanentes. No se encontró código que quite EXIF (ubicación, equipo); la especificación solo lo exige para las pruebas de disputa | Quitar EXIF en la web y rechazarlo en `/v1/media` para toda imagen, también la de árboles y perfiles. Avisar que la foto será pública y permanente, y que no muestre rostros, documentos ni direcciones | `experto-circular` (delta de especificación), `backend`, `frontend`, `ciberseguridad` |
| B3 | La ficha muestra como "Sostenibilidad" el porcentaje reciclado, el CO2e y las "certificaciones" que escribe el vendedor, sin decir que son declarados (`MarketplaceListing.tsx`, bloque `sus`) | Rotular "Declarado por el vendedor, no verificado". No mostrar certificaciones de texto libre como insignias. En `listing/2`, quitar esos campos o aplicar la misma regla | `frontend`, `backend` |

## 1. Fuentes de `design.md`

"Coincide" significa que un extracto del buscador apoya la afirmación, no que se haya leído la norma.

| Tema | Estado | Observación |
|---|---|---|
| IVA y habitualidad [1][2] | Coincide | El SII califica la habitualidad; mira naturaleza, cantidad y frecuencia; prueba a cargo del contribuyente |
| Art. 17 N° 12 LIR [3] | Coincide | Mayor valor en venta **ocasional** de bienes muebles de uso personal o mobiliario de la casa |
| Ley 21.713 y plataformas [7][8][9] | Coincide, y resuelve una duda | La excepción para ventas esporádicas de usados aparece en la página de ejemplos del SII. La exigencia rige desde el **2026-01-02** (plazo extendido). La plataforma verifica al inicio y cada semestre, e informa en la DJ 1966 |
| Ley 21.521 [13] | Parcial | Aparecen los servicios del art. 2 y la definición de criptoactivo (art. 3 N° 3). **No** la redacción literal de "sistema alternativo de transacción" |
| NCG 502 [14] | Coincide | El mero canal de comunicación se excluye, salvo que tenga mecanismos para cerrar ofertas. Confirmar el texto consolidado |
| Ley 20.009 [18] | Coincide | La reforma de la Ley 21.673 fija 60 días hacia atrás y exige denuncia |
| Permutas, criptoactivos [4][5][6], abonos [10], DJ 1963/1964 [11][12], custodia [15], UAF [16], consumidor [17] | **No recontrastado** | Vale lo dicho en `design.md`: extractos |
| Datos personales | **Nuevo** | La Ley 21.719 ya **no** rige desde 2026-12-01: la Ley 21.855 (publicada 2026-11-23) la pasó al **2027-10-15** |

Fuentes añadidas (extractos, 2027-01-01):
- Ley 21.855: https://www.bcn.cl/leychile/navegar?idNorma=1230520 y https://www.diariooficial.interior.gob.cl/publicaciones/2026/11/23/44606/01/2907953.pdf
- Ley 21.719: https://www.bcn.cl/leychile/navegar?idNorma=1209272
- SII, ejemplos de inicio de actividades: https://www.sii.cl/destacados/ley_cumplimiento_obligaciones_tributarias/ejemplos_inicio_actividades.html
- SII, plazo de implementación: https://www.sii.cl/noticias/2025/290925noti03pcr.htm
- SERNAC, Ley 19.496 arts. 24 y 28: https://www.sernac.cl/portal/609/w3-propertyvalue-58748.html y https://www.sernac.cl/portal/609/w3-propertyvalue-58760.html
- SERNAC, circular sobre consumo sostenible y greenwashing: https://www.sernac.cl/604/w3-article-83768.html

## 2. Artículos prohibidos

La versión 1 es una base razonable. No está verificado que sea completa ni se revisó la norma de cada categoría. Cambios propuestos para `design.md`:

**Agregar**
- Explosivos y fuegos artificiales; armas blancas, de aire, réplicas y elementos de defensa.
- Bienes arqueológicos, paleontológicos o patrimoniales.
- Plantas, semillas y partes de animales (junto a "animales").
- Cosméticos abiertos, ropa interior y artículos de higiene usados.
- Inhibidores de señal, decodificadores, herramientas de intrusión o de vigilancia oculta.
- Uniformes, insignias y credenciales de policías, fuerzas armadas o servicios públicos.
- Copias de software, licencias, entradas, cupones y saldos.
- Equipos con cuenta activa, IMEI bloqueado o datos sin borrar.
- Artículos de seguridad cuyo daño no se ve (sillas de niño para auto, cascos).

**Corregir**
- **`for_parts` en aparatos eléctricos o con batería:** puede ser la venta de un residuo (RAEE), que la propuesta excluye. Recomendado: no admitir `for_parts` en electrónica hasta que un abogado lo aclare.
- "Dispositivos médicos" y "productos peligrosos": dar ejemplos en la web, para que el vendedor pueda aplicar la regla.
- "Vehículos que requieren inscripción": decidir qué pasa con sus repuestos.

La lista necesita un canal para que autoridades o titulares de marcas pidan retirar una publicación.

## 3. Avisos

El principio está bien: no prometer exención ni autorización. Textos sugeridos (la versión en inglés con el mismo alcance):

- **Tributario (formulario de venta, con enlace al SII):** "Información referida a Chile. Vender de vez en cuando algo que usaste puede tener un trato tributario distinto de vender de forma habitual. Lo determina el SII según tu caso. Cobrar o pagar con criptoactivos también puede tener efectos tributarios. ToKlean no calcula impuestos ni da asesoría."
- **Prototipo:** "Prototipo en Sepolia. Los TKLN no tienen valor y no se canjearán ni migrarán a una red con valor." En el intercambio, además: "Pesos simulados: no transfieras dinero real." El faucet actual dice que no tienen valor, pero no que nunca se canjearán.
- **Canal privado (antes de firmar):** "Lo verá la otra parte del pedido y, si hay disputa, el árbitro. El operador de ToKlean tiene la capacidad técnica de descifrarlo. Se borra 30 días después de terminar el pedido, o 180 si hubo disputa."
- **Reversa:** decir que liberar TKLN es irreversible, aunque la transferencia bancaria se pueda desconocer.
- **Ley REP:** "Vender algo usado no acredita reciclaje ni cumple obligaciones de la Ley REP."
- **Declaración `occasional` o `business`:** no usar "exento", "particular sin impuestos" ni similares.

## 4. Retención y datos personales

**Marco:** hoy rige la Ley 19.628 en su texto anterior (no recontrastado). La Ley 21.719 rige desde el 2027-10-15: conviene diseñar ya para ella. En los extractos aparecen consentimiento libre, informado y revocable (art. 12), seguridad (art. 14 quinquies), aviso de vulneraciones, información del plazo de conservación, supresión y requisitos de transferencia internacional. Cloudflare y Pinata pueden implicar tratamiento fuera de Chile.

**30 y 180 días:** no se encontró un plazo legal que los fije o los prohíba. Son una decisión de diseño que hay que justificar por finalidad. Faltan:

1. Operaciones y pedidos que nunca terminan: definir un plazo máximo.
2. Datos de cobro de una **oferta** (no de una operación): la especificación no dice cuándo se borran.
3. Registro de accesos del árbitro, texto e identidad de denunciantes, apelaciones y números de operación usados: sin plazo.
4. Copias de seguridad: el borrado en D1 puede no ser efectivo mientras dure la recuperación a un punto anterior (Time Travel). `backend` debe confirmar la ventana e incluirla en el aviso.
5. Borrado a pedido del titular antes del plazo, y sus límites si hay disputa.
6. El registro público de moderación no debe llevar datos personales en el motivo.
7. Si el usuario elige datos reales (B1): consentimiento o base de licitud registrada y procedimiento ante una filtración.

## 5. Textos ya publicados de reciclaje y CO2e (`toklean-front`, 5.1)

Revisados los locales en español y, por búsqueda de términos, en inglés. Bien resueltos: `sharesNote`, los límites del whitepaper, `trade.production.disclaimer`, `trade.review.reviewedNote`, `nftProduct.estimateNotice`, `community.estimateNote` y `recycledHint`.

**Norma:** la Ley 19.496 sanciona la publicidad engañosa, también la ambiental (arts. 24 y 28, extractos). Si alcanza a una red de pruebas sin valor es pregunta para el abogado.

| Prioridad | Texto o pantalla | Problema | Cambio |
|---|---|---|---|
| Alta | Bloque `sus` de la ficha | Declaración del vendedor sin rótulo | B3 |
| Alta | `impactLive.co2Hint`: árboles "cálculo del contrato" | El contrato solo multiplica por el tiempo los kg al año que **ingresa el auditor** (`VerifierPanel` propone 20 sin método) | "Estimación anual ingresada por el auditor". Quitar el 20 por defecto o publicar su método |
| Alta | `impactLive.co2Title` y `co2Hint` | Cifra destacada que suma factores sin fuente (`DOCUMENTO-TECNICO.md`) | Añadir "factores no verificados"; publicar método y fuente, o no destacar el total |
| Media | `TreesTab.tsx` ("kg CO₂") y `TraceTab.tsx` ("CO₂e ... kg") | Sin "estimado" | Añadirlo |
| Media | `trade.production.estimateNote`, `nftProduct.estimateNotice` | No dicen que los factores no están verificados | Añadirlo |
| Media | `verify.verdictHelp.certified`, `product.intro`, `verify.tree.awaiting` (es y en): "auditor independiente" | El contrato garantiza una cuenta distinta con rol, no independencia real ni inspección | "Una cuenta auditora distinta del fabricante revisó las evidencias declaradas" |
| Media | Token POR, "Prueba de Reciclaje" | Se emite por **comprar** un producto certificado; puede leerse como que el comprador recicló o cumplió algo | Explicar junto al nombre: "recompensa por comprar un producto certificado; no acredita reciclaje propio" |
| Baja | `verify.title` "Verifica un NFT limpio" (incluye árboles); "Insignia de limpieza" | "Limpio" sin criterio | "Verifica un producto o un árbol"; enlazar los criterios |
| Fase 1 | `marketplace.*`, `market.sell.*`, whitepaper (REC, servicios, comercios aprobados) | Quedarán falsos al desplegar | Actualizar en 3.1 y 3.2 |

"Producto limpio certificado" debe significar solo: criterios del contrato (que el administrador puede cambiar) sobre datos declarados, más la firma de una cuenta auditora.

## 6. Preguntas para el abogado

Antes de abrir el prototipo:
1. Con TKLN sin valor y pesos simulados, ¿hay hecho tributario, servicio regulado por la Ley 21.521 o relación de consumo? ¿Cambia si se intercambian objetos reales?
2. ¿Quién es el responsable de los datos y qué exige hoy la Ley 19.628 para guardar direcciones de entrega? ¿Qué falta para el 2027-10-15?
3. ¿Qué responsabilidad asume ToKlean por artículos prohibidos, robados o falsificados, y por su moderación? ¿Basta la lista?
4. ¿La venta de aparatos "para repuestos" es gestión de residuos?
5. ¿Es suficiente la redacción de los avisos y de las cifras ambientales declaradas?
6. Edad mínima y términos de uso.

Antes de cualquier dinero real:

7. ¿TKLN es instrumento financiero y `P2PEscrow` un sistema alternativo de transacción? ¿El árbitro implica custodia?
8. ¿ToKlean queda obligada ante la UAF, ante el SII (inicio de actividades, DJ 1966, informes de criptoactivos) y ante SERNAC como plataforma?
9. ¿Cómo se valora la permuta de bien por TKLN y qué ocurre con el vendedor habitual?
10. Reversas por la Ley 20.009: ¿quién asume la pérdida?
11. ¿Qué plazos mínimos de conservación de registros chocan con los 30 y 180 días?

## Supuestos y no verificado

- No se revisaron la Ley 20.920 ni el D.S. 148/2003: esta revisión no los cita como verificados.
- No se revisó la normativa de otros países. La versión en inglés no debe extender las reglas de Chile.
- Los hallazgos de código son de lectura y búsqueda, sin ejecutar nada.
