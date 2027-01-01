# GUIA-PROYECTO.md — Mapa maestro de ToKlean

> **Qué es:** el archivo para orientarse en todo lo desarrollado: repos, rutas, producción, contratos, wallets, dónde vive cada secreto, agentes, comandos y pendientes.
> **Estado documentado:** 2027-01-01. Si este archivo contradice a `CONTEXT.md` (2026-11-07) o a `AGENTS.md`, **manda este** en lo referido a despliegue, cuentas y estado actual; los otros dos siguen siendo la referencia de arquitectura e historia.
> **Regla de seguridad:** aquí van **direcciones públicas, IDs, rutas y *dónde* está cada secreto**. **Nunca** valores de claves privadas, frases de recuperación, JWT ni tokens: ni aquí, ni en el chat, ni en commits, ni en logs. Si necesitas un valor secreto, se lee del lugar indicado en §7.

---

## 1. Qué es ToKlean (en 10 líneas)

Economía circular en Web3: reciclaje (lotes con trazabilidad), árboles, ideas de reciclaje, **pasaportes de producto** (energía por tipo, certificación), **marketplace** sostenible (pago en TKLN/REC/POR) y una capa **comunitaria** (reglas versionadas, puntos de impacto, ranking). Red de desarrollo: **Ethereum Sepolia (11155111)**; producción por decidir (plan: Polygon). Sitio: https://toklean.cl. Idioma de trabajo: **español**. Ticker de la cripto: **TKLN** (la constante del contrato sigue llamándose `TKN`, es inmutable). Plataforma de dinero real (CLP) = plugin futuro con revisión legal/tributaria; hoy los precios en CLP son solo referencia visual.

## 2. Repositorios y rutas

| Repo | GitHub | Contenido | Rama de trabajo | Producción |
|---|---|---|---|---|
| `toklean-scs` | https://github.com/esemede/toklean-scs | Contratos Solidity (Foundry) + `backend/` (indexador, API, Worker+D1) + `script/` + `docs/` + agentes | `claude/upbeat-thompson-01mwke` | `main` (la rama por defecto de GitHub sigue siendo la de trabajo: cambiarla a `main` en *Settings → Branches*) |
| `toklean-front` | https://github.com/toklean/toklean-front | SPA React 18 + Vite + wagmi/viem + Pages Functions | `claude/upbeat-thompson-01mwke` | `main` → Cloudflare Pages |

**Rutas locales.** *Sesión de Claude Code (nube, efímera):* `/home/user/toklean-scs` y `/home/user/toklean-front`; el contenedor se borra al terminar, **lo que no está en GitHub se pierde**. *Tu equipo (Windows):* usa tus propias carpetas de clonación (no las conozco); anótalas aquí si quieres: `__________`.
Directorio temporal de la sesión (efímero): `/tmp/claude-0/s/350965126798/scratchpad/` (claves de prueba, backups, `foundry-bin/`, scripts de humo en `smoke/`).

**Mapa de carpetas clave (`toklean-scs`)**

| Ruta | Qué hay |
|---|---|
| `src/` | Contratos: `ToKleanToken`, `ToKleanStaking`, `ToKleanGovernance`, `TokenFaucet`, `CircularProductNFT` (v2), `product/EnergyFactors`, `marketplace/{ToKleanMerchantRegistry,ToKleanCatalog,ToKleanMarketplace,LivingProduct}`, `community/{RuleBook,ImpactLedger}`, y los 4 NFT antiguos reutilizados |
| `test/` | Suite Foundry (≈285 tests; incluye auditorías de RuleBook/ImpactLedger) |
| `script/`, `scripts/` | Scripts de despliegue y `scripts/gen-agents/` (generador de agentes) |
| `backend/` | TypeScript: `src/indexer`, `src/api`, `src/community`, `src/metadata`, `src/logs`, `worker/` (Cloudflare), `scripts/deploy-testnet.ts`, `wrangler.toml` |
| `deployments/11155111.json` | **Direcciones vigentes** (fuente de verdad del despliegue) |
| `deployments/11155111.accounts.json` | Direcciones públicas de las cuentas de agentes |
| `deployments/11155111.admin-actions.md` | Acciones que firmó el admin |
| `docs/` | `COMUNIDAD.md` (diseño y decisiones 1–8), `WALLETS.md` (roles/custodia), `FACTORES-ENERGIA.md` (factores de energía), este archivo |
| `.claude/agents/`, `.claude/TEAM.md` | Equipo de 10 agentes |
| `AGENTS.md`, `CONTEXT.md` | Arquitectura / traspaso e historia |

**Frontend (`toklean-front`):** `src/config/deployments/11155111.json` (direcciones), `src/services/` (API/cadena), `src/hooks/` (`useMarketplace`, `useLiving`, `useCommunity`), `src/pages/` (`MarketplaceSell`, `MarketplaceStore`, `LivingProduct`, `Community`…), `src/components/`, `src/locales/{es,en}.json`, `functions/` (Pages Functions: subida de evidencias a Pinata), `cypress/`.

## 3. Producción y servicios

| Servicio | Dato |
|---|---|
| Sitio | https://toklean.cl y https://www.toklean.cl (Cloudflare Pages, proyecto `toklean-front`, también `toklean-front.pages.dev`) |
| Worker / API | `toklean-marketplace` → https://toklean-marketplace.esemedev.workers.dev (cron cada minuto; última versión desplegada `cf1f0eca-2bcf-4b63-9fcb-f44ab2c49587`, 2027-01-01) |
| Cuenta Cloudflare | ID `aa2525a8aadbdfdcf033b5ecc5ca3141`; subdominio workers.dev `esemedev`. Otros Workers de la cuenta **no son de este proyecto: no tocar** |
| Base D1 | `toklean-marketplace`, id `2717d782-838e-4bfd-882e-603dbb6e18dc` (tablas `meta`, `merchants`, `listings`, `orders`, `logs`; estado en JSON) |
| RPC | `https://ethereum-sepolia-rpc.publicnode.com` (gratis; **poda logs de más de ~10.000 bloques**) |
| IPFS (Pinata) | Subida: `https://api.pinata.cloud/pinning/pinFileToIPFS`. Lectura: `https://gateway.pinata.cloud/ipfs/` (lento, 4–6 s; mejora en curso con gateways de respaldo) |
| Wallet connect | Reown/AppKit (`VITE_REOWN_PROJECT_ID`); verificar que `toklean.cl` esté en los dominios permitidos |
| Explorador | https://sepolia.etherscan.io (los contratos nuevos **no están verificados**: usar "Add Custom ABI") |

**Endpoints útiles del Worker:** `/v1/config`, `/v1/stats`, `/v1/merchants[/:addr]`, `/v1/listings[/:id]`, `/v1/logs`, `/v1/community/{rules,points/:addr,ranking,attestations,alerts}`.

## 4. Contratos desplegados (Sepolia, `deployments/11155111.json`)

| Contrato | Dirección | Nota |
|---|---|---|
| ToKleanToken (TKLN/REC/POR) | `0xd0489bB3E799d8a25cDAe77D415b6e140FbA4544` | |
| ToKleanStaking | `0x07566772769430fB57385223E88b26c33c8A8061` | |
| ToKleanGovernance | `0xf1DE828b6EaAab0c63B42009c59f6C25040ea141` | GUARDIAN = admin |
| TokenFaucet | `0xC94430023dBB61acF214768D0e338D6e3A83Bb7c` | |
| EnergyFactors | `0xC0154EaE79bC08cC1abB8c283f0B3a9b4d7ec237` | factores 30/480/850/1000/400/800 g/kWh (propuesta de cambio pendiente, ver `docs/FACTORES-ENERGIA.md`) |
| CircularProductNFT v2 | `0x8508E342a8A8931F12DfEbE31748489d603279Ca` | |
| LivingProduct | `0x4c639e4EEb96384413C2E92b03976772F4cE7221` | |
| ToKleanMerchantRegistry | `0xdD6ab952c8536Dc82fFc69E3CE07702a9149b545` | tienda del admin aprobada |
| ToKleanCatalog | `0x601294F0Da9f408AFe39Fc339ABD896559Cc6087` | listing #1 "EcoMaceta" |
| ToKleanMarketplace | `0xA5F1e833F4a511D19B5055eB0ba20f7b58dA6b4c` | comisión 2 % |
| RuleBook | `0xF5Ac0c0bbc6DFbD5f64Df3A601a7982c7A72792c` | regla v1, presupuesto REC = 0 |
| ImpactLedger | `0xed921D5fa5B7e20Ead50EB3e172a277ADC32f1aB` | sin `MINTER_ROLE`: no emite REC |
| TreeNFT (reutilizado) | `0x38253411B52cE8648e1B8E3478E0159BBa7Dc05c` | |
| RecyclingIdeaNFT (reutilizado) | `0x1749f719acf82425B14e507513157D1D161Ca1b1` | |
| RecyclingBatchNFT (reutilizado) | `0xb6A3Cf654A910337030A4D8CE143900e01B0C228` | 6 roles de lote concedidos (6/6) |
| CleanupActionNFT (reutilizado) | `0xa7A5248CF4045F19fdBDD04013d15F9affEA4832` | |

Bloques de inicio: economía/marketplace/producto v2 = 12275972; comunidad = 12344703.
**Límite duro en Sepolia:** tx ≤ 16.777.216 de gas (EIP-7825) ⇒ contratos ≲ 10 KB; ≈1.542 gas/byte. Los contratos son **inmutables**: un cambio = redespliegue.

## 5. Wallets y roles (solo direcciones públicas)

| Cuenta | Dirección | Papel |
|---|---|---|
| **Admin / tesorería (tu MetaMask)** | `0x48332BEf71a2f41E7EAf4d1d57891828633A6360` | `DEFAULT_ADMIN` de todo lo nuevo, tesorería, GUARDIAN, admin de lotes. **No** tiene `MERCHANT_ADMIN` ni `ARBITER` (separación de funciones). Es una cuenta con delegación EIP-7702: en mainnet debe ser Safe multisig + Timelock |
| Comité | `0x210a91920F4F938E917022D79F4703011235827A` | `MERCHANT_ADMIN` (aprueba tiendas), `COMPLIANCE` |
| Árbitro | `0xE44Dc74EF5Ed5C55471500C36fFd9A6B047EF59F` | `ARBITER` |
| Fabricante | `0xf30a2092546Fb315fB4d2CE5094db5558770D73C` | `MANUFACTURER` (pasaporte y lotes) |
| Auditor | `0xdBfAC9D0d51bae7148fc6E36AbC32ae80e6cFBc2` | `VERIFIER` (pasaporte y lotes) |
| Recolector | `0xC9F07B3F40Cf741C5ad7d863Fa7B6DA76aCBAE67` | `COLLECTOR` |
| Centro de acopio | `0x22e659Fc40449125F63bF6dEFdb6D98C66BdB07D` | `COLLECTION_CENTER` |
| Reciclador | `0xae815C3e13147a18F04Ba4dcB2A915e1813B6892` | `RECYCLER` |
| Keeper | `0xD6a2E9B0Fdd8E5a09ADB630c1774aeDD1370dB61` | sin rol; keeper apagado |
| Atestador 1 / 2 | `0x0F0F6670A579d91b55691732Ab8241dBc341f8Ca` / `0x8b100144Cb3EaC9Fe5944e1813fF892fd50B3271` | `ATTESTER` (ImpactLedger) |
| Impugnador | `0xA99A3627102f694d4A64D5eb11f1E12c2C62Ad1d` | `CHALLENGER` (ImpactLedger) |
| Despliegue | `0x19a72802a49ac30312152D46D6FcdaC3c7236A9d` | **renunció a todos sus roles**; solo saldo sobrante (~0,1 ETH) |
| Antigua cuenta de pruebas | `0x274954A52c07c2aF7465B21058fE4bF8dDdCfBed` | sin roles; su tienda ya no existe |

Detalle de matriz y rotación de atestadores: `docs/WALLETS.md`. **Los roles se vuelven a leer en la cadena antes de cada despliegue.**
Saldos aproximados de cuentas de agentes: ~0,004 ETH cada una (alcanza para repetir el flujo de humo ~5 veces).

## 6. Estado de lo construido (2027-01-01)

| Área | Estado |
|---|---|
| Contratos | 18 en Sepolia; los últimos `ProductImpact` `0xc27938A97C92D6AEf1D74A805C790554B886664D` y `ProductNFT` `0x9FE7e15D250ae6f648B1A08949dFBf5562Ef69Ec` |
| Marketplace, comunidad, `/admin`, rediseño UX | En producción |
| NFT como producto, QR digital, producción declarada, certificaciones | En producción; **falta probar con wallet real** |
| Mapa del reciclaje (`/mapa`) | En producción (2026-12-31): 1.028 puntos de Chile desde el extracto de OpenStreetMap (Geofabrik) en D1; mapa base OpenFreeMap; importación semanal `import-osm.yml` (entorno `production-d1`) |
| Correcciones del backlog (B1-B13) | En producción desde el 2027-01-01 (web `01e74ba`, `toklean-scs` `bc1d8dc`); cambios archivados en `openspec/changes/archive/`. **Falta probar con wallet real** |
| Contratos V2 (`src/v2/`) | Escritos y con pruebas; **sin desplegar** (`openspec/changes/redespliegue-contratos-v2`). Hasta entonces B1, B3, B6 y el stock de B12 solo están mitigados en la web |
| Correo del dominio | Reenvío activo (`hola@`, `hi@`, `contacto@`) y envío por Resend configurado en DNS |
| Factores de energía | Propuesta en `docs/FACTORES-ENERGIA.md`; sin firmar (`setFactor`) |

Secretos añadidos: `VAULT_KEY` (secreto del Worker; **guardar copia**). Variable `HIDDEN_ACCOUNTS` (cuentas de prueba).

## 7. Secretos y credenciales: **dónde viven** (nunca los valores)

| Secreto | Dónde vive | Quién lo usa | Notas |
|---|---|---|---|
| Claves privadas de cuentas de agentes (comité, árbitro, fabricante, auditor, recolector, centro, reciclador, keeper, atestadores, impugnador) | **Solo** `/tmp/claude-0/s/350965126798/scratchpad/keys/accounts.json` (modo 600, fuera del repo) | Agentes, solo en local | Efímero: si el contenedor se pierde, se **rotan** (admin concede roles a cuentas nuevas). Las cuentas son de testnet, sin valor. Nunca imprimir el archivo |
| Frase/clave de tu MetaMask (admin) | **Solo tú** (MetaMask/hardware) | Firmas de admin en Etherscan o en toklean.cl | **Nunca** se comparte; no existe en el sistema de agentes |
| `CLOUDFLARE_API_TOKEN` | Variable de entorno del entorno Default de Claude Code + "Network secret" para `api.cloudflare.com` | `wrangler` (Worker, D1, Pages) | Token **amplio**: **revócalo cuando termines**. Permisos: Workers Scripts, D1, Pages, Account Settings |
| `PINATA_JWT` | Worker (hoy como *plain_text*: convertir a Secret) y secreto de Pages | Subidas a IPFS | Solo permiso `pinFileToIPFS` |
| `RPC_URL` | Secreto del Worker | Indexador | |
| `VITE_REOWN_PROJECT_ID` | Variable de Pages | Frontend | |
| `KEEPER_PRIVATE_KEY` | **No definido** (keeper apagado) | — | |

Reglas: las credenciales se agregan **solo** desde los ajustes del entorno (Network secrets / variables), nunca por el chat. Despliegue del Worker: **siempre** `wrangler deploy --keep-vars` (si no, borra las variables de texto que no están en `wrangler.toml`).

## 8. Equipo de agentes (`.claude/agents/`, `.claude/TEAM.md`)

`orquestador` (coordina) · `wallets` (cuentas/roles/custodia) · `contratos` (Solidity+Foundry) · `backend` (indexador/API/Worker) · `frontend` (React) · `qa` (pruebas) · `deploys` (despliegues, solo con aprobación) · `ciberseguridad` (auditoría de solo lectura) · `contador` (tesorería, propone presupuesto de REC) · `cumplimiento` (REP, datos, greenwashing). Regenerar: `python3 -I scripts/gen-agents/gen.py <out>` y copiar a ambos repos.
**Dinámica acordada:** los agentes ejecutan cada paso; **tú apruebas** antes de acciones importantes (despliegues, cambios destructivos en producción, fusiones a `main`, firmas de admin).

## 9. Comandos frecuentes

```bash
# Contratos
forge build && forge test                         # forge: scratchpad/foundry-bin/ si no está instalado
npx tsx backend/scripts/deploy-testnet.ts plan|deploy|verify            # y plan-community|deploy-community|verify-community
# Backend
cd backend && pnpm check                          # tipos Node/Workers + Vitest
./node_modules/.bin/wrangler deploy --keep-vars   # Worker (requiere aprobación)
# Frontend
cd toklean-front && pnpm install && pnpm check    # lint, tipos, build, Vitest
```
Entorno de la sesión: `sleep` del shell está bloqueado (usar `python3 -c "import time;time.sleep(N)"`); la red permite solo hosts listados (§10); GitHub por `gh api` REST (GraphQL bloqueado).

## 10. Red del entorno de Claude Code (Default)

Hosts permitidos agregados: `ethereum-sepolia-rpc.publicnode.com`, `api.cloudflare.com` (con secreto), `*.workers.dev`, `binaries.soliditylang.org`, `www.ipcc.ch`, `energiaabierta.cl`, `huellachile.mma.gob.cl`, y los de Pinata/IPFS que agregaste. **Siguen bloqueados:** Etherscan, toklean.cl, `*.pages.dev`, `apidocs.cne.cl`, `sparrow.cloudflare.com`. Quita los hosts de verificación cuando ya no hagan falta.

## 11. Pendientes (orden sugerido)

0. Mapa: revisar por qué `deploy-worker` no desplegó; enviar `docs/SOLICITUD-MMA.md`; fijar las actions por SHA; validar el SQL en el job de carga; evaluar la capa RETC (`docs/FUENTES-MAPA.md`); validar `docs/REP-MATERIALES.md`.
1. Copia de `VAULT_KEY` en un gestor de contraseñas y respaldo de D1 (la bóveda y las revisiones no salen de la cadena).
2. Prueba con wallet real: producción declarada, revisión, NFT, QR digital, reclamo, activación y compra con pasaporte, edición de publicación y una subida por cada ruta. Medir CPU del Worker al cargar 10 llaves.
3. Factores de energía y de CO2e: verificar fuentes; el admin firma `setFactor` desde `/admin/factores`.
4. Secretos de GitHub para `deploy-worker.yml` (§11b); **revocar el token amplio de Cloudflare**.
5. CSP en modo Report-Only; `pnpm audit` del frontend.
6. Roles (B14): el admin firma cuatro concesiones desde `/admin/roles`; tabla en `docs/WALLETS.md`.
7. Cloudflare: crear una regla de límite de peticiones para las rutas de subida (los límites actuales son por instancia).
8. Decisión N2: permitir o no la entrega directa al comprador de una unidad ya registrada (`design.md` de `redespliegue-contratos-v2`).
9. Contratos V2: aprobar el despliegue y el cierre de la V1, o dejarlos en espera.
10. Edición de publicaciones: las imágenes adicionales que la API filtra por su origen se pierden sin aviso; corregir en backend y frontend.
11. **Antes de mainnet:** auditoría externa, Safe + Timelock, H7/H8 de comunidad, umbral de 2000 g/kg con fuente, rotar la cuenta del comité.

## 11b. CI/CD y secretos de GitHub (backend)

| Workflow | Cuándo | Qué hace |
|---|---|---|
| `test.yml` (ci contratos + backend) | push a `main`, PR | forge fmt/build/test; `pnpm check`; ABIs al día; `pnpm check:alignment`; `worker:release --dry-run`; e2e |
| `deploy-worker.yml` | **manual** (Actions > deploy-worker > Run workflow, sobre `main`) | job `test` y luego `deploy` (entorno `production`): alineación, `wrangler deploy --keep-vars --keep-secrets`, humo `/v1/config`+`/v1/stats`+`/v1/community/rules` |

**Secretos que debes crear tú** (Settings > Environments > `production` > Environment secrets de `esemede/toklean-scs`; nunca por el chat):

| Secreto | Obligatorio | Detalle |
|---|---|---|
| `CLOUDFLARE_API_TOKEN` | sí | Token **dedicado a CI**, permisos mínimos: Workers Scripts:Edit, D1:Edit (+ Account Settings:Read). **Distinto** del token amplio de sesión |
| `CLOUDFLARE_ACCOUNT_ID` | sí | Id de la cuenta (ver `CONTEXT.md`) |
| *(variable, no secreto)* `RPC_URL` | opcional | Settings > Variables: RPC público de Sepolia; solo para el aviso de START_BLOCK atrasado |

Los secretos del Worker (`RPC_URL`, `PINATA_JWT`, `KEEPER_PRIVATE_KEY`) **no pasan por GitHub**: el workflow despliega con `--keep-secrets` y el Worker conserva los suyos de Cloudflare (se gestionan con `wrangler secret put`).

Antes de lanzar el workflow: si cambió un contrato, actualizar `wrangler.toml` (direcciones, `LOGS_ADDRESSES`, start blocks) y
`deployments/`; `pnpm check:alignment` lo exige. Frontend: su CI no lee este repo; al cambiar `deployments/11155111.json` copia
el archivo a `toklean-front/src/config/deployments/` **y** a `11155111.expected.json`. Nota: `MARKETPLACE_START_BLOCK` del Worker
puede estar adelantado respecto a `deployments` a propósito (el check solo exige que no sea anterior).

## 12. Cómo mantener este archivo

Lo actualiza el agente `orquestador` tras cada despliegue o cambio de roles: nuevas direcciones (desde `deployments/*.json`), estado (§6) y pendientes (§11). Antes de editar secretos o direcciones, **medir en la cadena**, no suponer.
