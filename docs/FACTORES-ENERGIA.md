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
