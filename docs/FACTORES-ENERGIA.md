# Factores de emisión de energía (`EnergyFactors`): revisión y propuesta

Consulta de fuentes: 2026-12-15. Autor: agente `cumplimiento`. **No es asesoría legal ni técnica certificada.**
Estado: **propuesta para revisión humana**; el contrato no se modificó ni se desplegó nada.

## 1. Hecho: qué hay hoy

`src/product/EnergyFactors.sol` guarda `uint32[6] factors` (gCO2e por kWh), indexado por `EnergyType`:

| Índice | Tipo | Valor actual |
|---|---|---|
| 0 | Renewable | 30 |
| 1 | Grid | 480 |
| 2 | Diesel | 850 |
| 3 | Gasoline | 1000 |
| 4 | Wood | 400 |
| 5 | Other | 800 |

- Cambio: `setFactor(EnergyType kind, uint32 gramsPerKWh)`, sólo `DEFAULT_ADMIN_ROLE`, tope `MAX_FACTOR = 5000`.
- **No hay versionado**: el único rastro es el evento `FactorUpdated(kind, gramsPerKWh)`. No guarda año, fuente ni versión.
- `CircularProductNFT` lo usa vía `energyFactors.totals(energy)` al fabricar; las emisiones quedan guardadas en el
  producto, así que cambiar un factor **no altera productos ya fabricados** (pero sí hace incomparables los de antes y
  los de después). Por eso conviene registrar fuera de la cadena (este documento) qué valores regían en cada fecha.
- El contrato `EnergyFactors` de Sepolia es de pruebas; la rama v2 aún no está desplegada. Si se despliega en mainnet,
  el constructor puede fijar los valores iniciales ya corregidos (opción más limpia: nacen con fuente documentada).

## 2. Qué pude y qué no pude verificar

Sólo tuve búsqueda web (resúmenes), **sin abrir los PDF oficiales**. Por tanto:
- Verificado en resumen de buscador citando fuente oficial: factores SEN 2021-2023 (HuellaChile), diésel 2,71 tCO2e/m3
  (HuellaChile), existencia de la metodología de factor residual.
- **No verificado contra el documento original**: factor SEN 2024 (0,2021, sólo aparece en un informe de consultoría),
  medianas IPCC AR5 (confirmadas vía fuentes secundarias, no la tabla A.III.2 directa), factores de bencina y leña de
  HuellaChile, valores IEA/Ember.
Todo lo marcado "pendiente" debe confirmarlo un humano abriendo la fuente primaria antes de ejecutar `setFactor`.

## 3. Tabla propuesta

| Tipo | Actual | Propuesto | Base | Confianza |
|---|---|---|---|---|
| Renewable | 30 | **40** | Ciclo de vida IPCC AR5 WGIII Anexo III, mediana: eólica 11, hidráulica 24, CSP 27, geotérmica 38, FV techo 41, FV utility 48. 40 cubre el caso más probable para un fabricante (FV propia) sin subestimar. | Media |
| Grid | 480 | **200** (SEN Chile 2024: 202) | Factor del Sistema Eléctrico Nacional, Comisión Nacional de Energía / Energía Abierta: 2021 390,7; 2022 300,6; 2023 242,1; 2024 202,1 g/kWh. | Media-baja: 2024 pendiente de verificar |
| Diesel | 850 | **800** (rango 770-900) | HuellaChile: 2,71 tCO2e/m3 diésel estacionario; PCI IPCC 2006 ~36 MJ/L (10 kWh/L) da ~270 g/kWh de combustible; con grupo electrógeno de 30-35 % de eficiencia, 770-900 g/kWh eléctrico. | Media (la eficiencia es supuesto) |
| Gasoline | 1000 | **1000** (rango 1000-1250) | IPCC 2006: 69,3 kgCO2/GJ = 249 g/kWh de combustible; grupo a bencina típico 20-25 % de eficiencia. No cambia. | Media-baja (la eficiencia es supuesto) |
| Wood | 400 | **400** (con advertencia) | IPCC 2006: 112 kgCO2/GJ = ~403 g/kWh térmico, **incluye carbono biogénico**. Es energía térmica, no eléctrica; si la leña genera electricidad el factor sería mucho mayor. | Baja |
| Other | 800 | **800** | Prudente, cercano al carbón pulverizado (IPCC AR5 mediana 820). Valor de salvaguarda, no un dato. | Convención |

Referencias de contexto (no usadas como factor): gas ciclo combinado 490, carbón PC 820, nuclear 12 (IPCC AR5).

### Cambios netos
- **Grid 480 -> 200** es el cambio importante: el 480 era promedio mundial y sobrestimaba la red chilena ~2,4 veces. Efecto:
  los productos hechos con red quedan "más limpios" en el papel; es un resultado real de la matriz chilena, pero ver riesgos.
- Renewable 30 -> 40: pequeño aumento prudente. Diesel 850 -> 800: opcional (dentro del rango; puede dejarse en 850).
- Los demás no cambian: están dentro de los rangos de las fuentes.

## 4. Fuentes (consultadas 2026-12-15)

- Factor SEN HuellaChile (2021 = 0,3907; 2022 = 0,3006; 2023 = 0,2421 kgCO2e/kWh, fuente Energía Abierta):
  https://huellachile.mma.gob.cl/wp-content/uploads/2024/11/HuellaChile-DCC-Factores-de-emision-nivel-basico_v3.pdf
- Factor SEN 2024 = 0,2021 kgCO2e/kWh (informe de consultoría CINC 2025, que cita a la CNE/Energía Abierta; **secundaria**):
  https://huellachile.mma.gob.cl/wp-content/uploads/2025/10/250909-Informe-CINC-Factores-de-emision.pdf
- Ministerio de Energía, indicador oficial del factor del SEN (kgCO2eq/MWh):
  https://energia.gob.cl/indicadores-ambientales-factor-de-emisiones-gei-del-sistema-electrico-nacional
- Factor residual y contratos de energía renovable (ejemplo 0,4328 tCO2/MWh, año no confirmado):
  https://huellachile.mma.gob.cl/wp-content/uploads/2025/04/HuellaChile-Contratos-de-energia-renovable-y-emisiones-por-energia-importada-01092023.pdf
- Actualización de factores HuellaChile 2024: https://huellachile.mma.gob.cl/actualizacion-de-factores-de-emision-organizaciones-y-eventos-2024/
- HuellaChile, diésel estacionario 2,71 tCO2e/m3 (versión jun. 2024; v3 nov. 2024 sin confirmar):
  https://huellachile.mma.gob.cl/wp-content/uploads/2024/07/HuellaChile-DCC-Factores-de-emision-nivel-basico_0624.pdf
- IPCC AR5 WGIII, Anexo III (tabla A.III.2, emisiones de ciclo de vida, 2014):
  https://www.ipcc.ch/site/assets/uploads/2018/02/ipcc_wg3_ar5_annex-iii.pdf
- IPCC 2006 Guidelines vol. 2 cap. 2 (factores de combustión estacionaria; citados de memoria del código, no reabiertos hoy):
  https://www.ipcc-nggip.iges.or.jp/public/2006gl/vol2.html
- IEA, metodología de factores de emisión 2026 (contexto, no usado): https://www.iea.org/files/058ea33e-be8e-4ba8-8984-596440792e64/IEA_Methodology_Emission_Factors_2026.pdf

AR6 WGIII: no logré obtener sus cifras de ciclo de vida por tecnología en esta consulta; AR5 sigue siendo la referencia más citada.

## 5. Incertidumbres

- **Alcance incoherente**: el factor SEN es de **emisiones operacionales** de generación (sin ciclo de vida ni pérdidas de
  red); `Renewable` es **ciclo de vida**. Comparar ambos mezcla criterios y favorece a la red. Aceptable como estimación,
  pero debe rotularse. Alternativa más coherente: sumar ~10-20 g/kWh de aguas arriba/infraestructura (no verificado).
- **Año**: el SEN cambia cada año (390 -> 202 en tres años). El valor envejece; hace falta revisión anual.
- **Renewable** agrupa tecnologías con rangos amplios (hidráulica 1-2200 en AR5, por embalses; FV 18-180). Las medianas de
  2014 pueden sobrestimar la FV actual.
- **Generadores**: la eficiencia (30 % diésel, 25 % bencina) es supuesto del equipo; la real varía con la carga.
- **Leña**: el tratamiento del carbono biogénico es una decisión metodológica; HuellaChile/IPCC suelen reportarlo aparte.
- Las cifras son "g CO2e por kWh finales consumidos"; no incluyen el CO2e de materiales, transporte ni el producto en sí.

## 6. Riesgos de greenwashing y requisitos de comunicación

1. Rotular siempre "**estimación**" con método, fuente y año. Nunca mostrar "X g de CO2 evitado" como medición.
2. `maxCo2eGramsPerKg` y el sello de "producto limpio" dependen de estos factores: bajar Grid de 480 a 200 hace que
   más productos califiquen sin cambiar nada físico. Revisar que los umbrales siguen siendo exigentes y que el auditor
   independiente conozca el factor vigente. "Limpio" significa sólo lo que verifica el contrato (criterios + firma de auditor).
3. `Renewable` debe significar generación **propia o contratada con evidencia**; "energía de la red" con un certificado de
   compra no se declara `Renewable` sin respaldo (HuellaChile exige factor residual en esos casos: ~0,43 tCO2/MWh en su ejemplo,
   mayor que el promedio). Riesgo de doble conteo.
4. Cambiar factores no reescribe productos ya fabricados: no comparar emisiones de productos de épocas con factores distintos.
5. No prometer reducciones ni ahorro financiero ligado al TKLN en base a estos números.

## 7. Qué debe revisar un humano antes de ejecutar

- Abrir los PDF/páginas de la sección 4 y confirmar: SEN 2024 (202,1 g/kWh), medianas AR5 y factores de bencina/leña.
- Decidir con criterio técnico (ingeniero ambiental o consultor de huella de carbono) el alcance (operacional vs ciclo de vida) y la
  política de actualización anual.
- Abogado: leyenda de "estimación", uso de "limpio" y relación con normativa de afirmaciones ambientales (validar con abogado).
- Agente `contratos`: si se despliega la v2 en mainnet, fijar los valores ya corregidos en el constructor o en un paso de setup
  y considerar guardar un `version`/hash de fuentes (cambio de contrato; no hecho aquí).

## 8. Llamada on-chain necesaria (requiere aprobación del admin; **no ejecutada**)

Sólo si el humano valida la tabla. Cuenta con `DEFAULT_ADMIN_ROLE` (multisig según `docs/WALLETS.md`). `EnergyType`: 0 Renewable, 1 Grid, 2 Diesel.

```
EnergyFactors.setFactor(0, 40)    // Renewable 30 -> 40
EnergyFactors.setFactor(1, 200)   // Grid 480 -> 200
EnergyFactors.setFactor(2, 800)   // Diesel 850 -> 800 (opcional)
```

Ejemplo `cast` (dirección del contrato desde `deployments/<chainId>.json`, hoy sin desplegar en esta rama):
`cast send <EnergyFactors> "setFactor(uint8,uint32)" 1 200 --rpc-url <rpc> --account <admin>` por cada llamada.
En testnet puede hacerse directo; en mainnet pasa por multisig y aprobación humana explícita. Tras ejecutar, anotar fecha,
valores, fuentes y hash de la transacción aquí y en `CONTEXT.md`.

---

## Verificación contra fuentes primarias (2026-12-15)

**Confirmado — IPCC AR5 WGIII, Annex III, Tabla A.III.2** (PDF oficial `ipcc.ch/site/assets/uploads/2018/02/ipcc_wg3_ar5_annex-iii.pdf`, leído directamente). Emisiones de ciclo de vida, gCO2eq/kWh, mín / **mediana** / máx:

| Tecnología | Mín / **Mediana** / Máx |
|---|---|
| Carbón (PC) | 740 / **820** / 910 |
| Gas ciclo combinado | 410 / **490** / 650 |
| Biomasa dedicada | 130 / **230** / 420 |
| Geotermia | 6,0 / **38** / 79 |
| Hidráulica | 1,0 / **24** / 2200 |
| Nuclear | 3,7 / **12** / 110 |
| Solar FV techo | 26 / **41** / 60 |
| Solar FV utility | 18 / **48** / 180 |
| Eólica onshore | 7,0 / **11** / 56 |
| Eólica offshore | 8,0 / **12** / 35 |

Consecuencia: `Renewable` = 40 queda dentro del rango de FV/geotermia/hidráulica, pero depende de la mezcla (eólica ~11, FV ~41–48).

**Hallazgo nuevo — SEN Chile.** Energía Abierta (CNE/Ministerio de Energía) indica que la metodología del factor cambió con la **Res. Ex. 61/2026**: los valores desde enero de 2026 pueden presentar **discontinuidad** con la serie histórica. Por eso 202,1 g/kWh (2024) no debe usarse sin revisar la serie actual y la resolución. Los datos están en `apidocs.cne.cl` (host bloqueado en la sesión): **sin confirmar**.

**Sin confirmar:** serie SEN 2021–2026 y valor vigente; factores de diésel, gasolina y leña de HuellaChile (no localizados en la página principal).
**Acción humana:** abrir `https://energiaabierta.cl/visualizaciones/factor-de-emision-sic-sing/` y la Res. Ex. 61/2026 y anotar el valor vigente y su alcance (¿operacional?, ¿residual?).

### Dato aportado por el admin (2026-12-15)
SEN, **agosto 2026: 0,13 tCO2e/MWh = 130 gCO2e/kWh** (Energía Abierta, metodología Res. Ex. 61/2026). Es un valor **mensual**, no un promedio anual; la serie 2021–2024 (390,7 → 202,1) fue calculada con la metodología anterior. Pendiente: confirmar el promedio anual 2025–2026 y si el factor es operacional o residual.

### Serie mensual SEN ene-2025 → ago-2026 (lectura de captura del tablero oficial, aportada por el admin)
Valores leídos de un gráfico (tCO2eq/MWh, precisión ±0,005; **no** son datos descargados, confirmar con la API de la CNE):
2025: ene 0,171 · feb 0,224 · mar 0,270 · abr 0,276 · may 0,276 · jun 0,298 · jul 0,321 · ago 0,262 · sep 0,239 · oct 0,200 · nov 0,212 · dic 0,213
2026: ene 0,200 · feb 0,220 · mar 0,280 · abr 0,273 · may 0,284 · jun 0,328 · jul 0,256 · ago 0,134

- Promedio últimos 12 meses (sep-2025 → ago-2026): **≈ 0,237 tCO2eq/MWh ≈ 237 g/kWh**.
- Promedio de los 20 meses: ≈ 0,247 (coincide con el marcador del gráfico). Promedio 2025: ≈ 0,247.
- Agosto 2026 (0,134) es el mínimo de la serie y un valor atípico; no representa el año. Estacionalidad: máximos en invierno (jun-jul).
- **Propuesta para `Grid`: 240 g/kWh**, rotulado "estimación, promedio SEN 12 meses a ago-2026, metodología Res. Ex. 61/2026", con revisión anual. El 200 propuesto antes (SEN 2024, metodología anterior) subestimaba el valor actual.

---

## Impacto en umbrales y llamada a firmar

Autor: agente `contratos`, 2026-12-15. Sólo análisis y preparación: **no se firmó ni envió ninguna transacción** ni se
cambió código. Las lecturas on-chain son `eth_call`/`eth_estimateGas` contra Sepolia (RPC público), sin enviar nada.

### A. Estado verificado en Sepolia (lectura on-chain, 2026-12-15)

Corrección a la sección 8: `EnergyFactors` **sí está desplegado en Sepolia** (`deployments/11155111.json`).

- `EnergyFactors` `0xC0154EaE79bC08cC1abB8c283f0B3a9b4d7ec237`: `factors(0..5)` = 30, 480, 850, 1000, 400, 800.
- `CircularProductNFT` v2 `0x8508E342a8A8931F12DfEbE31748489d603279Ca`: `energyFactors()` apunta a la dirección de
  arriba; `criteria()` = reciclado ≥ 3000 bps, renovable ≥ 5000 bps, ≤ 2000 gCO2e/kg.
- `hasRole(DEFAULT_ADMIN_ROLE, 0x48332BEf71a2f41E7EAf4d1d57891828633A6360)` = `true` (la cuenta `admin` del despliegue).
  Su código empieza por `0xef0100…`: es una EOA con delegación EIP-7702, no un multisig. Válido para testnet; en
  mainnet el admin debe ser multisig/Timelock.

### B. Cómo usa el contrato los factores (lo que determina el impacto)

- `manufacture` llama a `energyFactors.totals(energy)` y **guarda** `co2eGrams = proceso + Σ floor(wh × factor / 1000)` y
  `renewableEnergyBps`. `certify` evalúa `meetsCleanCriteria` sobre lo **guardado**. Por tanto el cambio sólo afecta a
  productos fabricados **después** de la transacción; los ya fabricados (certificados o pendientes) no cambian.
- El criterio de renovable (≥ 50 %) **no depende de los factores** (sólo de los Wh por tipo). El único criterio afectado
  es `co2ePerKg ≤ 2000`.
- Con renovable ≥ 50 %, a lo sumo la mitad de la energía puede ser de red. Intensidad de la energía para la mezcla
  límite 50 % renovable / 50 % red: antes 0,5·30 + 0,5·480 = **255 g/kWh**; después 0,5·40 + 0,5·240 = **140 g/kWh** (−45 %).

### C. Ejemplos (calculados con la misma aritmética entera del contrato)

Umbral 2000 g/kg. "R" = renovable, "G" = red. Energía en g CO2e; intensidad en g CO2e/kg de producto.

| Caso | % renov. | Energía antes | g/kg antes | Energía después | g/kg después | ¿Cumple los 3 criterios? |
|---|---|---|---|---|---|---|
| Smoke test: 800 Wh R + 200 Wh G, proceso 300 g, 1 kg | 80 % | 120 | 420 sí | 80 | 380 sí | sí → sí (sin cambio) |
| 50R/50G, 4 kWh, proceso 1000 g, 1 kg | 50 % | 1020 | 2020 no | 560 | 1560 sí | **no → sí** |
| 50R/50G, 5 kWh, proceso 1000 g, 1 kg | 50 % | 1275 | 2275 no | 700 | 1700 sí | **no → sí** |
| 50R/50G, 8 kWh, sin proceso, 1 kg | 50 % | 2040 | 2040 no | 1120 | 1120 sí | **no → sí** |
| 50R/50G, 14 kWh, sin proceso, 1 kg | 50 % | 3570 | 3570 no | 1960 | 1960 sí | **no → sí** |
| 20R/80G, 3 kWh, proceso 1000 g, 1 kg | 20 % | 1170 | 2170 no | 600 | 1600 sí | no → no (falla renovable) |
| 100 % R, 60 kWh, sin proceso, 1 kg | 100 % | 1800 | 1800 sí | 2400 | 2400 no | **sí → no** |
| Seed "Banca": 40 kWh 60 % R, proceso 150 kg, 100 kg | 60 % | 8400 | 1584 sí | 4800 | 1548 sí | sí → sí |
| Seed "Maceta": 30 kWh 20 % R, proceso 300 kg, 100 kg | 20 % | 11700 | 3117 no | 6000 | 3060 no | no → no |
| 50R/50 diésel, 4 kWh, sin proceso, 1 kg (diésel sin cambio) | 50 % | 1760 | 1760 sí | 1780 | 1780 sí | sí → sí |

Presupuesto de energía con proceso 0 (kWh por kg de producto que caben bajo 2000 g/kg):
- Mezcla 50R/50G: antes **7,8 kWh/kg**, después **14,3 kWh/kg** (×1,82).
- 100 % renovable: antes 66,7 kWh/kg, después 50 kWh/kg (×0,75).
- En general, con proceso P g/kg el margen para energía es (2000 − P); el cambio sólo mueve cuánta energía de red cabe en él.

### D. ¿Recalibrar el umbral de 2000 g/kg?

**Recomendación: no recalibrar ahora en Sepolia; sí antes de mainnet, por otra razón.**

- El cambio de `Grid` es una corrección de medida (480 era promedio mundial; 240 ≈ SEN Chile 12 meses), no una relajación
  de política. Los productos que pasan a cumplir lo hacen porque antes se les atribuían emisiones de red ~2 veces mayores
  que las reales en Chile. Bajar el umbral para "compensar" castigaría a quien declara bien.
- No hay un valor único que conserve la exigencia anterior: el umbral es total (proceso + energía) y el cambio sólo
  afecta la parte de energía. Para mantener exactamente la misma exigencia en un producto 50R/50G con proceso P,
  el umbral debería ser P + (2000 − P) × 140/255, que depende de P.
- El problema de fondo es que **2000 g/kg no tiene fuente documentada** (`script/DeployProductV2.s.sol` sólo dice
  "≤ 2 kg CO2e por kg"). Antes de mainnet, `cumplimiento` con un especialista en huella de carbono debe fijarlo con fuente
  y, si se justifica, por categoría de material. Cambiarlo no requiere redespliegue: `setCriteria` (DEFAULT_ADMIN_ROLE).
- Si el humano prefiere no ampliar el margen de energía de red en testnet mientras tanto, la alternativa es aplicar sólo
  `Renewable = 40` y dejar `Grid` para cuando el 2000 tenga fuente. No lo recomiendo: perpetúa un factor sabidamente erróneo.

### E. ¿Abre algún hueco?

1. **Productos que pasan sólo por el cambio de factor**: sí existen (tabla C, filas "no → sí"), acotados a mezclas con
   ≥ 50 % renovable y energía de red entre ~7,8 y ~14,3 kWh/kg (o menos si hay emisiones de proceso). Es el efecto buscado
   y no un fallo de seguridad, pero hace que los productos de antes y de después **no sean comparables**. Rotular en la UI
   y en el informe "factores vigentes al fabricar" (ver F).
2. **Sin efecto retroactivo**: un producto pendiente (`Declared`) fabricado antes conserva su CO2e calculado con 480; no
   empieza a cumplir. Para aprovechar el factor nuevo tendría que fabricarse otro pasaporte, lo que exige consumir de
   nuevo material reciclado de lotes (no se duplica gratis). Riesgo bajo; el auditor debería rechazar duplicados del mismo
   objeto físico.
3. **Ventana de la transacción**: la llamada es pública en el mempool; un fabricante podría adelantar o retrasar su
   `manufacture` para caer en un lado u otro. El efecto máximo es el de la tabla C; aceptable en testnet. En mainnet,
   anunciar la fecha del cambio por adelantado y ejecutarlo vía Timelock.
4. **Renovable 30 → 40** endurece levemente: productos 100 % renovables con mucha energía (> 50 kWh/kg) dejan de cumplir.
   Efecto marginal.
5. **Supuesto heredado, no nuevo**: `Renewable` es ciclo de vida y `Grid` (SEN) es operacional; la mezcla de alcances
   favorece a la red (sección 5). Y la declaración "Renewable" sigue dependiendo de evidencia que revisa el auditor; el
   contrato no puede verificarla. El cambio de factores no agrava este punto, pero ya no hay "colchón" del 480.
6. `RuleBook` define `energyEmissionPenaltyBpsPerKg` (castigo por kg de CO2e de energía); hoy no lo consume ningún contrato,
   pero si el puntaje off-chain lo usa, los puntos de productos nuevos también cambian. Avisar a `contador`/`backend`.

### F. Trazabilidad del año y la fuente sin redesplegar

**Hecho**: el contrato no lo permite. `setFactor` sólo emite `FactorUpdated(kind, gramsPerKWh)`; no hay `docHash`,
versión ni año, y el backend hoy **no indexa** `FactorUpdated` (no aparece en `backend/src`). Las pruebas tampoco lo cubren
porque no existe. Agregarlo exige redesplegar `EnergyFactors` **y** `CircularProductNFT` (que lo guarda como `immutable`),
lo que arrastra a `LivingProduct` y `ToKleanCatalog`. No se justifica por esto.

`RuleBook.publish(docHash, uri, params)` sí guarda un `docHash`, pero publicar una versión cambia las reglas activas de la
comunidad (exige reenviar todos los `Params`): **no usarlo** para esto.

**Alternativa mínima propuesta (sin redespliegue):**
1. Publicar en IPFS (Pinata) un JSON con la tabla vigente: valores por tipo, unidad, alcance (operacional / ciclo de vida),
   fuente con URL, año o período (p. ej. "SEN sep-2025 a ago-2026, Res. Ex. 61/2026"), fecha de vigencia y autor.
2. Calcular `keccak256` del archivo y anotarlo aquí y en `CONTEXT.md` junto con el CID, la fecha y los hashes de las dos
   transacciones.
3. **Ancla on-chain opcional, gratis**: el ABI decoder de Solidity ignora calldata sobrante, así que se puede añadir el
   hash de 32 bytes al final del calldata de `setFactor`. Verificado con `eth_estimateGas` en Sepolia desde el admin:
   `setFactor(1,240)` + 32 bytes extra no revierte (32.565 gas frente a 32.052 sin sufijo). El hash queda en el `input` de
   la transacción, fechado por el bloque. Limitaciones: la UI "Write Contract" de Etherscan no lo permite (hay que usar
   `cast send` con datos crudos o el constructor de transacciones del multisig) y el indexador no lo lee; es evidencia,
   no estado.
4. Pedir a `backend` que indexe `FactorUpdated` (historial de factores por bloque) para poder mostrar "factores vigentes
   al fabricar" junto a cada pasaporte.
5. Para una futura v3 / mainnet (requiere redespliegue, no ahora): `setFactors(uint32[6], bytes32 docHash, string uri)`
   con evento `FactorsUpdated(version, factors, docHash, uri)`; o que el constructor reciba los valores ya documentados.

### G. Llamada a firmar (Sepolia; **no ejecutada**)

Precondición: que un humano valide la tabla (sección 3, con `Grid = 240`) y el punto D. Red: Sepolia (11155111).

- Contrato: `EnergyFactors` `0xC0154EaE79bC08cC1abB8c283f0B3a9b4d7ec237`
- Firmante: cuenta con `DEFAULT_ADMIN_ROLE`: `0x48332BEf71a2f41E7EAf4d1d57891828633A6360` (verificado arriba).
- Función: `setFactor(uint8 kind, uint32 gramsPerKWh)`, selector **`0xb2f54db0`** (`EnergyType` es `uint8` en el ABI).
- Valor (ETH): 0. Gas estimado (`eth_estimateGas`, 2026-12-15): 32.040 y 32.052; un límite de 50.000 sobra.

| # | Cambio | Argumentos | Calldata |
|---|---|---|---|
| 1 | Renewable 30 → 40 | `kind = 0`, `gramsPerKWh = 40` | `0xb2f54db000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000028` |
| 2 | Grid 480 → 240 | `kind = 1`, `gramsPerKWh = 240` | `0xb2f54db0000000000000000000000000000000000000000000000000000000000000000100000000000000000000000000000000000000000000000000000000000000f0` |

Diésel, bencina, leña y otro: sin cambio (no se llama).

Con `cast` (el firmante usa su propia cuenta; ninguna clave pasa por aquí):

```
cast send 0xC0154EaE79bC08cC1abB8c283f0B3a9b4d7ec237 "setFactor(uint8,uint32)" 0 40  --rpc-url <sepolia> --account <admin>
cast send 0xC0154EaE79bC08cC1abB8c283f0B3a9b4d7ec237 "setFactor(uint8,uint32)" 1 240 --rpc-url <sepolia> --account <admin>
```

ABI mínimo para Etherscan ("Add Custom ABI" / "Write as Proxy" no aplica; es contrato normal):

```json
[
  {"type":"function","name":"setFactor","stateMutability":"nonpayable",
   "inputs":[{"name":"kind","type":"uint8"},{"name":"gramsPerKWh","type":"uint32"}],"outputs":[]},
  {"type":"function","name":"factors","stateMutability":"view",
   "inputs":[{"name":"","type":"uint256"}],"outputs":[{"name":"","type":"uint32"}]},
  {"type":"event","name":"FactorUpdated","anonymous":false,
   "inputs":[{"name":"kind","type":"uint8","indexed":true},{"name":"gramsPerKWh","type":"uint32","indexed":false}]}
]
```

Comprobación después de firmar: `factors(0) = 40`, `factors(1) = 240`, dos eventos `FactorUpdated`; anotar fecha, hashes
de transacción, CID/hash de la tabla (F) en este documento y en `CONTEXT.md`. En mainnet: multisig/Timelock y aprobación
humana explícita; nada de esto la sustituye.

---

## Tabla v1 confirmada por el admin (2026-12-16)

El admin confirmó contra el tablero de Energía Abierta la serie mensual leída en la captura (promedio 12 meses ≈ 0,237 tCO2eq/MWh). Tabla final en [`docs/data/factores-energia-v1.json`](data/factores-energia-v1.json):
`Renewable` 30→**40** · `Grid` 480→**240** · el resto sin cambio.
**keccak256 del archivo:** `0xf42235f2d05250363ad5559adf0f875c1c89b482d0249553c04cb4df0dd87272` (se anota aquí y en `CONTEXT.md`; si el archivo cambia, el hash cambia).
**Firma pendiente (admin `0x4833…6360`, contrato `EnergyFactors` `0xC0154EaE79bC08cC1abB8c283f0B3a9b4d7ec237`):** `setFactor(0,40)` calldata `0xb2f54db0` + `…00` + `…28`; `setFactor(1,240)` calldata `0xb2f54db0` + `…01` + `…f0`. Tras la firma se anotan los hashes de tx aquí.
Pendiente: pin en IPFS (CID) cuando se suba por la función de subidas de toklean.cl.
