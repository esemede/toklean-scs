# Tasks

## 1. frontend
- [x] 1.1 Añadir en `src/hooks/useLiving.ts` una lectura ligera del estado de activación (`living()` del catálogo y `getUnit`).
- [x] 1.2 En `ListingForm` (`src/components/marketplace/forms.tsx`), impedir publicar un pasaporte no activado e indicar quién debe activarlo.
- [x] 1.3 En `src/components/marketplace/BuyPanel.tsx`, impedir la compra si no está activado o no se puede comprobar, y repetir la comprobación antes de firmar.
- [x] 1.4 En `src/components/marketplace/LivingActivate.tsx`, señalar los pasaportes ya vendidos sin activar.
- [x] 1.5 En `src/components/marketplace/OrderCard.tsx`, mostrar al comprador de un pedido completado con pasaporte si puede reclamar o si falta la activación, con enlace a `/living/<id>`.
- [x] 1.6 Corregir en `src/locales/{es,en}.json` `market.passport.body` y `market.form.linkProductHint`, y en `src/locales/admin/{es,en}.json` `nftToBuyer`; buscar otros textos equivalentes.
- [x] 1.7 Pruebas en `src/__tests__/marketplaceUi.test.tsx`; `pnpm check`.

## 2. qa
- [x] 2.1 Volver a medir en Sepolia, antes de publicar, que ningún pasaporte en custodia de `LivingProduct` carezca de unidad activada.
- [x] 2.2 Verificar cada escenario de `specs/` y registrar lo que no se pudo probar con wallet real.

## 3. deploys
- [x] 3.1 Publicar Pages con aprobación del usuario: publicado el 2027-01-01 (`01e74ba`).
