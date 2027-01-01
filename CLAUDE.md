# CLAUDE.md — cómo operar en ToKlean (toklean-scs)

Punto de entrada para cualquier agente. Es corto a propósito: dice **qué hacer** y **dónde mirar**. Idioma: español.

## Al empezar (en este orden)
1. Este archivo.
2. `docs/MAPA-PROYECTO.md`: qué archivos componen cada funcionalidad y quién la atiende.
3. La especificación de lo que vas a tocar: `openspec/specs/<capacidad>/spec.md` (y `docs/DOCUMENTO-TECNICO.md` para el porqué).
4. Solo lo que además necesite la tarea: `AGENTS.md` (arquitectura, API, configuración), `docs/GUIA-PROYECTO.md` (producción, direcciones, cuentas, secretos, pendientes), `CONTEXT.md` (historia e incidentes).
5. `git fetch` y `git status` en **ambos** repos (`toklean-scs`, `toklean-front`).

**Precedencia si se contradicen:** código y cadena > `deployments/11155111.json` > `CLAUDE.md` / `GUIA-PROYECTO.md` > `AGENTS.md` > `CONTEXT.md`. Lo medido manda sobre lo escrito.

## Explorar con graphify (antes de leer archivos a ciegas)
Instalación: `pip install "graphifyy[solidity,sql]"`. El grafo no se versiona; reconstrúyelo (local, sin enviar nada a un modelo, segundos):
```bash
graphify update .                        # crea graphify-out/graph.json y GRAPH_REPORT.md
graphify explain "ToKleanMarketplace"    # un símbolo y sus vecinos
graphify path "NftClaim" "ProductNFT"    # cómo se conectan dos piezas
# cruzar ambos repos:
graphify merge-graphs graphify-out/graph.json ../toklean-front/graphify-out/graph.json --out /tmp/merged.json
```
El grafo orienta; no sustituye leer el archivo antes de cambiarlo. Las aristas `INFERRED` se verifican.

## Qué agente hace qué (`.claude/agents/`)
| Si la tarea es… | Agente | Debe entregar |
|---|---|---|
| Cruza varias áreas | `orquestador` (planifica; delega la sesión principal) | plan con responsable y verificación |
| Definir o cambiar qué hace el sistema; Ley REP, materiales, logística | `experto-circular` | propuesta en `openspec/changes/`, documento técnico |
| Contrato Solidity | `contratos` | pruebas Foundry, `forge fmt`, tamaño/gas, ABIs |
| API, indexador, Worker, D1 | `backend` | `pnpm check`, `check:alignment`, `worker:release --dry-run` |
| Páginas, hooks, i18n, UX | `frontend` | `pnpm check`, es/en con paridad |
| Verificar / e2e | `qa` | pasos, tx, lo que **no** se pudo probar |
| Dinero, permisos, firmas, subidas, secretos | `ciberseguridad` (solo lectura, nunca el autor) | hallazgos priorizados y si hay bloqueador |
| Desplegar (contratos, Worker, Pages) | `deploys` | gas medido, orden, verificación, rollback |
| Roles, cuentas, custodia | `wallets` | `docs/WALLETS.md`; nunca claves |
| Tesorería, comisiones | `contador` | reportes reproducibles |
| Ley REP, datos, afirmaciones ambientales | `cumplimiento` | análisis; no es asesoría legal |

Flujo normal de una funcionalidad: `experto-circular` (propuesta) → aprobación del usuario → `contratos`/`backend` → `frontend` → `ciberseguridad` → `qa` → `deploys` → `experto-circular` (`openspec archive`). Cada agente parte sin contexto: dale objetivo, archivos, restricciones y cómo se verifica.

## Reglas que no se negocian
- **Nada irreversible o externo sin aprobación explícita del usuario:** despliegues, fusiones a `main`, transacciones, cambios de DNS o de datos de producción. Una aprobación no se extiende a otra cosa.
- **Secretos:** nunca en chat, código, logs ni commits. Las firmas del admin las hace el usuario con su wallet.
- **Contratos inmutables:** se agregan contratos nuevos o se redespliega con plan.
- **Rama de trabajo:** la que indique la sesión; a `main` solo por PR con chequeos en verde.
- **Gas en Sepolia:** tope 16.777.216 por transacción (≈10 KB de runtime). Mide antes.

## Trampas ya pagadas
- RPC público: poda logs de más de ~10.000 bloques y acepta **máximo 10 direcciones** por `getLogs`. Al desplegar, start block reciente.
- `wrangler deploy` sin `--keep-vars` borra variables del dashboard; usa `pnpm worker:release --keep-secrets`.
- `VAULT_KEY` cifra los QR: si se pierde, hay que volver a subirlos.
- Reown solo permite `https://toklean.cl` (por eso `www` redirige).
- La llave de un QR viaja en el fragmento `#`; nunca en query, analítica ni `localStorage`.
- Los factores de CO2e no están verificados: decir siempre "estimado", nunca "compensado".
- Las cuentas de prueba van en `HIDDEN_ACCOUNTS`; una prueba nueva no debe ensuciar las métricas.

## Comandos
```bash
OPENSPEC_TELEMETRY=0 npx -y @fission-ai/openspec@2.5.0 validate --all --strict   # especificación (Node >= 22.20)
forge build --sizes && forge test && forge fmt --check
cd backend && pnpm check && pnpm check:alignment && pnpm worker:release --dry-run
cd ../../toklean-front && pnpm install && pnpm check
```

## Al terminar
Reporta: hecho y verificado · pendiente o bloqueado · decisiones para el usuario · riesgos. Si cambiaron contratos, direcciones, cuentas o producción, actualiza `docs/GUIA-PROYECTO.md` y `docs/MAPA-PROYECTO.md`.
