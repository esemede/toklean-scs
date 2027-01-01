# Tasks

## 1. contratos
- [ ] 1.1 `src/v2/ToKleanCatalogV2.sol`: destino del pasaporte fijado al publicar y stock esperado en `updateListing`.
- [ ] 1.2 `src/v2/ToKleanGovernanceV2.sol`: comité para toda acción externa.
- [ ] 1.3 `src/v2/UniqueEvidence.sol`, `TreeNFTV2.sol`, `RecyclingBatchNFTV2.sol` y `CleanupActionNFTV2.sol`: evidencia de registro única.
- [ ] 1.4 Pruebas en `test/v2/` para cada escenario, y las pruebas existentes de cada contrato ejecutadas contra su V2, con `ToKleanMarketplace` sin cambios sobre el catálogo V2.
- [ ] 1.5 `forge test`, `forge fmt --check` y `forge build --sizes`; medir el gas de despliegue y comparar con la tabla de `design.md`.
- [ ] 1.6 Comprobar que `src/` actual, `deployments/` y los ABIs generados no cambian.

## 2. backend
- [ ] 2.1 Sin cambios de código; confirmar `pnpm check` y `pnpm check:alignment`.

## 3. frontend
- [ ] 3.1 Sin cambios ahora; la adaptación es la tarea 6.3.

## 4. ciberseguridad
- [ ] 4.1 Revisar los contratos V2 (no el autor) y las amenazas de `design.md`.

## 5. qa
- [ ] 5.1 Verificar cada escenario de `specs/` con las pruebas de Foundry.

## 6. Publicación (bloqueada: requiere otra aprobación del usuario)
- [ ] 6.1 `deploys`: plan, gas medido, orden, verificación y vuelta atrás.
- [ ] 6.2 `backend`: ABIs, direcciones, índice y `backend/src/indexer/`.
- [ ] 6.3 `frontend`: ABIs, direcciones, `updateListing` con stock esperado, destino del pasaporte y documentos de registro sin fecha.
- [ ] 6.4 `wallets`: roles y retiro de permisos a los contratos anteriores.
- [ ] 6.5 `qa`: recorrido en Sepolia; después, `experto-circular` archiva el cambio.
