# Tasks

Los detalles de 1.x y 2.x están en el hallazgo reservado. No describirlo en código, commits ni PR.

## 1. backend
- [x] 1.1 Aplicar en `backend/src/api/upload.ts` la corrección del hallazgo reservado.
- [x] 1.2 Añadir el límite por origen de red a `/v1/media` y `/v1/metadata`, reutilizando `RateLimiter` e `ipKey` de `backend/src/auth.ts` (se instancian en `backend/src/api/router.ts`).
- [x] 1.3 Pruebas en `backend/test/api.test.ts`; `pnpm check`, `pnpm check:alignment` y `pnpm worker:release --dry-run`.

## 2. frontend
- [x] 2.1 Aplicar en `functions/_lib/upload.ts` los límites por cuenta y por origen de red, con respuesta 429 y `retry-after`.
- [x] 2.2 Pruebas en `src/__tests__/ipfsUpload.test.ts`, incluido un registro normal con varias fotos; `pnpm check`.

## 3. ciberseguridad
- [ ] 3.1 Revisar 1.x y 2.x contra el hallazgo reservado e informar por canal reservado si queda un bloqueador.

## 4. qa
- [ ] 4.1 Verificar cada escenario de `specs/` con pruebas automáticas, sin pruebas de carga contra producción.

## 5. deploys
- [ ] 5.1 Publicar Worker y Pages con aprobación del usuario y comprobar una subida normal en cada ruta.
