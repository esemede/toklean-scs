# Wallets, roles y custodia

> Documento mantenido por el agente `wallets`. **Solo direcciones públicas y políticas. Nunca claves privadas, frases de recuperación ni contenido de `.env`.**
> Última revisión: 2026-12-04 (basada en `CONTEXT.md` y `deployments/11155111.json`; los roles se deben **volver a leer en la cadena** antes de cada despliegue).

## 1. Entornos

| | Desarrollo | Producción |
|---|---|---|
| Red | Ethereum Sepolia (11155111) | Por decidir (plan: Polygon 137) |
| Valor | Ninguno | Real |
| Custodia | EOA en MetaMask del equipo (testnet) | Safe multisig + hardware wallets + Timelock |

## 2. Cuentas conocidas (desarrollo / Sepolia)

| Cuenta | Dirección | Rol real hoy | Observación |
|---|---|---|---|
| Admin y deployer | `0x48332BEf71a2f41E7EAf4d1d57891828633A6360` | `DEFAULT_ADMIN_ROLE` de los contratos; `MERCHANT_ADMIN_ROLE`; `ARBITER_ROLE`; **tesorería** | Una sola cuenta concentra todo: aceptable en testnet, **inaceptable en mainnet** |
| Cuenta de pruebas de la tienda | `0x274954A52c07c2aF7465B21058fE4bF8dDdCfBed` | Comercio aprobado | Sin roles administrativos |
| Cuenta de despliegue dedicada | *(por crear)* | Despliegue | Recomendada: clave solo en la máquina local; la frase de recuperación jamás se comparte |
| Keeper | *(no configurado)* | — | `KEEPER_PRIVATE_KEY` no definido; keeper apagado |

El 2026-11-12 se comprobó en la cadena que **ninguna de las dos cuentas conocidas** (admin y pruebas de la tienda) tiene `MANUFACTURER_ROLE` ni `VERIFIER_ROLE` del pasaporte, ni `COLLECTOR`, `COLLECTION_CENTER` o `RECYCLER` de los lotes; no se revisaron otras direcciones.
Sin esos roles asignados a alguien nadie puede fabricar ni certificar un producto limpio; la cadena de lotes estaba vacía.

## 3. Matriz de roles objetivo

| Rol on-chain | Contrato(s) | Desarrollo | Producción (objetivo) |
|---|---|---|---|
| `DEFAULT_ADMIN_ROLE` | todos (AccessControl) | EOA admin | **Safe multisig** (la EOA del deployer renuncia) |
| `PAUSER_ROLE` | NFT, catálogo, token, … | EOA admin | Safe (o guardián con pausa de emergencia acotada) |
| `PARAMETERS_ROLE` | Marketplace, catálogo | EOA admin | Timelock (comisiones, ventanas, medios de pago) |
| `MERCHANT_ADMIN_ROLE` | `ToKleanMerchantRegistry` | EOA admin | Comité de compliance (multisig propio) |
| `ARBITER_ROLE` | `ToKleanMarketplace` | EOA admin | Árbitros (multisig distinto del comité y de la tesorería) |
| Tesorería (`treasury`) | `ToKleanMarketplace` | EOA admin | Safe de tesorería dedicado |
| `MARKETPLACE_ROLE` | `ToKleanMerchantRegistry` | Solo el contrato `ToKleanMarketplace` | Ídem |
| `MINTER_ROLE` | `ToKleanToken` | Contrato `ToKleanMarketplace` (POR), admin | Solo contratos del protocolo |
| `CONSUMER_ROLE` | `RecyclingBatchNFT` | Solo `CircularProductNFT` | Ídem |
| `MANUFACTURER_ROLE` | `CircularProductNFT` | Fabricantes de prueba | Fabricantes registrados |
| `VERIFIER_ROLE` | NFT de impacto | Auditores de prueba (≠ fabricante) | Certificadoras independientes |
| `COLLECTOR/COLLECTION_CENTER/RECYCLER` | `RecyclingBatchNFT` | Cuentas de prueba | Actores autorizados |
| `HAZARDOUS_HANDLER_ROLE` | `RecyclingBatchNFT` | Cuenta de prueba | Gestores con autorización sanitaria |
| `DEFAULT_ADMIN_ROLE` de `EnergyFactors` | `EnergyFactors` | EOA admin | Gobernanza / Timelock (los factores afectan certificaciones) |

Principios: mínimo privilegio · separación de funciones (fabricante ≠ auditor; comité ≠ árbitro ≠ tesorería) · el deployer renuncia a todo al terminar · cada rol con responsable humano nombrado.

## 4. Secretos por sistema

| Secreto | Sistema | Dónde vive | Rotación |
|---|---|---|---|
| Clave de despliegue | Foundry | Máquina local (`.env` fuera de git o keystore cifrado `cast wallet import`) | Cuenta nueva por campaña de despliegue |
| `RPC_URL` | Worker | Secret de Cloudflare | Si se expone o cambia de proveedor |
| `PINATA_JWT` | Worker y Pages | **Secret** (hoy en el Worker figura como texto plano: migrar) | Cada 90 días o ante sospecha |
| `KEEPER_PRIVATE_KEY` | Worker | Secret, cuenta dedicada con solo gas | Ante sospecha |
| `CLOUDFLARE_API_TOKEN` | Sesión de trabajo / GitHub Actions | Variable de entorno con vencimiento | **Revocar al terminar** cada tarea |
| `VITE_REOWN_PROJECT_ID` | Pages | Variable (público en el bundle por naturaleza) | Restringir dominios en el panel de Reown |

## 5. Procedimientos

**Antes de un despliegue** — (1) leer en la cadena quién tiene cada rol y comparar con la sección 3; (2) confirmar con el usuario quién firma y con qué cuenta; (3) fijar qué roles se conceden y cuáles renuncia el deployer;
(4) tras el despliegue, volver a leer los roles y actualizar este archivo.

**Rotar la cuenta de despliegue** — crear cuenta nueva → fondearla con lo mínimo → conceder los roles necesarios desde la admin → retirar los de la anterior → vaciar y abandonar la anterior.

**Migrar a producción** — desplegar con el deployer; conceder `DEFAULT_ADMIN_ROLE` al Safe; verificar que el Safe puede ejecutar; **renunciar** al rol en el deployer; documentar firmantes y umbral (p. ej. 3 de 5).

**Si se expone un secreto** — avisar de inmediato a `ciberseguridad` y al usuario → revocar/rotar → buscar usos indebidos → registrar el incidente en `CONTEXT.md`.
