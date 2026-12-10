# ToKlean – Smart contracts de impacto ambiental

Suite de NFTs para **verificar y trazar acciones de limpieza y mejora ambiental** en Polygon (EVM, Solidity 0.8.28, OpenZeppelin 5.4, Foundry).

| Contrato | Símbolo | Qué representa | Transferible |
| --- | --- | --- | --- |
| `TreeNFT` | TKTREE | Árbol plantado + historial de crecimiento (altura, salud, CO2 estimado) | Sí (apadrinamiento); el plantador queda fijo |
| `RecyclingIdeaNFT` | TKIDEA | Idea de reciclaje: prueba de autoría, respaldos, curaduría e implementaciones | Sí, con regalías ERC‑2981 (5 %) al autor |
| `RecyclingBatchNFT` | TKBATCH | Pasaporte de un lote de material: cadena de custodia y pesajes | Sólo por handshake de custodia |
| `CircularProductNFT` | TKPROD | Pasaporte digital de producto hecho con material reciclado + datos de fabricación limpia | Sí (sigue al producto físico) |
| `CleanupActionNFT` | TKCLEAN | Insignia por participar en una jornada de limpieza verificada | No (soulbound, ERC‑5192) |

Todos heredan de `ImpactNFTBase`: `AccessControl`, pausa de emergencia, metadata 100 % on‑chain (JSON base64, entradas de usuario escapadas) y evidencias como `hash + URI` (IPFS/Arweave).

## Economía: token ERC‑1155, staking y DAO

| Contrato | Qué hace |
| --- | --- |
| `ToKleanToken` (ERC‑1155) | Un solo contrato, un id por token (18 decimales): **TKLN** (id 1, utilidad y gobernanza, con tope), **REC** (id 2, recompensa quemable, sin tope) y **POR** (id 3, Prueba de Reciclaje). Roles `MINTER`/`PAUSER`, metadata on‑chain. |
| `ToKleanStaking` | Stake de TKLN que rinde REC a un APR lineal (12,5 % inicial, tope 50 %). El cambio de APR no es retroactivo. `unstake` siempre disponible, incluso en pausa. Guarda historial por instante para votar sobre un snapshot. |
| `ToKleanGovernance` | DAO: voto con el TKLN en stake **un segundo antes** de crearse la propuesta (resiste flash‑stake), quórum, timelock, aprobación del comité de compliance para propuestas de **centros** y **fondos**, y pausa de emergencia de 72 h del guardián (multisig 5‑de‑7) con espera de 7 días entre pausas. Los parámetros sólo cambian vía propuesta. |
| `TokenFaucet` | 50 TKLN por dirección cada 24 h. **Sólo testnets**: el constructor revierte en redes principales. |

Decisiones y límites a tener presentes:

- El poder de voto es el TKLN en stake. El whitepaper menciona «1 NFT = 1 voto ponderado»: los ERC‑721 de impacto no guardan historial de saldos, así que votar con ellos permitiría doble voto moviendo el NFT. Una extensión segura requeriría un NFT con checkpoints o un registro de «NFT verificados» con snapshot.
- Sin delegación de votos.
- El admin (Safe) puede pausar el token, que bloquea toda transferencia, emisión y quema. Es el control de emergencia previsto.

```bash
make deploy-economy-local      # anvil
make deploy-economy-sepolia    # agrega las direcciones a deployments/<chainId>.json
```

> **Gas en Sepolia:** la red cobra hoy ~7 veces más gas por crear contratos que lo que simulan `forge` y `anvil` (el token necesita 14,4 M de gas y se estima en 2,06 M). Sin ajuste, los `CREATE` se quedan sin gas y las llamadas posteriores «pasan» contra direcciones vacías. `make deploy-economy-sepolia` usa `--gas-estimate-multiplier 800`; antes de desplegar en otra red compara `cast rpc eth_estimateGas` con la simulación. El tope por transacción es 16,7 M (EIP‑7825).

Variables opcionales de `DeployEconomy`: `ADMIN_ADDRESS` (obligatoria en mainnet), `COMPLIANCE_ADDRESS`, `GUARDIAN_ADDRESS`, `TKN_CAP`, `STAKING_APR_BPS`, `VOTING_DELAY`, `VOTING_PERIOD`, `TIMELOCK_DELAY`, `QUORUM_BPS`, `PROPOSAL_THRESHOLD`, `DEPLOY_FAUCET`.

## Marketplace

Tres contratos (cada uno < 10 KB, ver nota de gas) y un backend:

| Pieza | Qué hace |
| --- | --- |
| `ToKleanMerchantRegistry` | Comercios: postulación, aprobación del comité de compliance (`MERCHANT_ADMIN_ROLE`), suspensión y reputación (ventas y valoraciones 1‑5 de compras reales). |
| `ToKleanCatalog` | Publicaciones de productos y servicios con stock, precio y medio de pago (TKLN/REC). Una publicación puede vincular un `CircularProductNFT` **certificado**: el pasaporte queda en custodia y viaja al comprador al cerrarse la venta; si la certificación se revoca, la publicación deja de estar disponible. Aquí vive la pausa. |
| `ToKleanMarketplace` | Pedidos con **escrow**: Pagada → Enviada → Completada. El comprador confirma o, vencida la ventana, cualquiera libera; si el vendedor no envía a tiempo el comprador se reembolsa solo; disputas resueltas por el árbitro (y, si nadie resuelve, el comprador recupera todo). Pagos *pull* (`withdraw`), comisión (2 %), POR al comprador de un producto limpio, `maxUnitPrice` anti front‑running. |
| `backend/` | Indexa eventos, verifica y sirve la metadata, API de catálogo con búsqueda, subidas firmadas y keeper. Ver `backend/README.md`. |

Garantías: ninguna cuenta que rechace tokens puede bloquear un pedido o una resolución (pagos *pull*); una venta
nunca queda atascada por un fallo al emitir POR; la pausa no bloquea liberar, reembolsar, disputar ni retirar.
Tests: unitarios, *fuzz* de conservación de fondos e **invariantes** (el marketplace siempre tiene exactamente lo
que debe a pedidos abiertos y saldos acreditados).

```bash
make deploy-marketplace-local      # anvil
make deploy-marketplace-sepolia    # agrega registro, catálogo y marketplace a deployments/<chainId>.json
```

> **Tamaño y gas:** en Sepolia hoy cada byte de código cuesta ~1.600 de gas y el tope por transacción es 16,7 M,
> así que un contrato debe pesar menos de ~10 KB (`test_DeployedSizeFitsTheGasBudget` lo vigila). Por eso el
> marketplace son tres contratos y no guarda textos: sólo `keccak256(uri)`, con la URI en eventos. El multiplicador
> de `make deploy-marketplace-sepolia` (710) está calculado para esos tamaños; recalcúlalo si cambian.
> Los NFTs de impacto grandes (p. ej. `RecyclingBatchNFT`, 18 KB) ya no se podrían volver a desplegar en esta red.

## Flujo circular

```mermaid
flowchart LR
  subgraph Lote["RecyclingBatchNFT (custodia)"]
    C[Recolectado<br/>COLLECTOR] -->|dispatch/accept + pesaje| A[Centro de acopio<br/>COLLECTION_CENTER]
    A -->|recordSorting| S[Clasificado]
    S -->|dispatch/accept| R[Planta recicladora<br/>RECYCLER]
    R -->|recordProcessing| P[Procesado]
    P -->|dispatch/accept| M[Fabricante<br/>MANUFACTURER]
  end
  M -->|consume g| PR[CircularProductNFT]
  I[RecyclingIdeaNFT] -. inspiredByIdea .-> PR
  PR -->|certify: criterios on-chain + auditor| CERT[Fabricación limpia certificada]
  PR -->|returnForRecycling| C
```

### Garantías que imponen los contratos

- **Separación de funciones**: nadie verifica su propio árbol, idea, campaña o producto (`SelfVerification`).
- **Balance de masa**: cada pesaje ≤ pesaje anterior (+2 % de tolerancia de báscula sólo en cambios de custodia); clasificación y procesamiento sólo pueden bajar el peso.
- **Sin doble gasto de material**: el producto descuenta gramos del lote on‑chain; un lote agotado pasa a `Consumed`.
- **Custodia real**: el NFT del lote lo tiene siempre el custodio físico; `transferFrom` está bloqueado.
- **RAEE y baterías** (Ley REP 20.920): sólo cuentas con `HAZARDOUS_HANDLER_ROLE` (gestor con autorización sanitaria, D.S. 148/2003) pueden recibirlos antes de procesarse.
- **Crédito al recolector** con el peso medido por el centro de acopio, no con el autodeclarado.
- **Fabricación limpia** = criterios on‑chain (`minRecycledContentBps`, `minRenewableEnergyBps`, `maxCo2eGramsPerKg`) **y** firma de un auditor; revocable.
- **Limpiezas**: Merkle root publicado por un verificador ≠ organizador; la suma reclamada nunca supera lo pesado; cualquiera puede pagar el gas del reclamo (relayer) pero el NFT va al participante.

## Roles

| Rol | Contratos | Quién debería tenerlo |
| --- | --- | --- |
| `DEFAULT_ADMIN_ROLE`, `PAUSER_ROLE` | todos | Safe multisig / Timelock de gobernanza |
| `VERIFIER_ROLE` | todos | ONGs, municipios, certificadoras, auditores |
| `COLLECTOR_ROLE` | Batch | Recicladores de base / recolectores registrados |
| `COLLECTION_CENTER_ROLE` | Batch | Centros de acopio / puntos limpios |
| `HAZARDOUS_HANDLER_ROLE` | Batch | Gestores autorizados de residuos peligrosos |
| `RECYCLER_ROLE` | Batch | Plantas de valorización |
| `MANUFACTURER_ROLE` | Batch, Product | Fabricantes |
| `CONSUMER_ROLE` | Batch | Sólo el contrato `CircularProductNFT` |
| `ORGANIZER_ROLE` | Cleanup | Organizadores de jornadas |

## Desarrollo

```sh
git submodule update --init --recursive
forge build --sizes
forge test -vvv
forge fmt --check
```

## Pruebas en testnet (Ethereum Sepolia, chainId 11155111)

Alternativa a Amoy cuando los faucets de Polygon exigen actividad en mainnet: los faucets de Sepolia
(p.ej. [PoW faucet](https://sepolia-faucet.pk910.de/)) no piden saldo previo.

```bash
cp .env.example .env   # PRIVATE_KEY, SEPOLIA_RPC_URL, TESTERS
make deploy-sepolia    # escribe deployments/11155111.json
make setup-sepolia
```

Luego copia `deployments/11155111.json` a `toklean-front/src/config/deployments/` y usa `VITE_PUBLIC_CHAIN_ID=11155111`.

## Pruebas en testnet (Polygon Amoy, chainId 80002)

1. **Fondos**: el despliegue completo consume ~17,2 M gas (≈0,5 POL a 30 gwei) y `SetupTestnet` ~1,2 M gas.
   Junta ~0,7 POL de prueba con varios faucets:
   [Alchemy](https://www.alchemy.com/faucets/polygon-amoy) (0,1/día),
   [QuickNode](https://faucet.quicknode.com/polygon/amoy),
   [Chainlink](https://faucets.chain.link/polygon-amoy),
   [GetBlock](https://getblock.io/faucet/matic-amoy/),
   [ETHGlobal](https://ethglobal.com/faucet/polygon-amoy-80002).
   Algunos exigen saldo/actividad mínima en Ethereum mainnet con la wallet que reclama; puedes reclamar con
   tu wallet personal y transferir a la de despliegue.
2. **Desplegar** (sin `ADMIN_ADDRESS`, el deployer queda como admin para asignar roles de prueba):
   ```sh
   cp .env.example .env   # PRIVATE_KEY, AMOY_RPC_URL, TESTERS
   make balance           # confirma POL
   make deploy-amoy       # escribe deployments/80002.json
   make setup-amoy        # da todos los roles a TESTERS (usa ≥2 wallets: nadie se auto-verifica)
   make abis              # regenera ABIs en ../toklean-front/src/abi/impact
   cp deployments/80002.json ../toklean-front/src/config/deployments/
   ```
3. **Sin faucet**: `make anvil` + `make deploy-local` levanta todo en un nodo local con cuentas con fondos.

## Despliegue

```sh
cp .env.example .env   # completar PRIVATE_KEY, ADMIN_ADDRESS, RPCs, POLYGONSCAN_API_KEY
source .env
forge script script/Deploy.s.sol --rpc-url amoy --broadcast --verify      # testnet
forge script script/Deploy.s.sol --rpc-url polygon --broadcast --verify   # mainnet
```

El script cablea `CONSUMER_ROLE`, transfiere admin/pauser a `ADMIN_ADDRESS` y el deployer renuncia a sus roles.

## Merkle tree de una jornada (off‑chain)

```js
import { StandardMerkleTree } from "@openzeppelin/merkle-tree";
const tree = StandardMerkleTree.of(
  [[participant, campaignId, grams], /* ... */],
  ["address", "uint256", "uint96"],
);
// finalizeCampaign(campaignId, tree.root, totalGrams, evidenceHash, evidenceURI)
// claim(participant, campaignId, grams, tree.getProof(i))
```

## Pendiente / siguientes pasos

- Auditoría externa antes de mainnet.
- Recompensas en `RecToken`/`TokleanToken` a partir de los eventos (contrato `RewardsDistributor` separado).
- Split/merge de lotes y oráculos de básculas IoT firmadas.
- Integración en `toklean-front` (ABIs en `out/`; migrar de Mumbai 80001, ya deprecada, a Amoy 80002).
