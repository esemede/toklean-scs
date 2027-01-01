# ToKlean — Documento técnico funcional

Justificación y funcionamiento de cada funcionalidad, para que el equipo de desarrollo programe y verifique contra él. Lo mantiene el agente `experto-circular`.

| | |
|---|---|
| Estado descrito | Lo publicado el 2027-01-01 (Worker `cf1f0eca-2bcf-4b63-9fcb-f44ab2c49587`, web `01e74ba`) en la red de pruebas Ethereum Sepolia (11155111), sin dinero real. Los contratos V2 de `src/v2/` no están desplegados |
| Fecha | 2027-01-01 |
| Especificación normativa (requisitos y escenarios) | `openspec/specs/<capacidad>/spec.md` |
| Cambios aún no publicados | `openspec/changes/` (hoy solo `redespliegue-contratos-v2`) |
| Cambios cerrados | `openspec/changes/archive/` |

## Cómo usar este documento

- Este documento explica **por qué** y **cómo**; la especificación dice **qué debe cumplirse**. Si se contradicen, manda el código desplegado, y la divergencia se reporta y corrige.
- "Implementado" no significa "probado por una persona con wallet real": cada capítulo lo distingue en *Estado y límites*.
- Las *Mejoras propuestas* no están aprobadas. Cada una se convierte en una propuesta en `openspec/changes/` antes de programarse.
- No es asesoría legal. CO2e siempre es una estimación. Nada en ToKlean cumple la Ley REP en nombre de un productor.

## Ciclo de desarrollo guiado por especificación

```mermaid
flowchart LR
  P[experto-circular: propuesta] --> A{Usuario aprueba}
  A --> I[contratos / backend / frontend]
  I --> S[ciberseguridad]
  S --> Q[qa: cada escenario]
  Q --> D[deploys, con aprobación]
  D --> F[openspec archive y documento]
  I -. especificación ambigua .-> P
  S -. hallazgo .-> I
  Q -. falla .-> I
```

## Índice

1. Dominio: materiales, logística inversa y Ley REP
2. Token y gobernanza (TKLN, faucet, staking, DAO)
3. Registro de impacto ambiental (árboles, ideas, lotes y limpiezas)
4. Pasaporte de producto y energía (CircularProductNFT, EnergyFactors)
5. Marketplace sostenible
6. Producto vivo (participaciones 90/10)
7. NFT como producto y reclamo por QR
8. Bóveda del QR digital, producción declarada y reseñas de tienda
9. Comunidad: reglas versionadas, puntos de impacto y ranking
10. Mapa del reciclaje
11. Administración y roles
12. Plataforma web: wallet, idiomas, dominio, indexador, API y archivos
13. Backlog propuesto (priorizado)

## Dominio: materiales, logística inversa y Ley REP

### Alcance y fuentes
- Estado normativo: resumen de `docs/REP-MATERIALES.md` (consulta del 2026-12-31, basada en extractos; no es asesoría legal).
- **[CG]** = conocimiento general del oficio, **no verificado** con fuente en este repositorio. Contaminantes, logística y gestores de la tabla son [CG] salvo indicación.
- Producto prioritario no implica metas vigentes; la categoría REP es del material, no del punto.

### Materiales
| Material (`MaterialType`) | Contaminantes típicos [CG] | Logística [CG] | Quién lo gestiona [CG] | Categoría y estado REP | ToKlean hoy cubre | No cubre |
|---|---|---|---|---|---|---|
| Papel y cartón (`PaperCardboard`) | grasa, humedad, alimentos, plastificados | enfardado; se degrada con agua | recolector, acopio, papelera | Envases: metas vigentes; diarios y revistas: prioritario sin metas | lote, mapa | distinguir envase de no envase |
| PET (`PET`) | restos, PVC, adhesivos | voluminoso; compactar | acopio, reciclador | Envases: metas vigentes (la parte envase) | lote, pasaporte, mapa | calidad o grado |
| HDPE, LDPE, PP, PS, otros | mezcla de resinas, suciedad, aditivos | baja densidad, sobre todo PS | acopio, reciclador especializado | Envases: metas vigentes (solo envases) | lote, mapa (`plastic`, `polystyrene`) | PVC como tipo propio |
| Vidrio (`Glass`) | cerámica, loza, vidrio plano | pesado, bajo valor por kg | campana, acopio, cristalería | Envases: metas vigentes | lote, mapa | color, vidrio plano |
| Aluminio y acero (`Aluminum`, `Steel`) | restos, químicos, aerosoles | compactable, valor alto en aluminio | acopio, chatarrería, fundición | Envases: metas vigentes; chatarra: no determinado | lote, mapa | chatarra diferenciada |
| Cartón para líquidos (`Tetrapak`) | restos de líquido | enjuagar y aplastar | acopio, reciclador específico | Envases: metas vigentes | lote, mapa | |
| Orgánicos (`Organic`) | plásticos, vidrio | perecible, trayectos cortos | compostaje, municipio | No prioritario | lote, mapa | plazos y sanidad |
| Textiles (`Textile`) | humedad, aceites, mezclas de fibra | clasificación manual | reúso, reciclador textil | Prioritario sin metas (decreto en elaboración) | lote, mapa | reúso vs. reciclaje |
| RAEE (`EWaste`) | piezas faltantes, sustancias peligrosas | protegido, desarme | gestor autorizado | DS 22/2025: metas aún no exigibles | lote con rol peligroso, mapa | subcategorías |
| Pilas (`Batteries`) | fugas, mezcla de químicas | envase seguro | gestor autorizado | DS 22/2025: metas aún no exigibles (menos de 5 kg) | lote con rol peligroso, mapa | separar de baterías |
| Baterías (`Batteries`) | ácido, riesgo de incendio (litio) | transporte peligroso | gestor autorizado | Anteproyecto en trámite | igual que pilas | categoría propia |
| Neumáticos (`Other`) | piedras, metal, barro | voluminoso | gestor de neumáticos | DS 8/2019: metas vigentes | mapa (`tyres`) | tipo propio, categorías A y B |
| Aceite lubricante (`Other`) | agua, solventes | líquido peligroso, estanco | gestor autorizado | Prioritario sin metas (DS 47/2023 anulado) | mapa (`engine_oil`) | tipo propio, medición en volumen |
| Aceite de cocina (`Other`) | agua, restos | envase cerrado | recolector específico | No es producto prioritario | mapa (`cooking_oil`) | tipo propio |
| Madera (`Other`) | pintura, preservantes, clavos | voluminosa | reúso, astillado | No prioritario | mapa (`wood`) | tipo propio |
| Escombros (`Other`) | mezcla con domiciliarios o peligrosos | muy pesado | gestor de construcción | No prioritario | mapa (`rubble`) | tipo propio |
| Peligrosos (sin tipo) | mezcla incompatible | DS 148/2003 | gestor autorizado | Fuera de REP salvo productos prioritarios | mapa (`hazardous_waste`) | manejo y trazabilidad |

"Lote" es `RecyclingBatchNFT`, que guarda peso, custodio y evidencia. "Mapa" es la etiqueta OSM, no una aceptación garantizada. Que un tipo exista en el contrato no implica que se haya operado con él.

### Qué decide si un material se recupera [CG]
- **Limpieza:** la contaminación en origen define si el lote se valoriza o se descarta; separar tarde es más caro y menos efectivo.
- **Densidad y transporte:** plásticos y latas sin compactar viajan casi vacíos; el vidrio y los escombros limitan por peso.
- **Masa mínima:** cada corriente necesita consolidar volumen antes de que un traslado se justifique; ToKlean no calcula ni planifica esa consolidación.
- **Mercado:** el precio del material recuperado frente al virgen decide quién lo retira; un punto puede dejar de recibirlo.
- **Peligrosidad:** RAEE, pilas, baterías y aceites requieren actores autorizados y contención, no solo un contenedor.

### Evidencia de valorización
| Nivel | Qué demuestra | En ToKlean |
|---|---|---|
| Declaración | alguien afirma haber recolectado | `registerCollection` |
| Custodia | un receptor distinto pesó y aceptó | `acceptBatch` |
| Transformación | hay un peso de salida procesado | `recordProcessing` |
| Reincorporación | un producto consumió gramos del lote | `manufacture` |
| Verificación externa | un tercero autorizado certifica la valorización | solo la certificación del producto; no hay certificado de valorización legal |

### Cadena de logística inversa
```mermaid
flowchart LR
  G[Generación] --> S[Separación en origen] --> R[Recolección] --> AC[Acopio] --> CL[Clasificación] --> P[Planta recicladora] --> F[Fabricante] --> V[Venta y uso] --> FIN[Recuperación al fin de vida]
  P -.rechazo.-> DF[Disposición final]
```

| Paso | Funcionalidad que actúa | Qué queda registrado | Brecha |
|---|---|---|---|
| Generación | ninguna | nada | sin registro del generador ni de lo puesto en el mercado |
| Separación en origen | mapa (orienta dónde entregar) | nada | sin guía por material ni rótulo REP |
| Recolección | `registerCollection` | peso declarado, origen, evidencia | sin rutas ni vehículos; recolector informal sin flujo simple |
| Acopio | `dispatch` y `acceptBatch` | pesaje del receptor | balanza no integrada; el peso lo digita el actor |
| Clasificación | `recordSorting` | peso tras retirar impropios | la merma no se caracteriza ni tiene destino |
| Planta | `recordProcessing` | peso de salida | sin certificado de valorización ni tipo de valorización |
| Fabricante | `manufacture` consume lotes; pasaporte | gramos reciclados usados | |
| Certificación e impacto | `certify`, `ImpactLedger` | auditor, puntos | factores por material sin fuente |
| Venta y uso | marketplace, producto vivo, NFT por QR | pedido, trazas | |
| Fin de vida | trazas voluntarias | eventos declarados | sin retorno obligatorio ni lote de regreso |
| Disposición final | `reject` | motivo como evidencia | sin peso ni destino final verificable |

### Controles antifraude existentes y faltantes
- **Existen:** peso que no puede crecer más de 2 % entre traspasos y no sube al clasificar o procesar; consumo no mayor que el disponible (evita doble uso del mismo lote); receptor distinto del emisor; manejo restringido de peligrosos antes de procesar.
- **Faltan:** peso inicial independiente (la recolección es autodeclarada), detección de evidencia reutilizada en contrato (la web solo avisa de coincidencias exactas), cuentas vinculadas, y verificación de autorizaciones sanitarias o ambientales de cada actor.

### Brechas frente a la Ley REP
- ToKlean **no es** un sistema de gestión, no declara ante el RETC ni acredita cumplimiento de metas por un productor.
- No hay noción de productor REP, introducción al mercado, subcategoría legal, comuna o región para cobertura, ni tipo de valorización.
- Neumáticos y aceites lubricantes, productos prioritarios, no tienen tipo de material propio en los contratos desplegados.
- La lista vigente de sistemas de gestión autorizados no está confirmada.

### Mejoras propuestas
- (Propuesta) Tabla versionada material a categoría y estado REP, revisada cada 3 meses por `cumplimiento`.
- (Propuesta) Subtipos fuera de la cadena (neumáticos, aceites, madera, escombros) en la metadata de evidencia, o un contrato nuevo.
- (Propuesta) Exportación por lote de masas, mermas y custodios como insumo para un gestor, sin presentarla como declaración oficial.

## Token y gobernanza (TKLN, faucet, staking, DAO)

### Justificación

- **Problema (supuesto de diseño):** una red de reciclaje necesita que quienes participan puedan pagar, ser recompensados y decidir reglas comunes (admisión de centros, uso de fondos, cambios de protocolo) sin depender solo del operador. No está demostrado que un token mejore las tasas de reciclaje.
- **Decisión de diseño:** un único ERC-1155 con tres usos separados: TKLN (utilidad y voto, con tope), REC (recompensa líquida, sin tope) y POR (prueba de compra de productos reciclados). El voto usa stake, no saldo, con snapshot para evitar voto prestado en el mismo bloque.
- **Hecho:** todo está desplegado en Sepolia, sin dinero real. Medido el 2027-01-01: 0 TKLN en stake y 0 propuestas.

### Actores y permisos

| Actor | Puede | No puede |
|---|---|---|
| Cualquier cuenta | reclamar faucet, hacer y retirar stake, cobrar REC, proponer (con umbral), votar, encolar y ejecutar | emitir, cambiar parámetros |
| `MINTER_ROLE` (staking, faucet, marketplace) | emitir cualquiera de los tres ids | superar el tope |
| `DEFAULT_ADMIN` (`0x4833…6360`) | roles, tope de suministro, faucet | cambiar parámetros de la DAO (`setParams`) |
| `PAUSER_ROLE` | pausar token y staking | pausar la DAO |
| `PARAMETERS_ROLE` (DAO y admin) | cambiar APR (máx. 50 %) | aplicar cambios retroactivos |
| `COMPLIANCE_ROLE` (comité) | aprobar propuestas Succeeded o Queued | ejecutar por sí solo, vetar (solo puede no aprobar) |
| `GUARDIAN_ROLE` (admin) | cancelar propuestas, pausa de 72 h | pausar de nuevo antes de 7 días |

El admin puede además concederse `MINTER_ROLE` y quitar el tope de TKLN (`setMaxSupply(1, 0)`): el tope no es inmutable.

### Funcionamiento

**Faucet** (`/faucet`, solo testnet): `claim()` emite 50 TKLN, una vez cada 24 h por dirección.

**Staking** (`/stake`):
1. El front pide `setApprovalForAll(staking, true)` si falta (autoriza a operar los tres ids).
2. `stake(monto)` mueve TKLN al contrato.
3. El REC se acumula con un índice global: `stake * APR * tiempo / 365 días` (APR inicial 12,5 %).
4. `claim()` emite el REC; `unstake(monto)` devuelve TKLN.

**DAO** (`/governance`):

```mermaid
flowchart LR
  P[Pending 1 día] --> A[Active 5 días]
  A -->|sin quórum o sin mayoría| D[Defeated]
  A -->|aprobada| S[Succeeded]
  S -->|queue| Q[Queued, timelock 2 días]
  Q -->|execute, con compliance si aplica| E[Executed]
  Q -->|14 días tras eta| X[Expired]
  P & A & S & Q -->|proponente o guardián| C[Canceled]
```

1. El proponente necesita 100 TKLN en stake un segundo antes de crear.
2. El front sube `{title, description, category}` como documento de evidencia a IPFS y llama `propose` con `target = 0x0` (señal). Al leerla compara el texto con su hash on-chain y no lo muestra si no coincide.
3. Voto único por cuenta, peso igual al stake en el snapshot. Quórum: 4 % del stake total del snapshot, contando a favor y abstención; además a favor debe superar a en contra.
4. Cualquiera encola y ejecuta. El contrato admite una llamada ejecutable (`target` + `data`, sin valor), pero la web no la construye.

### Datos y componentes

- Contratos: `src/token/ToKleanToken.sol`, `src/token/TokenFaucet.sol`, `src/staking/ToKleanStaking.sol`, `src/governance/ToKleanGovernance.sol`. Despliegue: `script/DeployEconomy.s.sol` y `backend/scripts/deploy-testnet.ts`.
- Funciones: `mint`, `setMaxSupply`, `claim`, `configure`, `stake`, `unstake`, `setAprBps`, `getPastStake`, `propose`, `castVote`, `approveCompliance`, `queue`, `execute`, `cancel`, `emergencyPause`, `setParams`.
- Eventos: `SupplyCapUpdated`, `Claimed`, `ConfigUpdated`, `Staked`, `Unstaked`, `AprUpdated`, `ProposalCreated`, `VoteCast`, `ComplianceApproved`, `ProposalQueued`, `ProposalExecuted`, `ProposalCanceled`, `EmergencyPause`, `ParamsUpdated`.
- Backend: no hay endpoints propios; el front lee los contratos directamente. `/v1/config` publica la dirección del token.
- Front: `pages/{Faucet,Stake,Governance}.tsx`, `components/{StakeForm,GovProposal}.tsx`, `components/economy/`, `hooks/{useEconomy,useGovernance}.ts`, `services/{token,staking,governance}.ts`.
- Admin (`/admin`): `setAprBps`, `mint`, `setMaxSupply`, `TokenFaucet.configure`, `approveCompliance`, pausas y roles.

### Reglas y restricciones

- Nombre on-chain del id 1: `TKN`; en interfaz y documentación: TKLN.
- La pausa del **staking** no impide retirar; la pausa del **token** sí (ni retiro ni transferencias).
- `Succeeded` sin encolar no expira; solo expira lo que está en cola.
- `cancel` admite también propuestas `Defeated` o `Expired`.
- `approveCompliance` y `cancel` funcionan durante la pausa de emergencia.
- La exigencia de cumplimiento depende de la categoría que elige el proponente.
- Límites de parámetros: votación 1 h a 30 días, retraso hasta 14 días, timelock hasta 30, quórum 1 a 10.000 bps, umbral mayor que 0.

### Relación con Ley REP y materiales

- Ningún token acredita cumplimiento de la Ley 20.920, metas de valorización ni sustituye el registro en RETC (criterio de `cumplimiento`, no asesoría legal).
- La categoría `CenterAdmission` es una señal de gobernanza: no otorga autorización sanitaria a un centro ni concede roles en `RecyclingBatchNFT`.
- POR se asocia a compras en el marketplace (capacidad aparte); no mide kilos reciclados.

### Estado y límites

- **Probado:** pruebas Foundry de token, staking y gobernanza en verde (ejecutadas el 2027-01-01). Existen pruebas Vitest en el front, no ejecutadas en esta revisión.
- **Medido en Sepolia:** parámetros 1 día / 5 días / 2 días / 4 % / 100 TKLN, APR 1250, faucet 50 TKLN cada 24 h habilitado.
- **No probado con wallet real:** sin evidencia de un ciclo completo de propuesta; on-chain hay 0 propuestas.
- **Riesgos:**
  - La exigencia de comité depende de la categoría que declara el proponente. **Mitigado** en la web: se muestran destino y función y se avisa si la acción no pasará por el comité. La corrección en contrato está en `redespliegue-contratos-v2`, sin desplegar.
  - El título y la descripción no se leen de ningún índice; con muchas propuestas, todo depende del RPC.
  - Admin es una sola cuenta (con delegación EIP-7702) que reúne admin, guardián y parámetros; el faucet permite acumular TKLN de voto con varias direcciones.
  - Un APR alto emite REC sin tope.
- **Deuda:** `uri(1)` devuelve "TKN"; no hay delegación de voto.

### Mejoras propuestas

- (Pendiente de despliegue) Comité obligatorio para toda acción externa: `ToKleanGovernanceV2` en `redespliegue-contratos-v2`.
- (Propuesta) Antes de mainnet: admin en Safe más Timelock, guardián multisig separado, tope de REC o presupuesto de emisión, y sin faucet.
- (Propuesta) Plazo de caducidad para propuestas `Succeeded` no encoladas.

## Registro de impacto ambiental (árboles, ideas, lotes y limpiezas)

### Justificación

- **Problema:** las acciones ambientales se reportan sin trazabilidad; son fraudes típicos el doble conteo, los pesos inflados y la evidencia reutilizada.
- **Decisión de diseño:** cada acción es un NFT con hash de evidencia on-chain y archivo en IPFS; quien declara no puede verificarse; en lotes, la custodia cambia solo cuando el receptor pesa y acepta.
- **Supuesto:** los verificadores y gestores con rol son independientes y visitan o pesan de verdad. El contrato solo comprueba que las direcciones sean distintas: no prueba que la evidencia sea auténtica ni única.

### Actores y permisos

| Registro | Declara | Verifica o recibe |
|---|---|---|
| Árbol (`TreeNFT`) | cualquier cuenta | `VERIFIER_ROLE` distinto de plantador y dueño |
| Idea (`RecyclingIdeaNFT`) | cualquier cuenta (respaldo: cualquiera menos el autor) | `VERIFIER_ROLE` (no el autor al curar; no el implementador al registrar implementación) |
| Lote (`RecyclingBatchNFT`) | `COLLECTOR_ROLE` | `COLLECTION_CENTER_ROLE`, `RECYCLER_ROLE`, `MANUFACTURER_ROLE`; `HAZARDOUS_HANDLER_ROLE` para peligrosos |
| Limpieza (`CleanupActionNFT`) | `ORGANIZER_ROLE` | `VERIFIER_ROLE` distinto del organizador; reclama cualquiera |

`DEFAULT_ADMIN_ROLE` concede roles y cambia la imagen base; `PAUSER_ROLE` pausa. Una cuenta puede acumular varios roles: la separación depende de cómo se asignen.

### Funcionamiento

**Evidencia (común):** la wallet firma un mensaje válido 1 h; `POST /api/ipfs/upload` (Pages Function) valida firma, tamaño y tipo real y fija en Pinata. Primero suben las fotos, luego un JSON `toklean.evidence/v1` (tipo, red, contrato, actor, fecha, datos, archivos). Su URI y keccak256 van al contrato.

**Árbol:** `plant` (Pendiente) → `verifyPlanting` (Verificado o Rechazado; fija CO2 anual estimado, máx. 500 kg) → `recordCheckpoint` (Creciendo, Maduro, Muerto) y `reportProgress` (solo evento). CO2 estimado = anual × tiempo desde la verificación, detenido al morir.

**Idea:** `proposeIdea` → `endorse` → `review` (En revisión, Aprobada, Rechazada) → `registerImplementation` (Implementada). La web genera un documento canónico `toklean.idea/1`, sin fecha ni autor: el mismo contenido da el mismo hash, y si ya existe no se pide firmar el registro.

**Lote:**

```mermaid
flowchart LR
  R[Recolectado] -->|dispatch + accept| AC[En acopio] -->|recordSorting| C[Clasificado]
  C -->|dispatch + accept| P[En recicladora] -->|recordProcessing| PR[Procesado]
  PR -->|dispatch + accept| F[En fabricante] -->|manufacture| X[Consumido]
```

El fabricante también puede consumir desde `Procesado` si es dueño del lote. `reject` descarta (custodio o verificador).

**Limpieza:** `createCampaign` → tras el fin, `finalizeCampaign` (raíz Merkle de participante, campaña, gramos; total pesado; evidencia) → `claim` acuña insignia soulbound (ERC-5192).

### Datos y componentes

- Contratos: `src/{TreeNFT,RecyclingIdeaNFT,RecyclingBatchNFT,CleanupActionNFT}.sol`, `src/common/{ImpactNFTBase,Types}.sol`, `src/interfaces/`.
- Eventos: `TreePlanted`, `PlantingVerified`, `CheckpointRecorded`, `ProgressReported`; `IdeaProposed`, `IdeaEndorsed`, `IdeaReviewed`, `ImplementationRegistered`; `BatchRegistered`, `BatchDispatched`, `DispatchCancelled`, `StepRecorded`, `BatchConsumed`; `CampaignCreated`, `CampaignFinalized`, `BadgeClaimed`, `Locked`.
- Backend: `GET /v1/logs` (`backend/src/logs/`), porque el RPC público poda historial.
- Subida: `toklean-front/functions/api/ipfs/upload.ts`, `functions/_lib/upload.ts`, `src/lib/ipfsAuth.ts`.
- Front: `pages/{ImpactoNFT,Verificacion,Dashboard}.tsx`, `components/impact/{TreesTab,IdeasTab,TraceTab,ImpactCounters}.tsx`, `components/verification/`, `hooks/{useImpactNft,useVerification,useImpactStats}.ts`, `services/{impact,impactNft,verification,ipfs}.ts`.

| Función | En la aplicación |
|---|---|
| Plantar, ver mis árboles, proponer y respaldar ideas, consultar lotes | Sí |
| Verificar árboles pendientes, pasaporte público de árbol, actividad reciente | Sí |
| Controles, avances, curaduría, implementaciones, custodia de lotes, limpiezas | **No** (solo llamada directa al contrato) |
| Roles, pausas, imagen base | `/admin` |

### Reglas y restricciones

- Árbol: evidencia obligatoria; coordenadas válidas; fecha no futura; Rechazado, Muerto y los estados previos no se revierten.
- Idea: título 1 a 120 bytes; hash único; regalía declarada 5 % (ERC-2981, su pago depende del mercado).
- Lote: sin transferencias libres; tolerancia de báscula +2 % **por cada entrega** (se acumula); clasificar y procesar solo puede bajar el peso.
- Limpieza: finalización única; la suma reclamada no supera el total pesado; quemar la insignia no permite reclamarla otra vez ni descuenta estadísticas.
- Archivos: 10 MB por defecto; JPEG, PNG, WebP, HEIC, JSON, PDF, MP4.
- Privacidad: coordenadas, direcciones y evidencias quedan públicas y permanentes.

### Relación con Ley REP y materiales

- El lote admite 16 materiales: PET, HDPE, LDPE, PP, PS, otro plástico, aluminio, acero, vidrio, papel y cartón, Tetrapak, RAEE, baterías, textil, orgánico, otro.
- **Hecho (según `docs/REP-MATERIALES.md`, consulta 2026-12-31, extractos sin texto completo):** envases y embalajes y neumáticos tienen metas vigentes; AEE y pilas tienen decreto sin metas exigibles; baterías está en anteproyecto. El enum no distingue pilas ni neumáticos ni aceites.
- **Decisión de diseño:** RAEE y baterías se marcan peligrosos y exigen gestor con rol. La correspondencia de ese rol con una autorización sanitaria (D.S. 148) es un **supuesto**: el contrato no la verifica.
- Un lote o una insignia no acreditan cumplimiento REP de un productor ni reemplazan registros oficiales.

### Estado y límites

- **Probado:** pruebas Foundry de los cuatro contratos en verde (2027-01-01). Hay pruebas Vitest de servicios, hooks y pestañas, no ejecutadas aquí.
- **Medido en Sepolia (2027-01-01):** 0 árboles, 0 ideas, 1 lote, 0 campañas. De las cuentas documentadas en el repositorio, **ninguna** tiene `VERIFIER_ROLE` en árbol, idea ni limpieza, ni `ORGANIZER_ROLE`; el auditor solo lo tiene en lotes y pasaporte. Mientras el admin no lo conceda, el panel de árboles no tiene operador conocido.
- **No probado con wallet real:** plantar, verificar, proponer, subir evidencia.
- **Deuda y riesgos:**
  - Los contratos actuales no exigen evidencia única en árboles, lotes ni limpiezas. **Mitigado** en la web con avisos de evidencia repetida al verificar árboles y consultar lotes; decide el verificador. La corrección está en `redespliegue-contratos-v2`, sin desplegar.
  - El aviso compara los 100 árboles más recientes y los hashes y CID declarados en sus documentos; no compara imágenes parecidas.
  - El hash de una idea solo prueba identidad exacta: cambiar una letra da otro. Las registradas con el formato anterior conservan su hash.
  - La comprobación contra el hash on-chain es a pedido, hasta 10 MB y 20 s; si la puerta de enlace falla, el resultado es "no se pudo comprobar". Prueba integridad, no veracidad.
  - El material reciclado y su CO2e suman solo el peso de salida de lotes procesados y no rechazados; lo declarado se muestra aparte. Ese peso lo informa el reciclador, no un tercero. Los árboles plantados incluyen pendientes y rechazados.
  - Rechazar un lote no descuenta `processedGramsByMaterial` ni `verifiedGramsByCollector`.
  - El CO2e del panel usa factores por material sin verificar (`services/impact.ts`): siempre "estimado".
  - CO2 de árboles: solo se leen los 300 más recientes.

### Mejoras propuestas

- (Propuesta) Contadores basados en peso confirmado por un tercero.
- (Pendiente de despliegue) Evidencia de registro única en contrato: `redespliegue-contratos-v2`.
- (Propuesta) Pantallas de custodia, limpiezas y curaduría; asignar verificadores en los contratos reutilizados.
- (Propuesta) Consolidar los materiales del lote con la taxonomía del mapa.

## Pasaporte de producto y energía (CircularProductNFT, EnergyFactors)

### Justificación

- **Problema:** "hecho con material reciclado" y "fabricación limpia" suelen afirmarse sin respaldo.
- **Decisión de diseño:** el pasaporte descuenta material de lotes trazados (no se puede usar dos veces), recibe la energía por tipo y cantidad y calcula en el contrato el porcentaje renovable y las emisiones; la certificación exige criterios on-chain **y** un auditor distinto del fabricante.
- **Supuesto:** los kWh, agua, residuos, emisiones de proceso y el informe son autodeclarados; el contrato no mide nada. El CO2e es siempre una estimación, nunca una compensación.

### Actores y permisos

| Actor | Puede | No puede |
|---|---|---|
| `MANUFACTURER_ROLE` (fabricante) | crear pasaportes con lotes propios | certificar los suyos |
| `VERIFIER_ROLE` (auditor) | certificar, rechazar, revocar | actuar sobre un producto que fabricó |
| Admin de `CircularProductNFT` | cambiar criterios, roles, imagen base | editar datos de un pasaporte |
| Admin de `EnergyFactors` | cambiar factores (máx. 5.000 g/kWh) | alterar emisiones ya guardadas |
| `PAUSER_ROLE` | pausar fabricación, certificación y transferencias | |
| Público | consultar en `/verificacion` | |

El contrato de productos necesita `CONSUMER_ROLE` en `RecyclingBatchNFT` (medido en Sepolia: concedido).

### Funcionamiento

1. El fabricante, dueño de uno o más lotes Procesados o En fabricante, completa el formulario (`/nft`, pestaña de herramientas, trazabilidad): nombre, masa, lotes y kilos, energía por tipo, agua, residuos, emisiones de proceso, planta, método y archivo del informe.
2. El front previsualiza el mismo cálculo del contrato, sube el informe y el documento de evidencia a IPFS.
3. `manufacture(to = su wallet, …, inspiredByIdea = 0)`: consume los lotes, calcula energía, renovable y CO2e y acuña.
4. El auditor ve los pendientes en `/verificacion?tab=panel`, adjunta evidencia y llama `certify`.
5. Cualquiera consulta veredicto, criterios y cadena de custodia.

Cálculo: `CO2e = Σ(Wh × factor / 1000) + proceso`; `renovable = Wh renovables / Wh totales`.

```mermaid
stateDiagram-v2
  [*] --> Declarado
  Declarado --> Certificado: certify(true) y cumple criterios
  Declarado --> Rechazado: certify(false)
  Certificado --> Revocado: certify(false)
```

### Datos y componentes

- Contratos: `src/CircularProductNFT.sol`, `src/product/EnergyFactors.sol`, `src/interfaces/IRecyclingBatch.sol`.
- Funciones: `manufacture`, `certify`, `setCriteria`, `meetsCleanCriteria`, `statusOf`, `manufacturerOf`, `getProduct`, `getManufacturingData`, `setFactor`, `totals`.
- Eventos: `ProductManufactured` (nombre, URI del informe), `MaterialUsed`, `EnergyUsed`, `EnergyRecorded`, `CleanStatusChanged`, `CriteriaUpdated`, `FactorUpdated`.
- Backend: `/v1/logs` para nombre, insumos y energía; `/v1/config` publica la dirección (`products`).
- Front: `components/impact/{ManufactureForm,TraceTab}.tsx`, `components/verification/{ProductPassport,VerifierPanel}.tsx`, `services/{product,verification}.ts`, `hooks/{useImpactNft,useVerification,useEnergyFactors}.ts`; factores en `/admin/factores`.
- Relacionado (otras capacidades): `ToKleanCatalog` consulta `statusOf` para marcar productos certificados; `LivingProduct.register` solo admite al fabricante del pasaporte.

Factores vigentes (g CO2e/kWh): renovable 30, red 480, diésel 850, bencina 1000, leña 400, otra 800.

### Reglas y restricciones

- 1 a 20 insumos; masa mayor que 0; reciclado total no mayor que la masa; hash de informe obligatorio (la URI puede ir vacía en el contrato).
- Criterios iniciales y medidos en Sepolia: reciclado al menos 30 %, renovable al menos 50 %, como máximo 2.000 g CO2e/kg.
- La lista de energía puede ir vacía: energía 0, renovable 0 % (no certifica con el criterio actual, pero queda declarado). El formulario web exige al menos una línea.
- `inspiredByIdea` solo comprueba que la idea exista, aunque esté rechazada.
- Cambiar criterios no cambia estados; un pasaporte Certificado puede mostrar criterios no cumplidos.
- Rechazado y Revocado son finales; el material consumido no se devuelve al lote.
- El pasaporte es transferible; `tokenURI` devuelve solo la imagen base (`ipfs://` en el despliegue), sin metadatos: las wallets no muestran nombre ni imagen. Se omitió el JSON por el tope de gas de Sepolia.

### Relación con Ley REP y materiales

- El "contenido reciclado" es la masa descontada de lotes sobre la masa del producto, sin distinguir materiales ni posconsumo de preconsumo.
- La trazabilidad puede servir de respaldo documental a un productor o gestor, pero **no** acredita cumplimiento de metas de la Ley 20.920, no es ecoetiqueta oficial ni declaración ambiental certificada.
- El cierre del ciclo (recuperación) se registra en `LivingProduct`, fuera de este capítulo.

### Estado y límites

- **Probado:** pruebas Foundry de `CircularProductNFT` en verde (2027-01-01).
- **Medido en Sepolia:** 2 pasaportes y 1 lote; auditor con `VERIFIER_ROLE` y distinto del fabricante.
- **No probado con wallet real** desde la interfaz: fabricar y certificar (sin evidencia registrada).
- **Riesgos:**
  - Factores no verificados; `docs/FACTORES-ENERGIA.md` propone red 200 (Chile) y renovable 40, sin firmar. Con 480 la red se sobrestima según esa revisión.
  - El umbral de 2.000 g/kg no tiene fuente (pendiente en `docs/GUIA-PROYECTO.md`).
  - El fabricante puede sobredeclarar renovable o subdeclarar kWh y proceso; la única barrera es el auditor.
  - No hay versión de factores en el pasaporte: comparar productos de distintas fechas exige los eventos `FactorUpdated`.
  - El panel solo revisa los 100 eventos más recientes y muestra hasta 12 pendientes.
  - El formulario se muestra a cualquier wallet; sin rol, la transacción falla recién al enviar (y después de subir el informe a IPFS).

### Mejoras propuestas

- (Propuesta) Verificar fuentes y firmar factores con fecha y referencia publicadas.
- (Propuesta) Mostrar junto a cada CO2e "estimado" y los factores vigentes al fabricar.
- (Propuesta) Comprobar el rol antes de subir el informe.
- (Propuesta) En una futura versión: metadatos JSON, energía obligatoria e idea solo Aprobada o Implementada.
- (Propuesta) Exigir al auditor evidencia de medidores o facturas.

## Marketplace sostenible

### Justificación
- **Problema (supuesto de producto):** un material reciclado solo cierra el ciclo si el producto que lo incorpora encuentra comprador. El marketplace da salida comercial a productos y servicios de comercios revisados.
- **Hecho:** la venta, la custodia del pago y la reputación se ejecutan en contratos en Sepolia. Los tokens no tienen valor real.
- **Decisiones de diseño:**
  - Escrow, para que el comprador no dependa de la buena fe de la tienda.
  - Aprobación previa de comercios, como filtro humano.
  - Pagos "pull": una cuenta que rechaza tokens no bloquea un pedido.
  - Tres contratos separados por el tope de gas por transacción.
- **Supuesto:** un pasaporte certificado y una declaración de producción influyen en la compra. No hay datos que lo midan.

### Actores y permisos
| Actor | Puede |
|---|---|
| Comercio (tienda) | Postular, editar perfil, publicar (aprobado), marcar envío, devolver el pago |
| Comprador | Comprar, confirmar, reembolsarse por no envío, disputar, valorar |
| `MERCHANT_ADMIN_ROLE` | Aprobar, rechazar, suspender y reintegrar comercios |
| `ARBITER_ROLE` | Resolver disputas |
| `PARAMETERS_ROLE` (marketplace y catálogo) | Comisión, POR, tesorería, ventanas, medios de pago |
| `PAUSER_ROLE` (catálogo) | Pausar publicar y comprar |
| `DEFAULT_ADMIN_ROLE` | Roles; fijar una sola vez `marketplace` y `living` |
| Cualquiera | `releaseAfterTimeout`, `withdraw` (los fondos van a su dueño) |

### Funcionamiento
1. La tienda sube su perfil al backend (firma de wallet) y envía `applyAsMerchant(uri)`.
2. El comité ejecuta `reviewMerchant`. La tienda aprobada personaliza lema, banner, logo, enlaces y políticas con `updateProfile`.
3. Publica: imagen y metadata `toklean.listing/1` al backend y `createListing`. Con pasaporte, antes hace `approve` y el NFT queda en custodia.
4. El comprador ejecuta `buy(listingId, qty, maxUnitPrice)`; requiere `setApprovalForAll` del token al marketplace.
5. La tienda ejecuta `markShipped` con URL de seguimiento o texto.
6. El comprador confirma, disputa o deja vencer la ventana.
7. Vendedor, comprador y tesorería retiran con `withdraw`.

```mermaid
stateDiagram-v2
  [*] --> Paid: buy
  Paid --> Shipped: markShipped
  Paid --> Completed: confirmReceived
  Paid --> Refunded: refundUnshipped (7 d) o refundBySeller
  Shipped --> Completed: confirmReceived o releaseAfterTimeout (14 d)
  Shipped --> Refunded: refundBySeller
  Shipped --> Disputed: openDispute
  Disputed --> Resolved: resolveDispute
  Disputed --> Refunded: claimDisputeTimeout (30 d)
```

### Datos y componentes
- **Contratos** (`src/marketplace/`): `ToKleanMerchantRegistry`, `ToKleanCatalog`, `ToKleanMarketplace`.
- **Eventos:** `MerchantApplied`, `MerchantReviewed`, `MerchantSuspended`, `ListingCreated`, `ListingUpdated`, `ListingStatusChanged`, `OrderCreated`, `OrderShipped`, `OrderCompleted`, `OrderRefunded`, `DisputeOpened`, `DisputeResolved`, `PorRewarded`, `Rated`, `Withdrawn`.
- **Backend:** `backend/src/indexer/indexer.ts` (el evento marca qué cambió y se relee el contrato), `api/router.ts`, `api/query.ts`, `api/dto.ts`, `api/upload.ts`, `metadata/schema.ts`, `keeper.ts`, `worker/index.ts` (cron cada minuto, estado en D1).
- **Endpoints:** `GET /v1/config`, `/v1/listings[/:id]`, `/v1/merchants[/:addr]`, `/v1/orders[/:id]` (la lista exige `buyer` o `seller`), `/v1/accounts/:addr`, `/v1/stats`; `POST /v1/media`, `/v1/metadata?kind=listing|merchant`, `/v1/sync`.
- **Frontend** (`toklean-front/src/`): `pages/Marketplace{,Listing,Sell,Store,Orders}.tsx`, `components/marketplace/`, `hooks/useMarketplace.ts`, `services/marketplace{,Api}.ts`.
- **Admin:** comercios, parámetros, disputas y pausas desde `/admin` (`services/admin.ts`).
- La página de vendedor muestra panel de pedidos, alertas (plazo vencido, disputas, stock de 2 o menos) y métricas calculadas en el navegador.

### Reglas y restricciones
| Regla | Valor |
|---|---|
| Comisión | 200 pb (2 %), tope 1000 pb; se fija en cada pedido |
| POR por producto con pasaporte | 1000 pb (10 % del monto), tope 5000 pb |
| Plazo de envío / confirmación / resolución | 7 / 14 / 30 días |
| Rangos configurables | 1-30, 3-60 y 7-90 días |
| Medios de pago | TKN (1) y REC (2); POR (3) no habilitado |
| URIs on-chain | 1 a 256 bytes |
| Imagen / metadata | 2 MB / 32 KB |

Valores leídos en Sepolia el 2027-01-01: comisión, POR, ventanas, `living` configurado, POR no aceptado como pago y `MINTER_ROLE` concedido al marketplace.

- El vendedor puede marcar envío después del plazo si el comprador aún no se reembolsó.
- En `Paid` no hay disputa; en `Disputed` la tienda ya no puede devolver voluntariamente.
- Un reembolso tras el envío no repone stock. Un producto con pasaporte queda custodiado y la tienda debe cerrar la publicación para recuperarlo.
- `Resolved` no cuenta como venta completada ni permite valorar.
- Un fallo al emitir POR no impide el cobro.
- La suspensión bloquea nuevas compras; el comercio suspendido aún puede editar o cerrar lo que ya tiene.

### Relación con Ley REP y materiales
- El marketplace no registra toneladas valorizadas, no es un sistema de gestión y no cumple obligaciones de un productor bajo la Ley 20.920.
- El vínculo con materiales es opcional: pasaporte `CircularProductNFT` certificado (`cleanVerified`), `recycledContentPct` y declaración de producción (ver bóveda, producción y reseñas). Lo declarado por la tienda no está verificado.
- Las políticas de envío y devolución son texto libre de la tienda. Su conformidad con la normativa de consumo no se ha revisado (agente `cumplimiento`).

### Estado y límites
- **Implementado y desplegado** en Sepolia (`deployments/11155111.json`). `orderCount` medido: 1.
- **Probado:** las suites Foundry de registro, catálogo, marketplace e invariantes se ejecutaron junto a las de producto (128 pruebas en verde), y 105 pruebas de backend (API, indexador y bóveda). Las pruebas del frontend no se ejecutaron en esta revisión.
- **No probado en real:** no consta en esta revisión un recorrido completo desde el sitio con wallet real, incluidas disputa y personalización.
- **Keeper apagado** (`KEEPER_AUTO_RELEASE` y `KEEPER_AUTO_WITHDRAW` en `false`): alguien debe enviar la liberación y cada cuenta su retiro.
- **Posibles defectos observados:**
  - El stock repuesto tras un reembolso puede no cuadrar si la tienda lo editó con pedidos abiertos. **Mitigado** en la web: relee el stock on-chain antes de firmar y se detiene si cambió. Queda una ventana entre la lectura y la transacción, que cierra `ToKleanCatalogV2` (`redespliegue-contratos-v2`, sin desplegar).
  - **Pendiente:** al editar textos o producción se conservan todos los campos que entrega la API, pero una imagen adicional que la API filtra por su origen (`backend/src/indexer/indexer.ts`) no llega a la web y se pierde sin aviso. Cambiar solo precio o stock reutiliza la URI y no pierde nada.
  - `backend/wrangler.toml:25` usa `MARKETPLACE_START_BLOCK` 12307200 frente a 12275972 del despliegue; al reindexar desde cero convendría verificar que no falten eventos.
- **Riesgos:** reputación y ventas inflables con dos cuentas propias (cuesta la comisión); árbitro, comité y pausa concentran confianza; los límites de subida son por instancia del Worker; sin auditoría externa.

### Mejoras propuestas
- (Pendiente de despliegue) Stock esperado en `updateListing`: `ToKleanCatalogV2` en `redespliegue-contratos-v2`.
- (Propuesta) Informar en la API cuántas imágenes se filtraron y detener la edición si falta alguna.
- (Propuesta) Activar el keeper o avisar al vendedor y comprador de los plazos.
- (Propuesta) Evidencia con archivos en disputas, en lugar de un texto corto.
- (Propuesta) Categoría de material reciclado en la publicación, para filtrar por material.

## Producto vivo (participaciones 90/10)

### Justificación
- **Problema:** al venderse un producto, el fabricante suele perder el rastro, lo que dificulta reparar, revender con historia o recuperar materiales.
- **Decisión de diseño:** el comprador recibe el 90 % de las participaciones y el fabricante conserva un 10 % intransferible. Así queda registrado como parte del producto aunque cambie de dueño.
- **Supuesto:** esa participación motiva o facilita la recuperación. No está demostrado: el contrato no impone retornos ni paga por ellos.
- **Hecho:** cada evento de vida queda on-chain con hash y URI de evidencia. El contrato no verifica que el hecho haya ocurrido.

### Actores y permisos
| Actor | Puede |
|---|---|
| Fabricante del pasaporte (`manufacturerOf`) | Registrar la unidad una vez, cambiar su URI, agregar eventos y marcar `Recovery` |
| Comprador con el QR | Reclamar las participaciones |
| Titular de participaciones | Agregar eventos; transferir (excepto el productor) |
| Público | Leer la página `/living/:id` |

No hay administrador, pausa ni roles en el contrato.

### Funcionamiento
1. El fabricante tiene un pasaporte `CircularProductNFT`. En "Vender" activa la unidad (`LivingActivate`).
2. El navegador genera la llave, sube título, descripción y fotos como evidencia a IPFS y envía `register(passportId, direcciónDeLlave, uri)`.
3. Muestra una sola vez el QR `https://toklean.cl/living/<id>#k=<llave>`, que va dentro del paquete.
4. La venta por el marketplace completa el pedido y el catálogo envía el pasaporte a `LivingProduct`.
5. El comprador abre el QR, firma con la llave el digest (red, contrato, pasaporte, su cuenta) y envía `claim`.
6. Se acuñan 90 participaciones al comprador y 10 al productor (id = id del pasaporte).
7. Los titulares registran `Note`, `Resale`, `Repair`, `Disposal` o `Recovery`.

```mermaid
sequenceDiagram
  participant F as Fabricante
  participant L as LivingProduct
  participant K as Catalog
  participant C as Comprador
  F->>L: register(id, llave, uri)
  C->>K: compra y confirmación (vía Marketplace)
  K->>L: transfiere el pasaporte
  C->>L: claim(id, firma de la llave)
  L-->>C: 90 participaciones
  L-->>F: 10 participaciones (bloqueadas)
```

### Datos y componentes
- **Contrato:** `src/marketplace/LivingProduct.sol` (ERC-1155). `Unit { producer, claimKey, claimed, recovered, traceCount }`.
- **Funciones:** `register`, `setUri`, `claim`, `addTrace`, `claimDigest`, `getUnit`, `uri`.
- **Eventos:** `UnitRegistered`, `Claimed`, `TraceAdded`, `UriUpdated`.
- **Enganche:** `ToKleanCatalog.setLiving` (una sola vez) y `finish` con resultado `Deliver`.
- **Backend:** sin rutas propias; sus logs se indexan y se sirven en `GET /v1/logs`.
- **Frontend** (`toklean-front/src/`): `pages/LivingProduct.tsx`, `hooks/useLiving.ts`, `components/marketplace/LivingActivate.tsx`, `lib/claimSecret.ts`, `services/product.ts`, y el script de `index.html`.

### Reglas y restricciones
- 100 participaciones: 90 comprador, 10 productor.
- Las participaciones que estén en la cuenta del productor no se pueden mover, incluidas las que recompre.
- `claim` exige que el pasaporte esté en custodia del contrato; no comprueba un pedido. La prueba es la posesión de la llave.
- La firma incluye la cuenta: copiarla de la mempool no sirve.
- `Recovery` de un titular que no es el productor se registra, pero no marca la unidad (la interfaz no le ofrece esa opción).
- La URI de evidencia no tiene límite ni validación on-chain.
- La llave no se guarda: si se pierde antes del reclamo, no hay función para reemplazarla.

**Qué ve el público en `/living/:id`**
- Nombre, metadata en IPFS, estado (esperando o reclamado), reparto 90/10 y línea de tiempo con evidencias.
- El historial se lee de eventos desde el bloque de despliegue, con un máximo de 100 hechos.

### Relación con Ley REP y materiales
- Es un registro de trazabilidad. No reemplaza ni traspasa las obligaciones de la Ley 20.920, que siguen en el productor (así lo declaran el contrato y la interfaz).
- `Recovery` es una declaración del productor: no acredita pesaje, gestor autorizado ni valorización, y no debe contarse como cumplimiento de metas.
- Para productos prioritarios (por ejemplo AEE o pilas), la evidencia de gestión tendría que provenir de un gestor; hoy no se exige.

### Estado y límites
- **Implementado y desplegado** en Sepolia; `living()` del catálogo apunta a `0x4c639e4EEb96384413C2E92b03976772F4cE7221` (medido el 2027-01-01).
- **Probado:** `test/LivingProduct.t.sol` (9 pruebas), en verde dentro de la corrida de 128.
- **No probado en real:** no consta en esta revisión el ciclo con wallet real y QR impreso.
- **Riesgo principal:** el catálogo actual entrega el pasaporte a `LivingProduct` aunque la unidad no esté registrada, y entonces el comprador no puede reclamar. **Mitigado** en la web: no deja publicar ni comprar sin unidad activada, relee el estado antes de firmar, señala al fabricante lo vendido sin activar e informa al comprador. Los controles son de interfaz; la corrección en contrato (`ToKleanCatalogV2`) está en `redespliegue-contratos-v2`, sin desplegar.
- Si la tienda no es el fabricante, depende de que este haya activado la unidad y entregado el QR.
- El pasaporte queda custodiado para siempre: no hay función para sacarlo, por lo que no puede revenderse por el catálogo. La reventa es de participaciones, fuera del escrow.
- El mismo pasaporte puede tener además una edición `ProductNFT`: son registros distintos cuyas cifras no deben sumarse.

### Mejoras propuestas
- (Pendiente de despliegue) Destino del pasaporte fijado al publicar: `ToKleanCatalogV2` en `redespliegue-contratos-v2`.
- (Decisión del usuario, N2) Si una tienda puede elegir la entrega directa al comprador de una unidad ya registrada; hoy siempre va a `LivingProduct`. Opciones en el `design.md` de `redespliegue-contratos-v2`.
- (Propuesta) Reclamo ligado al pedido, o reemplazo de llave antes de la venta.
- (Propuesta) Eventos de recuperación respaldados por un gestor o verificador distinto del productor.

## NFT como producto y reclamo por QR

### Justificación
- **Problema:** saber que un producto tiene material reciclado no prueba que llegó a alguien, ni permite atribuirle ese material sin contarlo dos veces.
- **Decisión de diseño:** se acredita solo tras venta completada **y** posesión del QR del paquete, una vez por unidad, repartiendo el pasaporte entre las unidades de su única edición.
- **Hecho:** el contrato controla que no se invente masa por encima de lo consumido por lote y que un pasaporte se vincule a una sola edición.
- **Supuesto:** la mezcla declarada por el fabricante es correcta; los factores de CO2e **no están verificados**. Toda cifra de CO2e es estimada y no es compensación ni crédito de carbono.

### Actores y permisos
| Actor | Puede |
|---|---|
| Fabricante | `declareMaterials`, `authorizeMerchant` |
| Tienda aprobada (vendedora de la publicación) | `createEdition`, `setUnitKeys`, entregar QR |
| Comprador | `claim` con pedido completado y llave |
| `DEFAULT_ADMIN_ROLE` | Recompensa, fondo, factores de CO2e |
| `PAUSER_ROLE` | Pausar ediciones y reclamos |
| Cualquiera | Aportar al fondo de recompensas |

### Funcionamiento
1. (Con pasaporte) El fabricante declara lotes y gramos y, si corresponde, autoriza a la tienda.
2. La tienda publica en el catálogo y crea la edición: `createEdition(listingId, supply, uri, ideaId, passportId)`.
3. El navegador genera una llave por unidad, registra las direcciones (`setUnitKeys`) e imprime o carga en la bóveda.
4. El comprador paga por el marketplace. Antes de confirmar recepción, la interfaz le pide pegar el enlace del QR y comprueba llave, unidad, cupo y cambios de llave.
5. Con el pedido `Completed`, abre el QR, firma con la llave y envía `claim(editionId, unitIndex, orderId, signature)`.
6. Recibe 1 ERC-1155, el impacto (si hay pasaporte certificado) y la recompensa (si hay fondo).

```mermaid
flowchart LR
  B[Lotes] --> P[Pasaporte certificado]
  P --> M[declareMaterials]
  M --> E[Edición sobre publicación]
  E --> V[Venta Completed]
  V --> C[claim con QR]
  C --> N[NFT + impacto + recompensa]
```

### Datos y componentes
- **Contratos:** `src/marketplace/ProductNFT.sol` (ERC-1155, llaves, reclamo, fondo) y `ProductImpact.sol` (materiales, vínculo, CO2e, validación de pedidos). Se separan por tamaño.
- **Eventos:** `EditionCreated`, `UnitKeysSet`, `UnitClaimed`, `RewardSettled`, `FundReceived`, `FundWithdrawn`, `MaterialsDeclared`, `MerchantAuthorized`, `PassportLinked`, `ImpactCredited`, `ImpactSkipped`, `Co2eFactorUpdated`.
- **Lecturas:** `getEdition`, `units`, `claimedOfOrder`, `claimDigest`, `impactOf`, `passportImpact`, `editionOfPassport`, `checkOrder`.
- **Digest:** `keccak256(abi.encode(chainid, ProductNFT, editionId, unitIndex, claimer))`, firmado con EIP-191.
- **Backend:** sin rutas propias de NFT; indexa sus logs (`GET /v1/logs`) y publica la dirección en `GET /v1/config`.
- **Frontend** (`toklean-front/src/`): `pages/NftClaim.tsx` (`/nft/reclamar/:edition/:unit`), `components/nft/{SellerNft,QrSheet,ManufacturerPanel,ReceiptCheck,NftInfoBlock,NftShowcase,MyNfts}.tsx`, `hooks/useProductNft.ts`, `services/productNft.ts`, `lib/claimSecret.ts`, script de `index.html`.

### Reglas y restricciones
- Una edición por publicación; id de token = id de publicación; unidades numeradas desde 0.
- Publicación con pasaporte en custodia: `supply` = 1.
- Sin pasaporte: la tienda puede declarar una idea no rechazada; no hay impacto.
- Máximo 100 llaves por transacción; la interfaz genera hasta 200 por hoja.
- Reclaman solo pedidos `Completed`: no los reembolsados, disputados o `Resolved`.
- Impacto por unidad = total / `supply`, a la baja; intransferible aunque el NFT se venda.
- Recompensa por unidad = comisión x `rewardShareBps` / 10000 / `qty`. Valor actual 2500 (medido), tope 5000. Si no se paga en el reclamo, se pierde.
- Factores (g CO2e/kg, no verificados): PET 900, HDPE 700, LDPE 600, PP 700, PS 600, otro plástico 500, aluminio 6000, acero 1200, vidrio 200, papel y cartón 400, tetrapak 300, RAEE 500, textil 500; baterías, orgánico y otro 0. Tope 10000.

**Seguridad del enlace**
- La llave viaja en el fragmento `#`, que el navegador no envía al servidor; un script de `index.html` lo retira antes de cargar el resto.
- El digest a firmar se calcula en el navegador, no se toma del RPC.
- La descarga de la hoja de QR contiene las llaves privadas: debe tratarse igual que las etiquetas impresas.

### Relación con Ley REP y materiales
- La trazabilidad va de lote a pasaporte, edición y comprador. No certifica valorización ante la autoridad ni cumple metas de un productor.
- Los materiales RAEE y baterías se tratan como residuos peligrosos (D.S. 148/2003, según `src/common/Types.sol`). El factor no reemplaza su gestión autorizada.
- La cifra acreditada al comprador no descuenta las emisiones de fabricar el producto.

### Estado y límites
- **Implementado y desplegado** en Sepolia (`ProductNFT` `0x9FE7e15D250ae6f648B1A08949dFBf5562Ef69Ec`, `ProductImpact` `0xc27938A97C92D6AEf1D74A805C790554B886664D`).
- **Probado:** `test/ProductNFT.t.sol` (38 pruebas), en verde dentro de la corrida de 128. Pruebas del frontend no ejecutadas aquí.
- **No probado con wallet real** (`docs/GUIA-PROYECTO.md` §6).
- **Límites del diseño:**
  - El fabricante puede cruzar lotes propios entre productos. La comparación `MaterialsDeclared` contra `MaterialUsed` la hace solo el navegador (`hooks/useProductNft.ts`); `docs/NFT-PRODUCTO.md:158` la atribuye al backend. La cifra on-chain `impactOf` incluye lo no contrastado.
  - La tienda conoce las llaves y puede cambiarlas después de cobrar; el comprador ya no puede disputar.
  - Pedidos completados antes de crear la edición también pueden reclamar.
  - `supply` no se compara con el stock; unidades sin llave dejan compradores sin reclamo.
  - Un pasaporte vinculado a una publicación sin custodia podría venderse además por separado; la interfaz bloquea la compra en conflicto, el contrato no.
  - El vínculo del pasaporte es definitivo aunque no haya ventas.
- **Riesgos:** sin auditoría externa; no apto para mainnet. El fondo de recompensas es retirable por el administrador.

### Mejoras propuestas
- (Propuesta) Contrastar materiales en el backend y exponer el resultado por API.
- (Propuesta) Verificar los factores de CO2e con fuentes primarias antes de destacarlos.
- (Propuesta) Congelar la llave de una unidad mientras haya pedidos completados sin reclamar (requiere redespliegue).
- (Propuesta) Comparar `supply` con stock más pedidos abiertos al crear la edición.

## Bóveda del QR digital, producción declarada y reseñas de tienda

"Reseñas" es aquí la **revisión de la declaración de producción** de una publicación por un administrador o verificador. Las valoraciones 1-5 de compradores pertenecen al marketplace.

### Justificación
- **Problema 1:** imprimir y meter un QR en cada paquete no siempre es viable (servicios, envíos ya armados). La bóveda entrega la llave a la wallet que compró.
- **Problema 2:** para comparar productos hace falta saber con qué energía y materiales se hicieron.
- **Decisiones de diseño:** llaves cifradas fuera de la cadena; autorización leída de la cadena, no del índice; declaración dentro de la metadata cuyo hash queda on-chain; revisión con separación de funciones.
- **Supuesto:** la tienda declara de buena fe. Nadie comprueba automáticamente cifras ni evidencias.

### Actores y permisos
| Actor | Puede |
|---|---|
| Vendedor de la publicación | Cargar llaves; declarar producción |
| Wallet compradora | Revelar sus llaves (pedido enviado o completado) |
| `DEFAULT_ADMIN_ROLE` del registro o `VERIFIER_ROLE` de pasaportes | Registrar revisiones (no las propias) |
| Público | Estado de la bóveda y revisiones |
| Operador del Worker | Custodia `VAULT_KEY`: con ella y la base puede descifrar las llaves |

### Funcionamiento
**Bóveda**
1. La tienda registra las llaves on-chain y elige imprimir, digital o ambos.
2. Carga tandas de 10, firmando cada una (`POST /v1/vault/:editionId`).
3. El comprador pulsa "ver mi QR" y firma (`POST /v1/vault/orders/:orderId/reveal`).
4. El backend verifica comprador y estado on-chain, descarta unidades reclamadas o con llave distinta, asigna libres y libera las de pedidos que ya no las necesitan.
5. El navegador muestra el QR a petición y permite reclamar sin escanear.

**Producción y revisión**
1. La tienda completa la sección opcional al publicar o editar; se guarda en `production`.
2. La ficha la muestra como "declarada por la tienda".
3. El revisor en `/admin/certificaciones` ve alertas orientativas y decide `approved`, `needs_info` o `rejected`, atado al `metadataHash`.
4. Si la tienda edita los datos, la revisión queda obsoleta.

```mermaid
sequenceDiagram
  participant T as Tienda
  participant W as Worker y D1
  participant C as Comprador
  participant S as Cadena
  T->>S: setUnitKeys
  T->>W: llaves firmadas
  W->>S: comprueba vendedor y llaves
  C->>W: reveal firmado
  W->>S: comprueba comprador y estado
  W-->>C: llaves de sus unidades
  C->>S: claim
```

### Datos y componentes
- **Backend:** `backend/src/api/private.ts`, `src/auth.ts`, `src/vault/{crypto,store,chain}.ts`, `src/metadata/schema.ts`, `worker/d1-vault-store.ts`.
- **D1** (`worker/migrations/0003_vault_reviews.sql`): `vault_units`, `auth_nonces`, `reviews`. No se reconstruye desde la cadena.
- **Endpoints:** `POST/GET /v1/vault/:editionId`, `POST /v1/vault/orders/:orderId/reveal`, `POST/GET /v1/reviews/:listingId`, `GET /v1/reviews`. Contrato detallado en `docs/API-VAULT-REVIEWS.md`.
- **Cadena (lectura):** `Catalog.getListing`, `ProductNFT.getEdition/units/claimedOfOrder`, `Marketplace.getOrder`, `hasRole`; Multicall3.
- **Frontend** (`toklean-front/src/`): `components/nft/{VaultDelivery,VaultReveal}.tsx`, `components/trade/{ProductionFields,ProductionView}.tsx`, `pages/admin/AdminCertifications.tsx`, `services/{signedApi,production,secrets}.ts`, `hooks/{useVault,useLocalDraft}.ts`.

### Reglas y restricciones
- Firma `ToKlean-Signed`: dominio `toklean.cl`, vigencia máxima 300 s, nonce de un solo uso (se consume con firma y permiso válidos).
- Límites por hora e instancia: 120 por IP, 60 por cuenta, 2000 globales; wallets de contrato 30 por IP y 500 globales.
- Carga: 10 unidades y 16 KB por petición, todo o nada. Revisión: 8 KB y nota de 1000 caracteres.
- AES-256-GCM con dato autenticado (red, contrato, edición, unidad). Rotación con `VAULT_KEY_PREVIOUS`, sin recifrado automático.
- Filas ligadas a la dirección de `ProductNFT` (bóveda) y del catálogo (revisiones): un redespliegue las deja fuera.
- Producción: `lotUnits` 1..1e9; periodo opcional; 1-16 energías (`solar, wind, hydro, grid, diesel, gasoline, wood, other`); 0-30 materiales; proceso de 2000; 0-10 evidencias `ipfs://` o `https://` a dominio público.
- La estimación de CO2e de la energía se calcula en el navegador con `EnergyFactors` (solar, eólica e hidro usan el mismo índice renovable).
- El backend no descarga ni valida la evidencia. La nota y el revisor son públicos.
- La interfaz oculta el QR a los 60 s o al perder el foco y no guarda llaves; los borradores locales eliminan cadenas con forma de llave.

### Relación con Ley REP y materiales
- La declaración registra gramos, porcentaje reciclado y origen por material en texto libre; no usa categorías REP ni acredita valorización.
- "Declaración revisada" no es certificación, ni limpieza certificada, ni cumplimiento de la Ley 20.920. No cambia `cleanVerified`.
- El CO2e se presenta siempre como estimado.

### Estado y límites
- **En producción** según `docs/GUIA-PROYECTO.md` §6; **falta probar con wallet real** (producción, revisión, carga, revelación, reclamo) y medir la CPU del Worker al cargar 10 llaves.
- **Probado:** pruebas de backend de bóveda, API e indexador (105 en verde). Frontend no ejecutado en esta revisión.
- **Riesgos:**
  - Perder `VAULT_KEY` obliga a volver a cargar las llaves; no consta respaldo de la clave ni de D1 (pendiente en la guía).
  - Quien vio una llave la conserva aunque se reembolse o se libere la unidad: la tienda debe rotarla.
  - La llave se puede ver con el pedido `Shipped`, antes de confirmar.
  - El estado público puede quedar atrasado: solo cambia al intentar revelar.
  - Los límites en memoria no son globales.
  - La separación de funciones solo compara direcciones: un revisor con otra cuenta podría revisarse.
- **Deuda:** la revisión vive solo en la base del backend, sin rastro verificable fuera de ella.

### Mejoras propuestas
- (Propuesta) Respaldo periódico de D1 y custodia documentada de `VAULT_KEY`.
- (Propuesta) Anclar on-chain el hash de cada revisión.
- (Propuesta) Vincular materiales declarados con lotes trazados y categorías REP, distinguiendo lo verificado.
- (Propuesta) Recifrado automático al rotar la clave y límites de uso compartidos entre instancias.

## Comunidad: reglas versionadas, puntos de impacto y ranking

### Justificación
- **Hecho:** las reglas de puntaje y emisión necesitan poder cambiar sin redesplegar contratos inmutables, y cada puntaje debe poder citar con qué reglas se calculó.
- **Decisión de diseño:** las reglas son datos versionados (`RuleBook`); los puntos son intransferibles (`ImpactLedger`) y separados del REC transferible, para que la reputación no se compre.
- **Decisión de diseño:** un puntaje no lo declara el interesado: lo atesta un tercero, admite impugnación y solo luego se acredita.
- **Supuesto (no comprobado):** que existan atestadores e impugnadores independientes y motivados; hoy son cuentas de testnet operadas por el equipo.

### Actores y permisos
| Actor | Rol on-chain | Puede |
|---|---|---|
| Gobernador (hoy la cuenta admin, sin Timelock) | `GOVERNOR_ROLE` en `RuleBook` | publicar versiones |
| Atestador | `ATTESTER_ROLE` | atestar puntos de un pasaporte certificado |
| Impugnador | `CHALLENGER_ROLE` | revocar una atestación pendiente |
| Productor (fabricante del pasaporte) | ninguno | reclamar REC |
| Administrador | `DEFAULT_ADMIN_ROLE` en `ImpactLedger` | apelaciones y roles |
| Cualquiera | ninguno | finalizar, anular si procede, consultar |

Separación exigida por contrato: atestador distinto del fabricante y sin rol de impugnador; impugnador distinto del atestador y del productor. **Límite:** el contrato no ve los roles del pasaporte; si un atestador fuera además verificador podría revocar el pasaporte y anular su atestación (custodia de roles, `docs/WALLETS.md`).

### Funcionamiento
1. Un fabricante fabrica y un auditor certifica el pasaporte (`CircularProductNFT`).
2. El atestador calcula los puntos **fuera de la cadena** con el documento de la versión vigente y llama `attest(passportId, points, evidenceHash, uri)`.
3. El contrato limita: `points <= maxPointsPerKg * recycledGrams / 1000`. `recycledGrams` proviene de lotes consumidos on-chain, no de la masa declarada.
4. Se abre la ventana de impugnación (3 días en la versión 1).
5. Sin impugnación, cualquiera llama `finalize`; los puntos se suman al fabricante.
6. El productor puede llamar `claimRec(passportId, to)`. Con la emisión apagada, revierte.

```mermaid
stateDiagram-v2
    [*] --> Pending: attest
    Pending --> Revoked: challenge (dentro de la ventana)
    Pending --> Revoked: voidAttestation (sin certificación o atestador sin rol)
    Revoked --> Pending: attest (otro atestador, menos de 3 impugnaciones)
    Pending --> Final: finalize (ventana cerrada)
    Final --> [*]: claimRec (opcional, por partes)
```

### Datos y componentes
| Componente | Ruta |
|---|---|
| Reglas | `toklean-scs/src/community/RuleBook.sol` |
| Libro de impacto | `toklean-scs/src/community/ImpactLedger.sol` |
| Lectura, eventos, ranking | `toklean-scs/backend/src/community/{chain,events,service}.ts` |
| API | `toklean-scs/backend/src/api/router.ts` (`/v1/community/*`) |
| Página | `toklean-front/src/pages/Community.tsx`, `services/community.ts`, `hooks/useCommunity.ts` |
| Apelaciones | `toklean-front/src/pages/admin/AdminCommunity.tsx` |

Sepolia: `RuleBook` `0xF5Ac0c0bbc6DFbD5f64Df3A601a7982c7A72792c`, `ImpactLedger` `0xed921D5fa5B7e20Ead50EB3e172a277ADC32f1aB`.

Origen de los datos: reglas vigentes y total de puntos por cuenta se leen del contrato; historial, ranking y estado por pasaporte se reconstruyen desde el índice de logs (orientativo; manda el contrato).

### Reglas y restricciones
**Versión 1 (parámetros de ejemplo, no son factores reales):**
| Parámetro | Valor | Límite duro |
|---|---|---|
| Peso por material (16 tipos) | 1,0 uniforme | 0 a 1,0 |
| Bonos reuso / energía renovable / circularidad | +20 % / +10 % / +15 % | hasta +100 % |
| Tope de puntos por kg reciclado | 2.000 (milipuntos) | 1 a 100.000 |
| Ventana de impugnación | 3 días | 1 a 30 días |
| Época de emisión | 7 días | 1 a 90 días |
| Tasa REC por punto on-chain | 0,001 | hasta 1 |
| Presupuesto REC por época | **0** | hasta 1.000.000 |
| Tope por productor | 25 % de la ventana | 0,01 % a 100 % |

Los pesos y bonos **no los aplica ningún contrato**: son instrucciones para el cálculo del atestador. On-chain solo se usan el tope por kg, las ventanas y la emisión.

**Emisión de REC apagada (verificado el 2027-01-01 en Sepolia):** `activeVersion() = 1`, `epochRecBudget = 0` y `ImpactLedger` sin `MINTER_ROLE` en el token. Son dos cerrojos independientes. Activarla exige publicar otra versión con presupuesto y conceder el rol.

Otras reglas: 3 impugnaciones máximo por pasaporte; la ventana de emisión es fija (un productor puede cobrar su tope al final de una y al inicio de la siguiente); no hay pausa propia (el freno es presupuesto 0 o pausar el token).

### Relación con Ley REP y materiales
- La versión 1 se denomina "base Ley REP", pero sus parámetros **no codifican metas, categorías ni obligaciones legales**: el peso es igual para todos los materiales.
- Los puntos no son certificado de valorización, no acreditan metas ni sustituyen la declaración ante la autoridad.
- La documentación y la interfaz deben tratar impacto y CO2e como estimados.

### Estado y límites
- **Implementado y desplegado:** contratos, API, página, apelaciones en `/admin`, alertas como líneas `ALERT` en los registros del Worker (no notifican a nadie).
- **Sin uso real:** al 2027-01-01 hay una versión de reglas y el ranking está vacío. El ciclo atestar, impugnar, finalizar no se ejerció con datos productivos.
- **Sin interfaz:** `attest`, `challenge`, `voidAttestation`, `finalize`, `claimRec` y `publish` solo se invocan fuera de la web.
- No se restan puntos si un pasaporte se revoca después de finalizar; no hay tope por productor y época ni control de cuentas vinculadas.
- El documento de la versión 1 es un enlace de GitHub a `docs/COMUNIDAD.md` fijado a un commit (no IPFS), que debe seguir existiendo. La página permite comprobar su contenido contra `docHash`, a pedido.
- Una atestación anulada (`Voided`) aparece como `voided` ("Anulada") en la API y la web; el contrato la guarda como `Revoked`.
- El ranking excluye las cuentas de `HIDDEN_ACCOUNTS` antes de numerar; sus puntos on-chain se siguen consultando por dirección.
- Las insignias son solo visuales y sus umbrales (1 a 10.000) están en unidades on-chain: un producto de 1 kg reciclado al tope (2.000) ya alcanza la tercera.
- Historial limitado a 5.000 logs por contrato; superado, `truncated` avisa y el ranking puede quedar incompleto.

### Mejoras propuestas
- (Propuesta) Documento de reglas propio en IPFS, con fórmula y fuentes.
- (Propuesta) Pasar `GOVERNOR_ROLE` a Timelock antes de dar valor económico a los puntos.
- (Propuesta) Pantallas de atestador, impugnador y productor con subida de evidencia.
- (Propuesta) Mostrar puntos divididos por la escala del documento.
- (Propuesta) Factores por material con fuente pública antes de publicar una versión 2.

## Mapa del reciclaje

### Justificación
- **Problema:** para separar en origen hace falta saber dónde entregar cada material.
- **Hecho:** OpenStreetMap (OSM) es la única capa importada, bajo ODbL. Según `docs/FUENTES-MAPA.md` no se confirmó una fuente oficial de puntos de entrega ciudadana con licencia abierta.
- **Decisión de diseño:** importar por lotes a la base propia en vez de consultar un servicio externo en cada búsqueda.
- **Decisión de diseño:** la posición exacta del usuario no sale del dispositivo hacia ToKlean.
- **Supuesto:** que la cobertura comunitaria sea suficiente para orientar. No está medida contra la realidad en terreno.

### Actores y permisos
| Actor | Puede |
|---|---|
| Visitante (sin wallet) | ver mapa, filtrar, usar su ubicación |
| Comunidad OSM | crear y corregir puntos (fuera de ToKlean) |
| Workflow `import-osm` (entorno `production-d1`, token solo D1) | cargar lotes |
| Operador del proyecto | activar lote con variación grande, volver al lote anterior, retirar un punto (manual, con aprobación) |

### Funcionamiento
1. Lunes (o a mano, sobre `main`): descarga del extracto de Chile de Geofabrik y verificación de `.md5`.
2. `osm-filter.py` extrae los elementos de reciclaje; `import-osm.ts` sanea y genera el SQL.
3. Un segundo job, con el único secreto, aplica migraciones y carga a D1. El lote se activa solo si llegó completo y no varía más de ±40 %.
4. La API sirve puntos por celda y estadísticas.
5. `/mapa` redondea la posición a 1 decimal (unos 11 km), pide los puntos y calcula distancias localmente.

```mermaid
flowchart LR
  G[Geofabrik .pbf] --> F[osm-filter.py] --> I[import-osm.ts: saneado] --> D[(D1: map_points, map_sources)]
  D --> A[Worker /v1/map/*] --> W[/mapa y portada/]
  W -->|teselas, IP| O[OpenFreeMap]
```

### Datos y componentes
| Componente | Ruta |
|---|---|
| Importación | `toklean-scs/backend/scripts/{import-osm,import-osm-lib}.ts`, `osm-filter.py`, `requirements-osm.txt` |
| Workflow | `toklean-scs/.github/workflows/import-osm.yml`, `backend/tools/wrangler` |
| Dominio | `toklean-scs/backend/src/map/{cell,normalize,region,service,types}.ts` |
| Almacén | `backend/worker/d1-map-store.ts`, migraciones `0005`, `0006` (`0004` en desuso) |
| Página | `toklean-front/src/pages/Mapa.tsx`, `components/map/`, `services/map.ts` |
| Portada | `components/home/RecyclingMapSection.tsx`, `services/mapStats.ts` |
| Contrato de API | `toklean-scs/docs/API-MAPA.md` |

Cada punto guarda: identificador OSM, categoría, nombre, coordenadas, materiales, dirección, horario, operador, sitio web, teléfono y enlace a OSM.

**Medición en producción (2027-01-01, `/v1/map/stats`):** 1.028 puntos (126 puntos limpios, 665 contenedores, 79 acopio, 6 industria, 152 otros); datos del 2026-12-30. Es una foto, no una meta.

### Reglas y restricciones
| Regla | Valor |
|---|---|
| Región servida | Chile continental (aprox.) e islas; fuera, 422 |
| Celda | 0,2°, más 0,2° de margen |
| Respuesta | máximo 500 puntos y 1 MB; primero los no contenedores |
| Dato antiguo (`stale`) | más de 45 días |
| Caché | 30 celdas, 10 min; estadísticas 1 h en HTTP |
| Lecturas a D1 | 20 por IP y 200 totales por hora, por instancia |
| Lote | 100 a 10.000 puntos; variación máxima ±40 % |
| Privacidad | se descartan textos con correo o celular chileno y operadores no reconocidos como organización |

- La atribución ODbL se muestra junto a los datos y las cifras (obligación de licencia).
- Los textos de terceros se sanean en el backend y se vuelven a validar en el cliente.
- La coordenada redondeada viaja en la query, visible para la infraestructura de Cloudflare.
- El nombre de un lugar podría contener el de una persona.

### Relación con Ley REP y materiales
- Los materiales mostrados son etiquetas `recycling:*` de OSM, **no categorías REP**.
- La taxonomía REP (`meta_vigente`, etc.) y los textos de `docs/REP-MATERIALES.md` **no están implementados** en la interfaz ni en la API.
- Que un punto reciba un material no prueba que pertenezca a un sistema de gestión, esté autorizado o cumpla la ley.
- Sin dato de materiales no significa que no reciba; al filtrar por material esos puntos desaparecen (la página lo advierte).

### Estado y límites
- **Implementado y en producción:** importación, API, página y sección de portada.
- **No verificado:** regularidad de las ejecuciones semanales en el tiempo; exactitud de los puntos en terreno.
- No hay puntos verificados por ToKlean, ni vínculo con lotes o pagos, ni reporte de errores dentro de la app (se corrige en OSM).
- "Cómo llegar" abre OSM solo con el destino; la distancia es en línea recta.
- Las claves `oil`, `cartons` y `low_energy_bulbs` no tienen rótulo traducido.
- Con la importación caída se siguen sirviendo datos antiguos marcados como tales.

### Mejoras propuestas
- (Propuesta) Aplicar la tabla material a categoría REP con fecha de revisión y texto "no acredita cumplimiento".
- (Propuesta) Pedir al MMA la base de puntos limpios con permiso de reutilización; sumar RETC (CC BY) como capa aparte "industria/acopio", sin personas naturales.
- (Propuesta) Fecha por punto y aviso "reportar en OSM" más visible.
- (Propuesta) Alerta si la importación lleva más de dos semanas sin activar un lote.

## Administración y roles

### Justificación
- **Hecho:** un `setFactor` se firmó en un explorador contra la dirección equivocada (`toklean-front/docs/ADMIN-PANEL.md`).
- **Decisión de diseño:** panel con destinos fijos, simulación y revisión explícita antes de firmar.
- **Decisión de diseño:** la autorización vive en los contratos; el panel solo guía. Ocultar un botón no es seguridad.
- **Supuesto:** cada rol tiene un responsable humano identificado. En testnet varias cuentas las opera el equipo.

### Actores y permisos
| Rol | Contratos | Función principal | Cuenta en Sepolia según `docs/WALLETS.md` |
|---|---|---|---|
| `DEFAULT_ADMIN_ROLE` | todos | roles, parámetros críticos | admin |
| `PAUSER_ROLE` | NFT, token, staking, catálogo, `ProductNFT` | pausar y reanudar | admin |
| `PARAMETERS_ROLE` | marketplace, catálogo, staking | comisión, plazos, medios de pago, APR | admin |
| `MERCHANT_ADMIN_ROLE` | registro de comercios | aprobar y suspender | comité |
| `ARBITER_ROLE` | marketplace | resolver disputas | árbitro |
| `COMPLIANCE_ROLE`, `GUARDIAN_ROLE` | gobernanza | aprobar cumplimiento, cancelar, pausa de emergencia | comité, admin |
| `GOVERNOR_ROLE` | `RuleBook` | publicar reglas | admin |
| `ATTESTER_ROLE`, `CHALLENGER_ROLE` | `ImpactLedger` | puntos de impacto | atestadores, impugnador |
| `MANUFACTURER`, `VERIFIER`, `COLLECTOR`, `COLLECTION_CENTER`, `RECYCLER`, `HAZARDOUS_HANDLER`, `CONSUMER`, `ORGANIZER` | NFT de impacto | cadena del reciclaje | cuentas operativas |

Verificado on-chain el 2027-01-01: los dos atestadores, el impugnador, `DEFAULT_ADMIN_ROLE` de `ImpactLedger` y `GOVERNOR_ROLE` de `RuleBook` (admin). El resto de la columna es documental.

### Funcionamiento
1. La wallet se conecta; el panel consulta `hasRole` por contrato y rol.
2. Se muestran las secciones con al menos una acción permitida.
3. El usuario completa el formulario; se validan los argumentos.
4. Se simula, se estima gas y se presenta la revisión completa.
5. Si la acción es sensible, se escribe la palabra de confirmación.
6. Se vuelve a simular y se firma con la wallet del usuario.
7. Se espera el recibo, se releen los valores y, en el marketplace, se pide reindexar.

```mermaid
sequenceDiagram
  participant U as Admin
  participant P as Panel
  participant C as Contrato
  U->>P: formulario
  P->>C: hasRole, simulate, estimateGas
  P->>U: revisión (destino, calldata, gas)
  U->>P: palabra de confirmación
  P->>C: simulate y transacción (gas +25 %)
  C-->>P: recibo
  P->>C: lectura de verificación
```

| Ruta | Contenido |
|---|---|
| `/admin` | cuenta, red, roles propios |
| `/admin/factores` | factores de energía |
| `/admin/comercios` | colas de comercios |
| `/admin/roles` | conceder, revocar, renunciar |
| `/admin/pausas` | 9 contratos pausables (incluido `ProductNFT`) y pausa de gobernanza |
| `/admin/comunidad` | `resetChallenges`, `pardon` |
| `/admin/parametros` | comisiones, plazos, tesorería, tokens, faucet, disputas; recompensa y fondo de `ProductNFT`; factores de CO2e estimado de `ProductImpact` |
| `/admin/certificaciones` | revisión de declaraciones (firma, sin transacción) |

### Datos y componentes
- Catálogo de acciones, validación y palabras: `toklean-front/src/services/admin.ts`.
- Simulación, firma y relectura: `services/adminTx.ts`, `hooks/useAdmin.ts`.
- Interfaz: `pages/admin/`, `components/admin/{ActionForm,AdminGuard,AdminFooterLink}.tsx`.
- Destinos: `src/config/deployments/11155111.json`; cuentas conocidas: `src/config/knownAccounts.json`.
- Revisiones: `toklean-scs/backend/src/api/private.ts`, `src/vault/chain.ts` (`isReviewer`).

### Reglas y restricciones
- Límites del panel: factor 0 a 5.000; comisión 0 a 1.000 bps; POR y APR 0 a 5.000 bps; envío 1 a 30 días, confirmación 3 a 60, resolución 7 a 90; faucet hasta 1.000 TKLN; `mint` hasta 1.000 millones; tope de suministro hasta 10.000 millones (los topes de faucet y montos son solo de interfaz).
- Red única Sepolia; destinos nunca editables; sin llamadas arbitrarias.
- No se puede quitar el último administrador conocido (control de interfaz: una llamada directa no lo impide).
- Revisiones: firma de un solo uso con vida máxima de 5 minutos; nadie revisa su propia publicación; la nota obligatoria para rechazar o pedir datos la exige la interfaz.
- Acciones administrativas y sus eventos son públicos en la cadena.

### Relación con Ley REP y materiales
- `HAZARDOUS_HANDLER_ROLE` restringe quién recibe RAEE y baterías antes de procesarse. El rol representa una autorización sanitaria (D.S. 148/2003), pero **el sistema no la verifica**: la concede el administrador.
- `MERCHANT_ADMIN`, `VERIFIER` y el revisor de declaraciones son controles del protocolo, no una certificación ante la autoridad.

### Estado y límites
- **Implementado:** panel por roles y controles previos a la firma, también para `ProductNFT` y `ProductImpact`. Las firmas reales de esas acciones no se han probado.
- **Fuera del panel:** `RuleBook.publish`, `attest`, `challenge`, certificación y verificación con evidencia, `cancel` de gobernanza, `setCriteria` y `mintBatch`.
- El listado de titulares solo consulta cuentas conocidas; el mapa cuenta a rol viaja en el bundle (aceptable solo en testnet).
- Custodia en EOA, sin multisig ni Timelock: concentración de poder en la cuenta admin.
- Sin CSP.

### Mejoras propuestas
- (Propuesta) Safe y Timelock antes de cualquier entorno con valor.
- (Propuesta) Indexar `RoleGranted` y `RoleRevoked` de todos los contratos y mostrar titulares reales.
- (Propuesta) Registrar la evidencia de autorización sanitaria al conceder roles de gestor.

## Plataforma web: wallet, idiomas, dominio, indexador, API y archivos

### Justificación
- **Problema:** las funciones de ToKlean comparten conexión de wallet, lectura rápida de la cadena, textos bilingües y almacenamiento de archivos.
- **Hecho:** los RPC públicos podan historial y limitan `getLogs` a 10 direcciones; el navegador no puede reconstruirlo solo.
- **Hecho:** Reown solo admite `https://toklean.cl`, por eso `www` redirige.
- **Decisión de diseño:** la cadena es la fuente de verdad; el Worker es un índice reconstruible.
- **Supuesto:** el plan gratuito de Cloudflare y el RPC público bastan para el volumen actual.

### Actores y permisos
| Actor | Acceso |
|---|---|
| Visitante | lectura de toda la API pública |
| Wallet conectada | firma transacciones; sube evidencias y perfiles |
| Comercio aprobado | sube metadata de publicaciones |
| Cron del Worker | indexa |
| Operador | variables y secretos del Worker y Pages |

### Funcionamiento
1. La SPA (Cloudflare Pages) carga; AppKit se precarga en reposo.
2. Lecturas: API del Worker y, para lo reciente, la cadena.
3. Escrituras: el usuario firma en su wallet; el cliente puede pedir `POST /v1/sync`.
4. Cada minuto el cron indexa el marketplace y los logs, y descarga metadata pendiente.
5. Los archivos se fijan en IPFS (Pinata) y su referencia o hash va on-chain.

```mermaid
flowchart LR
  U[Navegador] -->|lee| API[Worker /v1]
  U -->|firma tx| C[(Contratos Sepolia)]
  U -->|lee reciente| C
  CRON[Cron 1 min] -->|getLogs, reads| C
  CRON --> D[(D1)] --> API
  U -->|/v1/media, /v1/metadata| API --> IPFS[Pinata]
  U -->|/api/ipfs/upload| PF[Pages Function] --> IPFS
```

### Datos y componentes
| Componente | Ruta |
|---|---|
| Wallet | `toklean-front/src/config/{appkit,chains,wallet}.ts`, `hooks/useWalletModal.ts` |
| Idiomas | `src/i18n.ts`, `lib/languages.ts`, `locales/` (base, admin, map, nft, trade) |
| Redirección y cabeceras | `functions/_middleware.ts`, `public/_headers`, `public/_redirects` |
| Indexador | `toklean-scs/backend/src/indexer/`, `backend/worker/{index,d1-snapshot}.ts` |
| Logs | `backend/src/logs/`, `worker/d1-log-store.ts`, `front: services/logsApi.ts` |
| API | `backend/src/api/{router,http,upload,query,dto}.ts`, `src/auth.ts` |
| Metadata e IPFS | `backend/src/metadata/`, `front: services/ipfs.ts`, `lib/ipfsAuth.ts`, `functions/_lib/upload.ts` |

**Rutas principales:** `/health`, `/v1/config`, `/v1/listings`, `/v1/merchants`, `/v1/orders`, `/v1/accounts/:addr`, `/v1/stats`, `/v1/logs`, `/v1/sync`, `/v1/media`, `/v1/metadata`, `/v1/community/*`, `/v1/map/*`, `/v1/vault/*`, `/v1/reviews`.

### Reglas y restricciones
| Regla | Valor |
|---|---|
| Confirmaciones | 2 bloques |
| Marketplace | tramos de 2.000 bloques, 5 por corrida, 8 descargas de metadata |
| Logs | 11 contratos, consultas de hasta 10 direcciones, `limit` 1 a 5.000 |
| Imagen | PNG, JPEG, WebP; 2 MB (SVG prohibido) |
| Metadata | 32 KB al subir; 64 KB al descargar; sin redirecciones |
| Evidencia | 7 tipos, 10 MB por defecto |
| Firma de subida (Worker) | SHA-256 y tipo, tolerancia 5 min |
| Autorización de evidencia | hasta 1 h, reutilizable |
| Cupo de subidas (Worker), por hora e instancia | 60 por cuenta, 180 por red, 180 rechazos por red, 1.200 en total |
| Cupo de evidencias (Pages), por hora e instancia | 60 por cuenta, 300 por red, 120 rechazos por red, 1.000 en total |

- Errores: `{error:{code,message}}`; CORS limitado a `toklean.cl`, `www` y `toklean-front.pages.dev`.
- El hash on-chain de metadata es el **keccak256 de la URI**; la integridad del contenido la aporta el CID de IPFS. En evidencias, el hash registrado es el del documento.
- Idioma: el guardado, si no el del navegador, si no español; paridad es/en cubierta por pruebas.
- Cabeceras: `nosniff`, `X-Frame-Options: DENY`, `Referrer-Policy`, `Permissions-Policy`, HSTS.

### Relación con Ley REP y materiales
- La plataforma no clasifica materiales: aporta trazabilidad pública y evidencias con hash que otras funciones usan.
- Una evidencia en IPFS prueba que un archivo existía con ese contenido, **no** que lo que muestra sea cierto (riesgo de evidencia reutilizada o falsa).
- Lo publicado en IPFS es público y difícil de retirar: no subir datos personales.

### Estado y límites
- **Implementado y en producción** en Sepolia; redirección `www` comprobada el 2027-01-01.
- `/health` es por instancia: una que solo atiende peticiones informa `head: 0` y `ready: false` aunque el índice avance.
- El índice de logs es de solo avance: añadir un contrato exige rebobinar el cursor; no corrige reorganizaciones más profundas que 2 bloques.
- Si un contrato supera 5.000 logs, el cliente vuelve a la cadena, donde el historial puede estar podado.
- `POST /v1/sync` no exige autenticación ni límite (las llamadas concurrentes se agrupan).
- Los límites de subida cuentan en memoria y por instancia: reducen el abuso, no fijan un total global. Falta una regla de límite en Cloudflare, que configura el usuario.
- Los errores propios, de la API y de subida se muestran en español o inglés según su código; los de la wallet y las bibliotecas se muestran como llegan.
- La insignia de red muestra la red configurada, no la de la wallet.

### Mejoras propuestas
- (Propuesta) Paginación por bloque en `/v1/logs`.
- (Propuesta) Salud calculada desde el índice persistido y alerta de atraso.
- (Propuesta) Añadir CSP en modo informe.

## Backlog propuesto (priorizado)

Hallazgos de la documentación del 2027-01-01 y su estado tras la publicación de ese día. **Resuelto:** corregido y publicado. **Mitigado:** la web avisa o lo impide, pero el contrato desplegado no cambia hasta desplegar `redespliegue-contratos-v2`, que requiere otra aprobación. Ningún flujo nuevo se ha probado todavía con wallet real.

| N.º | Prioridad | Qué | Estado | Dónde |
|---|---|---|---|---|
| B1 | Alta | Pasaporte vendido sin unidad viva registrada | Mitigado | `entrega-producto-vivo`; contrato en V2 |
| B2 | Alta | Textos que decían que el pasaporte viaja al comprador | Resuelto | `entrega-producto-vivo` |
| B3 | Alta | Exigencia de comité según la categoría declarada | Mitigado | `integridad-evidencias-gobernanza`; contrato en V2 |
| B4 | Alta | `/admin` sin `ProductNFT` ni `ProductImpact` | Resuelto | `admin-y-ranking` |
| B5 | Media | Contador de material reciclado con lotes sin procesar o rechazados | Resuelto | `integridad-evidencias-gobernanza` |
| B6 | Media | Evidencia repetida en árboles, lotes y limpiezas | Mitigado en árboles y lotes (aviso); las limpiezas no tienen pantalla | `integridad-evidencias-gobernanza`; contrato en V2 |
| B7 | Media | Hash de idea no reproducible | Resuelto | `integridad-evidencias-gobernanza` |
| B8 | Media | Contenido de IPFS sin comparar con el hash on-chain | Resuelto | `integridad-evidencias-gobernanza` |
| B9 | Media | Cuentas ocultas en el ranking y estado de atestación anulada | Resuelto | `admin-y-ranking` |
| B10 | Media | La edición de una publicación perdía datos | Resuelto, salvo P1 | `marketplace-edicion-idioma` |
| B11 | Media | Documento de reglas sin comprobar y estado de despliegue desactualizado en `docs/` | Resuelto | `integridad-evidencias-gobernanza` |
| B12 | Baja | Stock tras editar; retiro en POR; `banner` sin validar | POR y `banner`, resueltos; stock, mitigado | `marketplace-edicion-idioma`; contrato en V2 |
| B13 | Baja | Errores solo en español | Resuelto | `marketplace-edicion-idioma` |
| B14 | Operativa | Sin `VERIFIER_ROLE` en árboles, ideas y limpiezas, ni `ORGANIZER_ROLE` | Pendiente: cuatro firmas del admin | `docs/WALLETS.md` |

El punto reservado sobre las rutas de subida quedó atendido con los límites de `endurecer-subidas`; lo complementa P2.

### Pendientes abiertos

| N.º | Qué | Responsable |
|---|---|---|
| P1 | Editar una publicación puede perder imágenes adicionales que la API filtró por su origen, sin aviso | backend, frontend |
| P2 | Regla de límite de peticiones en Cloudflare para las rutas de subida | usuario, `deploys` |
| P3 | Decisión N2: permitir o no la entrega directa al comprador de una unidad ya registrada | usuario |
| P4 | Aprobar y planificar el despliegue de `redespliegue-contratos-v2`, incluido el cierre de la V1 | usuario, `deploys`, `wallets` |
| P5 | Prueba con wallet real de los flujos publicados y de una subida normal en cada ruta | usuario, `qa` |
