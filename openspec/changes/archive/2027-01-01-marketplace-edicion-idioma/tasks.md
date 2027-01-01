# Tasks

## 1. backend
- [x] 1.1 Incluir `banner` en la validación de hosts de `uploadMetadata` (`backend/src/api/upload.ts`).
- [x] 1.2 Prueba en `backend/test/api.test.ts`; `pnpm check`.

## 2. frontend
- [x] 2.1 Conservar en `editedMetadata` (`src/services/marketplace.ts`) `images`, `condition` y todo `sustainability`; `imageIpfsUri` conserva la ruta tras el CID.
- [x] 2.2 Releer el stock en `editListing` (`src/hooks/useMarketplace.ts`) y ajustar `EditListingForm` (`src/components/marketplace/SellerPanel.tsx`).
- [x] 2.3 Mostrar POR en `WithdrawPanel` (`src/components/marketplace/forms.tsx`).
- [x] 2.4 Crear un error con código y traducirlo en `ErrorText` (`src/components/impact/common.tsx`) y `MarketError` (`src/components/marketplace/common.tsx`).
- [x] 2.5 Sustituir los mensajes fijos en `src/hooks/{useWalletModal,useImpactNft,useProductNft,useMarketplace,useEconomy,useLiving,useGovernance,useVerification}.ts` y `src/services/{tx,ipfs,marketplaceApi,community}.ts`.
- [x] 2.6 Añadir `code` a los errores de `functions/_lib/upload.ts` y traducirlos en el cliente.
- [x] 2.7 Textos en `src/locales/{es,en}.json` con paridad.
- [x] 2.8 Pruebas en `src/__tests__/{marketplaceService,marketplaceUi,ipfsUpload,ipfsClient,i18n}.test.*`; `pnpm check`.

## 3. qa
- [x] 3.1 Verificar cada escenario de `specs/` en español y en inglés.

## 4. deploys
- [x] 4.1 Publicar Worker y Pages con aprobación del usuario: publicado el 2027-01-01 (Worker `cf1f0eca-2bcf-4b63-9fcb-f44ab2c49587`, web `01e74ba`).
