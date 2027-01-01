# Tasks

## 1. frontend: comprobación de contenido
- [x] 1.1 Añadir el verificador a `src/services/ipfs.ts` y el enlace con botón de comprobación a `src/components/impact/common.tsx`.
- [x] 1.2 Comprobar la descripción en `src/hooks/useGovernance.ts` y mostrar el resultado en `src/components/GovProposal.tsx`.
- [x] 1.3 Usar el enlace comprobable en `src/components/verification/{TreePassport,ProductPassport}.tsx`, `src/components/impact/{TreesTab,TraceTab,IdeasTab}.tsx`, `src/pages/LivingProduct.tsx` y `src/hooks/useLiving.ts` (hash del evento).
- [x] 1.4 Comprobar el documento de reglas en `src/services/community.ts` y `src/pages/Community.tsx`.

## 2. frontend: impacto
- [x] 2.1 Calcular el reciclado desde `StepRecorded` en `src/hooks/useImpactStats.ts` y `src/services/impact.ts`; mostrar aparte lo declarado en `src/components/impact/ImpactCounters.tsx`.
- [x] 2.2 Crear el documento canónico de idea en `src/services/ipfs.ts` y usarlo en `useProposeIdea` (`src/hooks/useImpactNft.ts`), con aviso si ya existe.
- [x] 2.3 Mostrar evidencia y avisos de repetición en `src/hooks/useVerification.ts` y `src/components/verification/VerifierPanel.tsx`; aviso de hash repetido en `src/components/impact/TraceTab.tsx`.

## 3. frontend: propuestas y textos
- [x] 3.1 Mostrar destino, función y aviso de comité en `src/components/GovProposal.tsx`.
- [x] 3.2 Textos en `src/locales/{es,en}.json` con paridad; CO2e siempre "estimado".
- [x] 3.3 Pruebas en `src/__tests__/{ipfsClient,impactService,impactTabs,useImpactNft,useGovernance,economyUi,community}.test.*`; `pnpm check`.

## 4. experto-circular
- [x] 4.1 Corregir el estado de despliegue en `docs/COMUNIDAD.md` y `docs/WALLETS.md` (con `wallets`).
- [x] 4.2 Registrar en `docs/WALLETS.md` la tabla de roles pendientes de `design.md`.

## 5. cumplimiento
- [ ] 5.1 Revisar los textos de material reciclado y CO2e estimado.

## 6. qa
- [x] 6.1 Verificar cada escenario de `specs/`. Los que necesitan `VERIFIER_ROLE` se prueban con datos simulados y se informan como no probados en real hasta que el usuario conceda los roles.

## 7. deploys
- [x] 7.1 Publicar Pages con aprobación del usuario: publicado el 2027-01-01 (`01e74ba`).
