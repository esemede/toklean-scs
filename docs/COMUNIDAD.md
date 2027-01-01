# ToKlean comunitario: gobernanza, gamificación de impacto y plugins

> Documento de diseño (propuesta para decidir), 2026-12-05. Lo redactó el equipo de agentes a pedido del dueño del proyecto.
> **Estado al 2027-01-01:** de este diseño solo están implementados y desplegados en Sepolia `RuleBook` (reglas v1) e `ImpactLedger`, con la API, el ranking y la página `/comunidad`; la emisión de REC está apagada. Delegación, gobernanza v2, temporadas, misiones y plugins siguen siendo propuesta. Las cifras de puntaje son **ilustrativas**, no factores reales: los definirá la comunidad con fuentes.
> Las referencias legales (Ley REP, SINADER/RETC, datos personales) están **por validar** con el agente `cumplimiento` y un abogado.

## 0. Idea en una página

ToKlean pasa de "un marketplace con NFT" a **una plataforma de gestión de residuos y productos circulares que la comunidad puede cambiar**:

1. **Las reglas son datos versionados** (un *RuleBook*), no código inmutable. La comunidad vota nuevas versiones; los contratos las leen. Así se puede "refundar la base operativa" (la Ley REP es el punto de partida, no el techo) **sin redesplegar**.
2. **El impacto se mide, se atesta y se premia.** Cada producto certificado obtiene un *puntaje de impacto* calculado con una fórmula pública; ese puntaje alimenta el valor inicial de REC/NFT, el ranking de comercios y los badges.
3. **El marketplace trae herramientas** (propias y de la comunidad) para gestionar residuos, inventario, flota, maquinaria y contabilidad, mediante un **sistema de plugins** con licencias explícitas y consentimiento del usuario sobre sus datos.

Principio rector: **descentralización progresiva**. Hoy mandan el admin y un comité; cada fase entrega más poder a la comunidad cuando existen los controles para que sea seguro.

---

## 1. Qué hay hoy (punto de partida real)

| Pieza | Estado |
|---|---|
| `ToKleanGovernance` | Propuestas con TKLN en stake (poder medido 1 s antes de crear la propuesta), quórum, timelock, aprobación de un comité de compliance para propuestas de centros/fondos, guardián con pausa de emergencia acotada. Sin delegación. |
| `ToKleanStaking` | TKLN en stake → REC a APR lineal (12,5 % inicial, tope 50 %). La gobernanza puede ajustar parámetros (rol `PARAMETERS`). |
| `ToKleanToken` | TKLN (gobernanza, con tope), REC (recompensa quemable), POR (Prueba de Reciclaje, se emite al comprar un producto limpio). |
| Pasaporte v2 + `EnergyFactors` | Energía por tipo; CO2e y % renovable calculados; certificación por un auditor distinto del fabricante. |
| `LivingProduct` | Gemelo digital 90/10; cuota del productor intransferible; trazabilidad por eventos. |
| Marketplace | Escrow, comisión 2 %, disputas, tienda personalizable, métricas del vendedor. |
| Roles | Admin, comité (aprueba tiendas), árbitro, fabricante, auditor… hoy en cuentas controladas por el equipo. |

Restricción técnica que condiciona el diseño: **en Sepolia ningún contrato nuevo puede pesar más de ~10 KB** (medido: ~1.542 gas/byte, tope 16,78 M por transacción). El pasaporte v2 ya está en 9,95 KB: **no admite más código**. Por eso el puntaje, el ranking y los plugins van en **contratos nuevos y pequeños** que leen a los existentes, no dentro de ellos.

---

## 2. Gobernanza descentralizada robusta

### 2.1 Qué decide la comunidad (y qué no)

| Tipo de decisión | Ejemplos | Quórum / mayoría | Espera (timelock) | Quién puede vetar |
|---|---|---|---|---|
| **Parámetros** | comisión, ventanas de escrow, APR, factores de energía | normal | 2 días | Guardián (pausa, no reescribe) |
| **RuleBook** (reglas operativas y fórmula de puntaje) | nuevas categorías de residuos, metas, pesos de impacto | alto | 7 días | Guardián + revisión de `cumplimiento` |
| **Plugins** | aprobar/retirar un plugin del catálogo | normal | 3 días | Consejo de seguridad (solo por vulnerabilidad probada) |
| **Tesorería / grants** | financiar desarrolladores y bounties | alto + comité | 7 días | — |
| **Roles críticos** (admin, árbitros, comité) | cambiar quién aprueba tiendas | supermayoría | 14 días | — |
| **"Constitución"** (los principios de este documento) | cambiar qué es "producto limpio", reparto 90/10 | supermayoría + doble votación | 30 días | — |

Lo que **ninguna votación puede hacer**: sacar fondos que están en escrow de pedidos abiertos, editar el historial de eventos, ni cambiar contratos ya desplegados (se migra, no se edita).

### 2.2 Mejoras sobre `ToKleanGovernance`
1. **Delegación de voto** (con revocación inmediata) para que participen quienes no siguen cada propuesta.
2. **Categorías de propuesta** con umbrales, quórum y espera distintos (tabla anterior).
3. **Peso de voto híbrido** (decisión abierta, §10): TKLN en stake **+ bono acotado por puntos de impacto verificados** (no transferibles). Evita que gane siempre quien más capital tiene y premia a quienes realmente reciclan. Tope del bono (p. ej. +50 %) para que no sea una puerta trasera.
4. **Propuestas con ejecución verificable**: la propuesta lista las llamadas exactas; el timelock las ejecuta; nadie ejecuta algo distinto de lo votado.
5. **Consejo de seguridad** (multisig pequeño y público) con poder solo de **pausar** y de **vetar por vulnerabilidad demostrada**, con rendición de cuentas posterior.
6. **Votación off-chain opcional** para sondeos baratos (sin gas), y on-chain para lo vinculante.
7. **Transparencia**: página de gobernanza con propuestas, votos, delegados y ejecución, alimentada por el índice del Worker.

### 2.3 RuleBook: cómo se "refunda la base operativa"
Un contrato mínimo `RuleBook` guarda **versiones numeradas** de las reglas: un hash del documento (en IPFS) más los parámetros numéricos que otros contratos necesitan (pesos de impacto, metas, ventanas). La gobernanza publica la versión `n+1`; los contratos consultan `activeVersion()`. Cada puntaje y cada certificación registra **con qué versión** se calculó, así el pasado no se reescribe.

- **Versión 1** = base **Ley REP** (productos prioritarios, categorías de residuo, metas de recolección y valorización) traducida a parámetros.
- **Versiones siguientes** las propone la comunidad: nuevas corrientes de residuo, otras jurisdicciones, otros indicadores (agua, biodiversidad…).
- Las reglas **no obligan legalmente a nadie**: son las reglas *del protocolo*. El cumplimiento de la ley sigue siendo del productor/gestor (ver §9).

### 2.4 Fases (descentralización progresiva)
| Fase | Quién manda | Qué se entrega |
|---|---|---|
| **0 — hoy (testnet)** | Admin + comité + árbitro (cuentas del equipo) | Parámetros por admin |
| **1** | **Safe multisig + Timelock** | Admin deja de ser una EOA |
| **2** | Gobernanza on-chain con delegación y categorías | Parámetros, RuleBook y plugins por votación |
| **3** | Comunidad + consejo de seguridad | Tesorería y roles críticos por votación; el equipo fundador pierde privilegios |

---

## 3. Impacto, puntos y valor (gamificación)

### 3.1 Dos monedas distintas (clave para que no se pueda "comprar" reputación)
| | **Puntos de impacto** | **REC / TKLN** |
|---|---|---|
| Transferible | **No** (soulbound) | Sí |
| Se obtiene por | Impacto verificado (fórmula pública) | REC: emisión ligada a los puntos; TKLN: mercado |
| Sirve para | Ranking, badges, niveles, bono de voto, acceso a funciones | Pagar, hacer stake, votar |

### 3.2 La fórmula (versión inicial; los pesos viven en el RuleBook)
```
puntos(producto) = Σ_i  masa_i · peso_material_i · (1 + bono_reuso_i)        ← material recuperado o reutilizado
                   × multiplicador_energía                                    ← 1 + a·%renovable − b·(CO2e de energía / kg)
                   × multiplicador_circularidad                               ← reparable, desarmable, retorno al productor
                   × multiplicador_verificación                               ← nivel de evidencia y de auditoría
                   × multiplicador_confianza_del_comercio                     ← historial, bond, sin disputas perdidas
```
- Los **pesos** reflejan el **impacto evitado** respecto de producir con material virgen y de enviar a relleno. Se fijan por la comunidad con fuentes públicas (p. ej. metodologías de ciclo de vida como las que cubren OpenLCA/Brightway y bases como EPA WARM o ecoinvent): **este documento no inventa esos números**.
- **No hay puntos sin atestación**: el producto debe estar **certificado por un auditor** y el comercio **validado por el comité**, con descripción completa (lo que pediste).

### 3.3 Ejemplo: **EcoMaceta** (valores ilustrativos, no reales)
Una maceta de **1,0 kg**: 0,60 kg de PET reciclado (lote recolectado y procesado, verificado), 0,40 kg de residuo de madera reutilizado; fabricada con 1 kWh (100 % solar); se vende con QR (producto vivo).

| Factor | Valor de ejemplo | Por qué |
|---|---|---|
| peso PET reciclado | 1,0 pt/kg | referencia |
| peso madera residual | 0,6 pt/kg | evita relleno, menor impacto evitado que el PET |
| bono de reuso (madera) | +20 % | reutilización directa, sin reprocesar |
| energía | ×1,10 | 100 % renovable |
| circularidad | ×1,15 | reparable + QR de recuperación por el productor |
| verificación | ×1,00 | auditor independiente con informe ACV |
| confianza del comercio | ×1,05 | sin disputas, con bond |
| **Puntos** | **≈ 1,00·0,60 + 0,6·0,40·1,2 = 0,888 → ×1,10×1,15×1,00×1,05 ≈ 1,18** | |

Una maceta equivalente con **plástico virgen y energía de red** daría ≈ 0 puntos (no hay material recuperado) y **no** sería "producto limpio". Dos EcoMacetas idénticas **no** valen igual si una tiene mejor energía, circularidad o verificación: **ese es el diferencial de valor inicial**.

### 3.4 Del puntaje al valor
1. **Valor inicial del REC (contratos `RuleBook` + `ImpactLedger`, desplegados en Sepolia, sin auditoría externa):** un auditor (≠ fabricante) **atesta** los puntos de un producto certificado; hay una **ventana de impugnación** (1–30 días); al **finalizar** se acreditan los puntos (no transferibles) al fabricante. El REC **no se acuña automáticamente**: el productor lo **reclama** (`claimRec`) y se convierte con la tasa `k` **vigente al reclamar**, dentro de un **presupuesto por ventana** anclado en el tiempo y con un **tope por productor** (25 % de la ventana en la versión 1). La emisión de REC parte **apagada** (presupuesto 0) hasta que `contador` proponga cifras y el usuario las apruebe. Más impacto → más puntos → más REC reclamable.
   *Ventana de emisión:* se abre con el primer reclamo tras cerrar la anterior (evento `WindowOpened`) y dura lo que fijaba la versión vigente al abrirla; mientras está abierta rigen el presupuesto y el tope por productor **vigentes** (si la gobernanza los cambia, aplican de inmediato, pero sin cambiar la duración). Como la ventana es fija, un productor puede cobrar su tope al final de una ventana y otra vez al comienzo de la siguiente.
   *Pendiente antes de producción o de usar los puntos para voto:* restar puntos/REC por fraude descubierto tarde, tope de puntos por productor y época, bond del comercio y gate del comité.
2. **Valor visible del NFT/producto:** el pasaporte muestra su puntaje y su versión de reglas; el marketplace permite **ordenar y filtrar por impacto** y sugiere una banda de precio (en TKLN/REC o referencia en CLP). No fija precios: informa.
3. **Producto vivo:** eventos posteriores (reparación, reventa, **recuperación por el productor**, reciclaje final) **suman** puntos al productor y al titular. Cerrar el ciclo paga más que solo vender.
4. **Gate de calidad**: sin descripción completa del comercio **y** validación del comité, el producto **no acumula puntos ni aparece como "impacto verificado"**.

### 3.5 Ranking de comercios
- **Puntaje de comercio** = puntos acumulados por temporada (con decaimiento) × confianza, por **wallet del comercio**.
- **Anti-trampa (obligatorio antes de dar valor económico a un ranking):**
  - compras donde comprador = vendedor o cuentas vinculadas **no suman**;
  - peso por **compradores distintos** y por antigüedad de las cuentas;
  - **bond** del comercio (garantía) que se reduce si pierde disputas o se prueba fraude;
  - **ventana de desafío**: cualquiera puede impugnar una atestación aportando evidencia (con premio al que acierta);
  - tope de puntos por unidad y por día.
- **Entrega:** página pública `Ranking` (global, por categoría y por temporada), calculada por el Worker **de forma reproducible desde eventos**, y anclada on-chain al cerrar cada temporada.

### 3.6 Gamificación (lo que ve el usuario)
Niveles por puntos; **badges soulbound** (primer lote, 100 kg recuperados, ciclo cerrado, auditor confiable…); **misiones** de temporada creadas por la comunidad (p. ej. "recupera 50 kg de PET en la comuna X"); rachas; tableros por comuna. Las misiones y recompensas las define la gobernanza dentro del presupuesto de la época.

---

## 4. Marketplace como sistema integral de gestión de residuos y productos

Hoy el marketplace **vende**. Se vuelve la **mesa de trabajo** del comercio y del gestor:

| Dimensión del proceso | Herramienta (propia o plugin) |
|---|---|
| **Residuos generados** (por corriente y centro de costo) | registro de residuos, balance de masas, fotos y pesajes, manifiestos |
| **Recolección y transporte** (flota) | rutas, vehículos, conductores, hojas de ruta |
| **Acopio e inventario** (materia prima, producto, residuo) | inventario por lote con QR, mermas, trazabilidad hacia los NFT de lotes |
| **Maquinaria y mantención** | mantención preventiva, horas de uso, energía por máquina (alimenta `EnergyUsed`) |
| **Producción** | ficha de producto, lotes de insumo, **declaración de energía por tipo**, informe ACV |
| **Cumplimiento (REP y otros)** | metas, certificados de valorización, reportes a la autoridad (SINADER/RETC: por validar), exportables |
| **Contabilidad y finanzas** | ingresos, comisiones, costos, conciliación on-chain (agente `contador` como referencia) |
| **Impacto** | puntaje, huella evitada, ranking, badges |
| **Venta** | marketplace actual, producto vivo y trazabilidad post-venta |

La **Ley REP** (productos prioritarios: aceites lubricantes, aparatos eléctricos y electrónicos, baterías, envases y embalajes, neumáticos y pilas — **validar**) entra como la **versión 1 del RuleBook**: define corrientes, metas e indicadores iniciales. La comunidad puede ampliarlos.

---

## 5. Sistema de plugins

### 5.1 Principios
1. **El usuario manda sobre sus datos**: nada se conecta sin su firma, y todo acceso es revocable.
2. **Licencia a la vista**: cada plugin declara su licencia (SPDX), y el usuario la acepta explícitamente al activarlo; ToKlean **no incluye** código con licencia incompatible en su propio paquete.
3. **Dos modos de uso**, a elección del usuario:
   - **Herramienta de ToKlean** (alojada o desarrollada por el proyecto, sujeta al plan que defina la gobernanza).
   - **Conector propio**: el usuario enlaza su herramienta (instalada por él) con sus datos de ToKlean mediante la API y los tokens que él emite.
4. **Mínimo privilegio**: permisos (*scopes*) por plugin, de solo lectura por defecto.
5. **Curaduría descentralizada**: el catálogo oficial lo aprueba la gobernanza; cualquiera puede publicar en el catálogo **comunitario** (con aviso de "no revisado").

### 5.2 Manifiesto (`toklean.plugin/1`, JSON validado con `zod`, como los demás metadatos)
```jsonc
{
  "schema": "toklean.plugin/1",
  "id": "inventree-connector",
  "name": "Conector InvenTree",
  "version": "1.2.0",
  "publisher": "0x…",                      // wallet que lo publica y responde por él
  "category": "inventory",                  // inventory | fleet | accounting | compliance | lca | analytics | other
  "license": { "spdx": "MIT", "copyleft": "none" },   // none | weak | network (AGPL)
  "runtime": "connector",                   // connector (API) | embed (iframe sandbox) | webhook | hosted
  "scopes": ["orders.read", "listings.read", "impact.read"],
  "pricing": { "model": "free" },           // free | plan | one-time (el cobro lo define la gobernanza)
  "sourceUrl": "https://…", "audit": { "hash": "0x…", "uri": "ipfs://…" },
  "dataPolicyUri": "ipfs://…"
}
```

### 5.3 Piezas técnicas
| Pieza | Qué hace | Dónde |
|---|---|---|
| `PluginRegistry` (contrato pequeño) | Publicar (con bond), versionar, **aprobar por gobernanza**, retirar; el usuario **activa** con su wallet (consentimiento + licencia aceptada, auditable) | `toklean-scs` |
| API de plugins en el Worker | Tokens por plugin y por usuario (emitidos por firma de wallet, con *scopes* y vencimiento, revocables); `GET /v1/export/*` (JSON/CSV); **webhooks firmados** (HMAC) | `backend/` |
| SDK + plantillas | `@toklean/plugin-sdk` (tipos, cliente, verificación de firmas), plantilla de conector, guía de licencias | repo nuevo `toklean-plugins` |
| Catálogo y "Mis herramientas" | Pantalla de descubrimiento, activación, permisos concedidos, revocación | `toklean-front` |
| Ejecución segura | Plugins **embed** en iframe con `sandbox` y CSP estricta, sin acceso a la wallet; los **conectores** corren fuera de ToKlean | `frontend` + `ciberseguridad` |

### 5.4 Qué NO se hace
Ejecutar código de terceros dentro del Worker o del frontend con acceso a claves; dar a un plugin permiso de **firmar** por el usuario; cobrar planes en dinero real sin revisión de `contador` y `cumplimiento`.

---

## 6. Aplicaciones investigadas

Datos de la API de GitHub al **2026-12-05** (estrellas y último *push*). "Licencia API" es lo que reporta GitHub; **`NOASSERTION` = GitHub no la reconoce: verificar a mano antes de cualquier uso**. Ninguna aplicación de gestión de residuos de código abierto específica tiene tracción (las mejores búsquedas devolvieron proyectos de <10 estrellas): el valor está en **integrar herramientas generales maduras** y construir sobre ellas.

| Área | Aplicación | Estrellas | Licencia (API) | Activa | Cómo integrarla en ToKlean |
|---|---|---:|---|---|---|
| ERP completo | **ERPNext** (`frappe/erpnext`) | 41.898 | GPL-3.0 | sí | Conector por API REST; instalada por el usuario (no se incluye en el paquete) |
| ERP completo | **Odoo** (`odoo/odoo`) | 56.332 | NOASSERTION (la edición *Community* es LGPL y existe *Enterprise* propietaria: verificar) | sí | Conector vía API/JSON-RPC del usuario |
| ERP ligero | **Dolibarr** | 7.930 | GPL-3.0 | sí | Conector por API |
| Inventario | **InvenTree** | 8.004 | **MIT** | sí | **Mejor candidata**: conector y posible plantilla oficial |
| Flota / GPS | **Traccar** | 8.270 | **Apache-2.0** | sí | Conector para rutas de recolección y tiempos |
| Rutas | **OSRM** | 8.268 | BSD-2-Clause | sí | Servicio auto-alojable para optimizar recorridos |
| Optimización de rutas | **VROOM** | 1.934 | BSD-2-Clause | sí | Complemento de OSRM (flotas con capacidades) |
| Optimización general | **Timefold Solver** | 1.890 | Apache-2.0 | sí | Planificación de turnos/rutas (JVM) |
| Mantención de maquinaria | **Atlas CMMS** (`Grashjs/cmms`) | 885 | **AGPL-3.0** | sí | Solo **conector**; AGPL ⇒ no se incrustar ni modificar dentro de ToKlean |
| IoT / balanzas / sensores | **ThingsBoard** | 22.753 | NOASSERTION (verificar) | sí | Entrada de pesajes y consumos de energía por máquina |
| Contabilidad personal/empresa | **Firefly III** | 25.407 | **AGPL-3.0** | sí | Conector; datos de caja, no de empresa chilena (SII) |
| Contabilidad | **Akaunting** | 10.362 | NOASSERTION (licencia de código "disponible", no abierta: verificar) | sí | Solo conector opcional y con revisión legal |
| Analítica / BI | **Metabase** | 50.802 | NOASSERTION (AGPL + comercial: verificar) | sí | El usuario conecta su BI a las exportaciones |
| Analítica / BI | **Apache Superset** | 75.803 | **Apache-2.0** | sí | Igual; permisiva |
| Documentos / certificados | **Paperless-ngx** | 48.978 | GPL-3.0 | sí | Archivo de certificados y manifiestos |
| Recolección de datos en terreno | **KoboToolbox** (`kpi`) | 190 | AGPL-3.0 | sí | Formularios de campo (recolectores) por conector |
| Automatización | **n8n** | 213.161 | NOASSERTION (licencia *fair-code*, no OSI: verificar) | sí | Que el usuario automatice con webhooks de ToKlean |
| Comercio | **Medusa** | 37.648 | NOASSERTION (verificar) | sí | Referencia de arquitectura de plugins; no la usamos |
| Análisis de ciclo de vida | **openLCA** (`GreenDelta/olca-app`) | 273 | MPL-2.0 | sí | Fuente de factores y de informes ACV |
| Análisis de ciclo de vida | **Brightway** | 148 | BSD-3-Clause | sí | Cálculo de ACV reproducible (Python) |
| Impacto on-chain (referencia) | **Regen Ledger** | 224 | NOASSERTION | sí | Modelo de créditos ecológicos: estudiar |
| Atestaciones (referencia) | **EAS** | 324 | MIT | sin cambios desde 2026-07 | Atestaciones de impacto firmadas |
| Certificados de impacto (referencia) | **Hypercerts** | 100 | NOASSERTION | **archivado** | No usar |
| Contabilidad de carbono (referencia) | **blockchain-carbon-accounting** | 220 | Apache-2.0 | **archivado** | Solo para estudiar el modelo |
| Multisig y apps | **Safe** (`safe-wallet-monorepo`) | 603 | GPL-3.0 | sí | **Modelo para el sistema de plugins** (Safe Apps) y custodia en producción |
| DAOs modulares | **Aragon OSx** | 107 | AGPL-3.0 | sí | **Referencia de gobernanza con plugins**; ideas, no código (AGPL) |

**Implicancias de licencia**
- **AGPL / GPL (Atlas, Firefly, Kobo, ERPNext, Dolibarr):** se usan **como servicios que corren aparte** y se hablan por API; ToKlean **no copia ni enlaza** su código. Aun así `cumplimiento` debe validar cada caso.
- **MIT / Apache / BSD (InvenTree, Traccar, OSRM, VROOM, Superset, Timefold):** se pueden usar como base de plantillas y herramientas **alojadas** por ToKlean.
- **NOASSERTION:** no se asume nada; la licencia se lee a mano y se registra en el manifiesto.
- Esto es **análisis técnico, no asesoría legal**.

**Lo que pidió el usuario, aterrizado:**
- *"Herramientas que desplegamos/desarrollamos en ToKlean, según plan"* → plugins `hosted` (p. ej. un inventario propio basado en InvenTree o un módulo de balance de masas), con el plan definido por la gobernanza.
- *"Herramientas que el usuario conecta manualmente, según licenciamiento y decisión suya"* → plugins `connector`: el usuario emite un token con *scopes*, instala su herramienta y la conecta; la licencia es **entre él y el publicador**, y ToKlean solo registra que la aceptó.

---

## 7. Plan por fases y por agente

| Fase | Entregable | Responsables |
|---|---|---|
| **A — terminar lo pendiente** | Desplegar v2 en Sepolia (esperando fondos), Worker y frontend con las direcciones nuevas | `deploys`, `wallets`, `qa` |
| **B — fundamentos** | `RuleBook` (v1 = base REP), `ImpactLedger` (atestación + puntos + emisión de REC con presupuesto), contratos pequeños (<10 KB c/u) y sus pruebas; revisión adversarial | `contratos`, `ciberseguridad`, `qa` |
| **C — gobernanza v2** | Delegación, categorías, peso híbrido, consejo de seguridad, página de gobernanza | `contratos`, `frontend`, `backend` |
| **D — ranking y gamificación** | Cálculo reproducible en el Worker, ranking por temporada, badges soulbound, misiones; anti-trampa | `backend`, `contratos`, `frontend`, `ciberseguridad` |
| **E — plugins** | `PluginRegistry`, API de tokens/exportación/webhooks, SDK y plantilla, catálogo y "Mis herramientas" | `contratos`, `backend`, `frontend`, `ciberseguridad`, `cumplimiento` |
| **F — herramientas propias** | Inventario y balance de masas (primeros plugins oficiales), conectores InvenTree/Traccar/Superset | `backend`, `frontend`, `contador` |
| **G — descentralización** | Safe + Timelock, traspaso de roles, auditoría externa, mainnet | `wallets`, `deploys`, `ciberseguridad` |

---

## 8. Riesgos principales
1. **Manipulación del ranking y de los puntos** (compras entre cuentas propias, atestaciones falsas): anti-trampa, bond, desafíos y topes **antes** de que los puntos valgan dinero.
2. **Plutocracia o apatía en la gobernanza:** delegación, bono por impacto acotado, quórum por tipo.
3. **Gobernanza capturada para vaciar la tesorería o cambiar roles:** categorías con supermayoría y esperas largas; consejo de seguridad.
4. **Plugins maliciosos:** permisos mínimos, *sandbox*, sin acceso a firmas, catálogo curado, retirada por gobernanza.
5. **Licencias:** declaración obligatoria y aceptación registrada; ToKlean no empaqueta código copyleft.
6. **Legal y tributario:** el token del 10 % **no cumple** la Ley REP; precios en **CLP** y cobros en pesos implican medios de pago, boletas y SII (ver decisión abierta); datos personales en plugins.
7. **Tamaño/gas en Sepolia:** cada módulo nuevo debe medirse; las funciones grandes se parten en contratos pequeños.
8. **Inflación de REC:** emisión solo con presupuesto por época y votación.

---

## 9. Lo que este diseño **no** hace
- No sustituye ni cumple la Ley REP ni otras obligaciones: ayuda a **registrar y demostrar**; el responsable legal sigue siendo el productor/gestor.
- No garantiza valor de mercado del REC/TKLN ni de los NFT.
- No decide precios: informa y ordena.

---

## 10. Decisiones

| # | Decisión | Estado |
|---|---|---|
| 1 | **Orden de trabajo**: terminar el despliegue v2 antes de construir `RuleBook`/`ImpactLedger` (lo nuevo se despliega como contratos adicionales). | **Decidido (2026-12-10)**: sí. El despliegue v2 en Sepolia está hecho; los roles de los lotes, el Worker y el frontend también (2027-01-01). |
| 2 | **Peso de voto**: TKLN en stake **+ bono acotado por puntos de impacto** (tope +50 %). Además, el ticker de la moneda pasa a **TKLN**. | **Decidido (2026-12-10)**: sí, híbrido con tope; ticker **TKLN** en toda la interfaz, API y documentación (la constante `TKN` de los contratos desplegados se conserva por inmutabilidad). |
| 3 | **Precios en CLP**: solo como referencia visual; el pago se hace en TKLN o REC. El cobro real en pesos queda como plugin posterior con revisión legal y tributaria. | **Decidido (2026-12-10)**: sí. |
| 4 | **Primeros plugins oficiales**: inventario/balance de masas propio + conector InvenTree. | **Decidido (2026-12-15)**: sí. |
| 5 | **Modelo de planes** (qué es gratis y qué de pago). | **Decidido (2026-12-15)**: lo define la gobernanza; mientras, todo gratis en testnet. |
| 6 | **Quién valida comercios y descripciones**. | **Decidido (2026-12-15)**: comité de compliance (hoy cuenta de testnet operada por el equipo de agentes, rotable por el admin) → comité elegido por la comunidad en la fase 2. Las aprobaciones de tiendas las ejecuta el agente, con criterios escritos, y quedan registradas en la cadena. |
| 7 | **Presupuesto de REC por época**. | **Decidido (2026-12-15)**: lo propone `contador` (con escenarios de escasez/abundancia) y lo aprueba el usuario antes de activar la emisión. |
| 8 | **Factores de impacto iniciales**. | **Decidido (2026-12-15)**: armarlos con fuentes públicas (openLCA/Brightway/EPA WARM) y revisión técnica; hasta entonces, valores marcados "estimación". Primero el factor de la red eléctrica de Chile (con fuente oficial) para `EnergyFactors`. |
