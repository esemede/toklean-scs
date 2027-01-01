# Tasks

## 1. backend
- [x] 1.1 Excluir las cuentas ocultas antes de ordenar en `backend/src/api/router.ts` (`/v1/community/ranking`), sin alterar `ranking()` para otros usos.
- [x] 1.2 Informar `voided` tras `Voided` en `backend/src/community/events.ts` y actualizar el tipo `PassportStatus`.
- [x] 1.3 Pruebas en `backend/test/community.test.ts`; `pnpm check` y `pnpm check:alignment`.

## 2. frontend
- [x] 2.1 Añadir `ProductNFT` y `ProductImpact` a `ADMIN_TARGET_KEYS` en `src/config/contracts.ts`.
- [x] 2.2 Añadir en `src/services/admin.ts` roles, ABI, pausa, `setRewardShare`, `withdrawFund` y `setCo2eFactor`, con sus límites, relecturas y palabra de confirmación.
- [x] 2.3 Textos en `src/locales/admin/{es,en}.json` y tabla de `docs/ADMIN-PANEL.md`.
- [x] 2.4 Mostrar el estado `voided` en `src/services/community.ts`, `src/pages/Community.tsx` y `src/locales/{es,en}.json`.
- [x] 2.5 Pruebas en `src/__tests__/{adminService,adminHardening,adminUi,community}.test.*`; `pnpm check`.

## 3. ciberseguridad
- [x] 3.1 Revisar las acciones nuevas del panel, sobre todo `withdrawFund`.

## 4. qa
- [x] 4.1 Verificar cada escenario de `specs/`; las firmas del admin quedan como no probadas salvo que las haga el usuario.

## 5. deploys
- [x] 5.1 Publicar Worker y Pages con aprobación del usuario: publicado el 2027-01-01 (Worker `cf1f0eca-2bcf-4b63-9fcb-f44ab2c49587`, web `01e74ba`).
