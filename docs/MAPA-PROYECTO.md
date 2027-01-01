# Mapa del proyecto por funcionalidad

Generado con apoyo de `graphify` (2026-12-29: scs 3.048 nodos, front 1.780) y revisado a mano. Rutas de contratos y `backend/` en `toklean-scs`; `front:` es `toklean-front/src/`.

| Funcionalidad | Contratos (`src/`) | Backend (`backend/src/`, `backend/worker/`) | Frontend (`front:`) | Docs |
|---|---|---|---|---|
| Token, faucet, staking, gobernanza | `token/`, `staking/`, `governance/` | `api/router.ts` | `pages/{Faucet,Stake,Governance}.tsx`, `services/{token,staking,governance}.ts`, `hooks/{useEconomy,useGovernance}.ts` | `AGENTS.md` §2 |
| Impacto: árbol, idea, lote, limpieza | `TreeNFT`, `RecyclingIdeaNFT`, `RecyclingBatchNFT`, `CleanupActionNFT`, `common/` | `logs/` (`/v1/logs`) | `pages/{ImpactoNFT,Verificacion}.tsx`, `components/{impact,verification}/`, `services/{impact,impactNft,verification,ipfs}.ts`, `front:../functions/api/ipfs` | `AGENTS.md` |
| Pasaporte y energía | `CircularProductNFT`, `product/EnergyFactors` | `metadata/` | `components/impact/ManufactureForm.tsx`, `services/product.ts`, `hooks/useEnergyFactors.ts` | `docs/FACTORES-ENERGIA.md` |
| Marketplace | `marketplace/ToKlean{MerchantRegistry,Catalog,Marketplace}` | `indexer/`, `api/{query,dto,upload}.ts`, `keeper.ts` | `pages/Marketplace*.tsx`, `components/marketplace/`, `services/marketplace{,Api}.ts`, `hooks/useMarketplace.ts` | `AGENTS.md` §3 |
| Producto vivo 90/10 | `marketplace/LivingProduct` | `logs/` | `pages/LivingProduct.tsx`, `hooks/useLiving.ts` | |
| NFT como producto y reclamo QR | `marketplace/{ProductNFT,ProductImpact}` | `logs/chain.ts` | `pages/NftClaim.tsx`, `components/nft/`, `services/productNft.ts`, `hooks/useProductNft.ts`, script de `index.html` | `docs/NFT-PRODUCTO.md` |
| QR digital (bóveda), producción declarada y revisiones | (lee `ProductNFT`, `Marketplace`) | `api/private.ts`, `vault/`, `metadata/schema.ts`, `worker/d1-vault-store.ts`, migración `0003` | `components/nft/Vault*.tsx`, `components/trade/`, `services/{signedApi,production,secrets}.ts`, `hooks/{useVault,useLocalDraft}.ts`, `pages/admin/AdminCertifications.tsx` | `docs/API-VAULT-REVIEWS.md` |
| Comunidad: reglas, puntos, ranking | `community/{RuleBook,ImpactLedger}` | `community/` | `pages/Community.tsx`, `services/community.ts`, `hooks/useCommunity.ts` | `docs/COMUNIDAD.md` |
| Mapa de reciclaje (OpenStreetMap) | — | `map/`, `GET /v1/map/points` y `/v1/map/stats`, `worker/d1-map-store.ts`, migraciones `0005`-`0006`, `backend/scripts/{import-osm,import-osm-lib}.ts`, `osm-filter.py` y `requirements-osm.txt`, `backend/tools/wrangler`, workflow `import-osm` | en desarrollo | `docs/API-MAPA.md` |
| Panel admin por roles | todos (AccessControl) | — | `pages/admin/`, `components/admin/`, `services/admin{,Tx}.ts`, `hooks/useAdmin.ts` | front `docs/ADMIN-PANEL.md` |
| Diseño, movimiento, conexión de wallet | — | — | `components/{ui,page,motion,Layout}/`, `config/appkit.ts`, `front:../functions/_middleware.ts` | front `docs/DISENO-UX.md` |
| Despliegue y CI | `script/`, `deployments/` | `backend/scripts/{deploy-testnet,deploy-worker,check-alignment}.ts`, `.github/workflows/` | Cloudflare Pages desde `main` | `docs/GUIA-PROYECTO.md` §11b |

## Especificación por capacidad (`openspec/specs/`)
`token-gobernanza`, `impacto-nft`, `pasaporte-energia`, `marketplace`, `producto-vivo`, `nft-producto-qr`, `boveda-produccion-resenas`, `comunidad`, `mapa-reciclaje`, `administracion-roles`, `plataforma-web`. Cambios cerrados: `openspec/changes/archive/`; en curso: `redespliegue-contratos-v2` (contratos en `src/v2/`, pruebas en `test/v2/`, sin desplegar). Justificación y funcionamiento: `docs/DOCUMENTO-TECNICO.md` (dueño: `experto-circular`).

## Núcleos (más conectados en el grafo: cambiar aquí tiene más alcance)
- Contratos: `ToKleanMarketplace`, `ToKleanCatalog`, `ImpactLedger`, `ToKleanGovernance`, `RecyclingBatchNFT`, `ProductImpact`, `ProductNFT`, `CircularProductNFT`, `ToKleanStaking`.
- Frontend: `components/ui/button.tsx`, `Badge`, `PageShell`, `Input`.

## Fuera de los repos
| Qué | Dónde |
|---|---|
| Worker, D1, Pages, DNS | Cloudflare (ver `GUIA-PROYECTO.md` §3) |
| Correo | Cloudflare Email Routing: `hola@`, `hi@`, `contacto@toklean.cl` reenvían al correo personal del admin; envío por Resend (DKIM `resend._domainkey`, CNAME `send`/`rsend`, `_dmarc` p=none) |
| Wallet connect | Reown (dominios permitidos en su panel) |
| IPFS | Pinata |
| Datos del mapa | Extracto de Chile de Geofabrik (OpenStreetMap), importado cada semana a D1; atribución ODbL obligatoria |
