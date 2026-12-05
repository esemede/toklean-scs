# Wallets, roles y custodia

> Documento mantenido por el agente `wallets`. **Solo direcciones públicas y políticas. Nunca claves privadas, frases de recuperación ni contenido de `.env`.**
> Última revisión: 2026-12-04 (basada en `CONTEXT.md` y `deployments/11155111.json`; los roles se deben **volver a leer en la cadena** antes de cada despliegue).

## 1. Entornos

| | Desarrollo | Producción |
|---|---|---|
| Red | Ethereum Sepolia (11155111) | Por decidir (plan: Polygon 137) |
| Valor | Ninguno | Real |
| Custodia | EOA en MetaMask del equipo (testnet) | Safe multisig + hardware wallets + Timelock |

## 2. Cuentas (desarrollo / Sepolia) — despliegue del 2026-12-05

Las cuentas operativas se generaron para testnet (sin valor); **sus claves viven solo en la sesión del agente y no están en el repositorio**. Si la sesión se pierde, se rotan.

| Cuenta | Dirección | Rol on-chain |
|---|---|---|
| **Admin final y tesorería** (MetaMask del dueño) | `0x48332BEf71a2f41E7EAf4d1d57891828633A6360` | `DEFAULT_ADMIN`, `PAUSER`, `PARAMETERS` de los contratos nuevos; `GUARDIAN` de la gobernanza; tesorería (recibe la comisión del 2 %); **admin de los lotes** (`RecyclingBatchNFT`) |
| Comité | `0x210a91920F4F938E917022D79F4703011235827A` | `MERCHANT_ADMIN` (aprueba tiendas) y `COMPLIANCE` de la gobernanza |
| Árbitro | `0xE44Dc74EF5Ed5C55471500C36fFd9A6B047EF59F` | `ARBITER` (disputas) |
| Fabricante | `0xf30a2092546Fb315fB4d2CE5094db5558770D73C` | `MANUFACTURER` del pasaporte (y de los lotes, tras la acción pendiente del admin) |
| Auditor | `0xdBfAC9D0d51bae7148fc6E36AbC32ae80e6cFBc2` | `VERIFIER` del pasaporte (y de los lotes, tras la acción pendiente) |
| Recolector / Centro / Reciclador | `0xC9F07B3F40Cf741C5ad7d863Fa7B6DA76aCBAE67` / `0x22e659Fc40449125F63bF6dEFdb6D98C66BdB07D` / `0xae815C3e13147a18F04Ba4dcB2A915e1813B6892` | Roles de lotes: **pendientes** de que el admin los conceda |
| Keeper | `0xD6a2E9B0Fdd8E5a09ADB630c1774aeDD1370dB61` | Sin rol; keeper apagado |
| Despliegue | `0x19a72802a49ac30312152D46D6FcdaC3c7236A9d` | **Renunció a todos sus roles**; solo conserva saldo sobrante |
| Cuenta de pruebas de la tienda (antigua) | `0x274954A52c07c2aF7465B21058fE4bF8dDdCfBed` | Sin roles; su tienda era del registro anterior |

Separación de funciones verificada en la cadena: el admin **no** tiene `MERCHANT_ADMIN` ni `ARBITER`; el fabricante y el auditor son cuentas distintas.
Los contratos anteriores (registro, catálogo, marketplace y token de la primera versión) quedaron **abandonados**.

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
