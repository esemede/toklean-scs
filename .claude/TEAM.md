# Equipo de agentes de ToKlean

Once agentes de Claude Code (subagentes) con contexto común y un rol definido cada uno. Viven en `.claude/agents/` de **ambos** repositorios
(`toklean-scs` y `toklean-front`) y son idénticos: se generan desde una sola fuente (`toklean-scs/scripts/gen-agents/`, con el contexto común en `shared.md`). Si cambias uno, edita la fuente, regenera y copia el resultado a los dos repositorios.

| Agente | Qué hace | Puede escribir | Modelo |
|---|---|---|---|
| `orquestador` | Planifica, ordena dependencias entre áreas y fija criterios de "hecho" | No | opus |
| `experto-circular` | Economía circular, Ley REP, logística y materiales; especificación (`openspec/`) y documento técnico | Especificación y docs | opus |
| `wallets` | Roles on-chain, direcciones y custodia de secretos por entorno (`docs/WALLETS.md`) | Solo docs | opus |
| `contratos` | Solidity/Foundry: diseño, pruebas, tamaño y gas, ABIs | Sí | opus |
| `backend` | Indexador, API, Worker/D1, metadatos, `/v1/logs` | Sí | sonnet |
| `frontend` | React/wagmi, hooks, i18n, accesibilidad | Sí | sonnet |
| `qa` | Estrategia de pruebas, regresiones y checklist con wallet real | Sí (pruebas) | sonnet |
| `deploys` | Contratos, Worker y Pages: orden, medición de gas, verificación, rollback | Sí | sonnet |
| `ciberseguridad` | Auditoría adversarial y respuesta a incidentes | **No (solo lectura)** | opus |
| `contador` | Tesorería, comisiones, conciliación y reportes reproducibles | Sí (scripts/reportes) | sonnet |
| `cumplimiento` | Ley REP, datos personales, afirmaciones ambientales, términos | Solo docs | sonnet |

## Cómo usarlos
- **Tarea que cruza áreas** → empieza con `orquestador` para obtener el plan, y luego invoca a cada agente con su parte.
- **Tarea de un área** → llama directo al agente (por ejemplo "usa el agente `contratos` para…"). Claude Code también los elige solo por su descripción.
- Los agentes **parten sin tu conversación**: pásales objetivo, archivos, restricciones y cómo se comprobará el resultado.

## Puertas de calidad (nada pasa a un entorno sin ellas)
1. **qa** verificó el commit exacto (`forge test`, `pnpm check` en backend y frontend) y reporta lo que no pudo probar.
2. **ciberseguridad** revisó todo cambio que toque dinero, permisos, firmas, subidas o secretos (el autor no se audita a sí mismo).
3. **wallets** confirmó quién firma, con qué cuenta y qué roles se conceden y renuncian (verificado en la cadena).
4. **deploys** tiene plan con gas **medido**, orden, verificación posterior y rollback.
5. **El usuario aprobó expresamente** ese despliegue en ese entorno. Producción (mainnet) además exige auditoría externa y multisig.

## Entornos
| | Desarrollo | Producción |
|---|---|---|
| Red | Sepolia (11155111) | Mainnet por decidir (plan: Polygon 137) |
| Claves | Cuenta de despliegue dedicada, solo en la máquina del usuario | Hardware wallet + Safe multisig + Timelock |
| Aprobación | El usuario, por despliegue | El usuario + firmantes del Safe + auditoría externa |

## Orden típico de una funcionalidad (guiado por especificación)
`experto-circular` (propuesta en `openspec/changes/`) → **usuario aprueba** → `contratos` → `backend` → `frontend` → `ciberseguridad` → `qa` (cada escenario con evidencia) →
`wallets` (roles) → `deploys` (contratos → Worker → frontend) → `qa` (humo en la red) → `experto-circular` (`openspec archive` y documento técnico) → `orquestador` actualiza `CONTEXT.md`.

Los hallazgos vuelven hacia atrás: error de código → su autor; especificación ambigua o imposible → `experto-circular`. Nunca queda código y especificación en desacuerdo.

## Reglas que nunca se rompen
Sin secretos en chats/código/logs · sin edición de contratos desplegados · sin despliegue sin aprobación · sin "listo" sin evidencia ·
quien construye no se audita · cifras de gas/tamaño solo medidas.
