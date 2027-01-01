# Design

## Context
`LivingProduct.register` exige ser el fabricante, pero no que conserve el pasaporte: se puede activar también después de la venta. La tienda puede no ser el fabricante. La activación ya existe en `components/marketplace/LivingActivate.tsx`. No requiere contratos nuevos ni migración.

## Goals / Non-Goals

**Goals:**
- Que nadie compre desde la web un pasaporte sin unidad activada.
- Que una venta ya hecha sin activar sea visible y tenga salida.

**Non-Goals:**
- Impedirlo on-chain: quien llame directamente al contrato puede saltarse la web.

## Decisions
1. **Fuente del estado:** `LivingProduct.getUnit(id).producer`. Distinto de cero significa activada. Solo se exige si `ToKleanCatalog.living()` no es cero, porque si lo fuera el pasaporte iría directo al comprador.
2. **Se bloquea en la web al publicar y al comprar**, no solo se avisa: el daño para el comprador no tiene reversión. Si la lectura falla, no se permite continuar y se ofrece reintentar, igual que `usePassportConflict` en `BuyPanel`.
3. **La comprobación se repite justo antes de firmar la compra.** El estado solo pasa de no activada a activada, así que no puede empeorar.
4. **Tras la venta:** un pasaporte sin unidad cuyo dueño es `LivingProduct` se marca al fabricante como "vendido sin activar". Se reutiliza el mismo formulario.
5. **Alternativa descartada:** ocultar del catálogo las publicaciones afectadas. Exigiría cambios en el backend sin proteger más.

## Risks / Trade-offs
- Que la unidad esté activada no prueba que el QR vaya en el paquete; si no llega, el comprador debe abrir una disputa antes de confirmar. El texto lo dice.
- Un fabricante malintencionado puede registrar una llave propia tras la venta. Solo lo corrige el cambio de contratos.
- **Amenazas a revisar:** que la llave del QR siga únicamente en el fragmento y en memoria.
