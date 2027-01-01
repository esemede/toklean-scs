# Proposal

## Why
Cuatro hallazgos tienen su causa en contratos desplegados, que son inmutables: un pasaporte vendido puede quedar sin dueño efectivo (B1), una propuesta evita el comité con solo declarar otra categoría (B3), una misma evidencia se registra varias veces (B6) y el stock se edita sin comprobar el vigente (B12). La web solo puede mitigarlos.

## What Changes
- **BREAKING** Catálogo V2: fija al publicar si el pasaporte irá a `LivingProduct` o al comprador, y exige el stock esperado al editar.
- Gobernanza V2: exige comité para toda acción salvo `setParams`, sea cual sea la categoría, y fija mínimos a sus parámetros.
- **BREAKING** Árboles, lotes y limpiezas V2: una evidencia de registro acredita una sola vez.
- Se desarrolla y se prueba ahora. **No se publica:** el despliegue necesita un plan propio y otra aprobación del usuario.

**Material o residuo:** lotes de todos los materiales y productos con pasaporte.
**Ley REP:** reduce el doble conteo de evidencias, pero no acredita cumplimiento de metas.
**Fuera de alcance:** desplegar, migrar datos, cambiar ABIs en uso, reemplazo de llaves y detección de fotos parecidas.

## Capabilities

### New Capabilities

Ninguna.

### Modified Capabilities
- `producto-vivo`: destino del pasaporte vendido.
- `marketplace`: edición de stock.
- `token-gobernanza`: aprobación de cumplimiento.
- `impacto-nft`: evidencia de registro única.

## Impact
- `toklean-scs/src/v2/` y `test/v2/`. Nada de lo desplegado, del backend ni de la web cambia.
- Este cambio **no se archiva** hasta desplegar: `openspec/specs/` describe lo que está en uso.
- Mitigaciones publicables ahora: `entrega-producto-vivo` (B1), `integridad-evidencias-gobernanza` (B3 y B6) y `marketplace-edicion-idioma` (B12).
