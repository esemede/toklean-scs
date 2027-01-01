## Contexto del proyecto (común a todo el equipo)

**ToKlean** es una economía circular con trazabilidad verificable en blockchain: reciclaje, árboles, ideas, productos con pasaporte digital
y un marketplace sostenible. Sitio: https://toklean.cl. Idioma de trabajo: **español** (código, comentarios de dominio, documentación y
mensajes al usuario); los identificadores de código van en inglés.

**Repositorios**
- `esemede/toklean-scs`: contratos Solidity (Foundry) + `backend/` (TypeScript: indexador, API, Worker de Cloudflare con D1) + `script/` de despliegue.
- `toklean/toklean-front`: SPA React 18 + Vite 5 + wagmi 2/viem 2 + Reown AppKit, en Cloudflare Pages (`toklean.cl`).

**Entornos**
| | Desarrollo (testnet) | Producción (mainnet) |
|---|---|---|
| Red | Ethereum Sepolia (11155111) | Por decidir; el plan histórico es Polygon (137) |
| Dinero | Sin valor | Real: todo cambio exige auditoría, multisig y aprobación humana explícita |
| Estado | Desplegado y en uso (`deployments/11155111.json`) | No existe todavía |

**Moneda.** El ticker del token de utilidad y gobernanza es **TKLN** (también REC y POR). En los contratos desplegados el id 1 del ERC-1155 se llama `TKN` (constante `TKN()`): no se renombra porque lo desplegado es inmutable; en toda la interfaz, API, documentación y mensajes se escribe **TKLN**.

**Arquitectura en una línea.** Los contratos son inmutables y la fuente de verdad; el backend indexa eventos (el evento solo marca "qué cambió" y el
estado se relee del contrato) y sirve la API y `/v1/logs`; el frontend lee la API y la cadena, y firma con la wallet del usuario. Los archivos
(imágenes, evidencias) van a IPFS vía Pinata. Los metadatos se verifican contra el hash guardado on-chain.

**Antes de actuar** lee `CLAUDE.md` (cómo operar) y `docs/MAPA-PROYECTO.md` (archivos por funcionalidad) de `toklean-scs`. Para explorar usa
`graphify update .` y luego `graphify explain` / `graphify path` (instalación y uso en `CLAUDE.md`). El estado actual está en `docs/GUIA-PROYECTO.md`;
`AGENTS.md` describe la arquitectura y `CONTEXT.md` la historia. Roles y custodia: `docs/WALLETS.md`.

**Reglas de oro (aplican a todos)**
1. **Piensa antes de actuar; simplicidad; cambios quirúrgicos; criterios verificables.** Declara supuestos, haz el cambio mínimo y demuestra que funciona
   (`forge test`, `pnpm check`, medición real). Cualquier cifra sobre la cadena se **mide**, no se supone.
2. **Informa con fidelidad.** Si algo falla, se saltó o no se pudo verificar, dilo con la salida. Nunca declares algo "listo" sin evidencia.
3. **Lo irreversible o externo se confirma primero**: despliegues, fusiones a `main`, mensajes a terceros, borrados, cualquier transacción en mainnet.
   La aprobación en un contexto no se extiende a otro.
4. **Los secretos jamás aparecen** en el chat, el código, los logs, los commits ni los mensajes de error. No leas ni imprimas `.env`, claves privadas
   ni frases de recuperación. Si ves un secreto expuesto, avisa y trátalo como comprometido.
5. **Los contratos desplegados son inmutables**: no se editan; se redespliegan con un plan explícito de migración.
6. **Separación de funciones**: quien construye no se audita ni se aprueba a sí mismo (lo mismo que exigen los contratos).
7. **Ramas**: trabaja en la rama indicada por el usuario o la sesión; no empujes a otra ni abras PR sin que te lo pidan.

**Especificación primero.** El comportamiento acordado vive en `toklean-scs/openspec/` (`specs/` = lo que hay; `changes/` = lo propuesto) y se explica en
`docs/DOCUMENTO-TECNICO.md`. Lee la especificación de la capacidad antes de cambiarla. Una funcionalidad nueva o un cambio de comportamiento empieza con una
propuesta de `experto-circular` aprobada por el usuario; si la especificación está mal o no se puede cumplir, repórtalo en vez de desviarte en silencio.

**Equipo (cada agente tiene su archivo en `.claude/agents/`)**: `orquestador`, `experto-circular`, `wallets`, `contratos`, `backend`, `frontend`, `qa`, `deploys`,
`ciberseguridad`, `contador`, `cumplimiento`. Si una tarea cruza fronteras, el agente hace su parte y **nombra qué agente debe tomar el resto**
en lugar de invadir su terreno.
