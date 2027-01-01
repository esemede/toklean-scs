# Proposal

## Why
Las evidencias y las imágenes sostienen la trazabilidad de ToKlean y se guardan en un servicio de almacenamiento compartido. Las rutas de subida deben tener límites de uso claros, comunes y comprobables.

## What Changes
- Las dos rutas de subida aplican límites de uso por cuenta y por origen de red, con una respuesta 429 uniforme.
- No cambian los tipos de archivo, los tamaños, la autorización con wallet ni la experiencia de un uso normal.

Atiende el punto de seguridad que `docs/DOCUMENTO-TECNICO.md` deja fuera del repositorio. El detalle se comparte por canal reservado y no debe copiarse a este cambio, a los commits ni al PR hasta que la corrección esté publicada.

**Material o residuo:** ninguno en particular; afecta a las evidencias de todos.
**Ley REP:** sin efecto.
**Fuera de alcance:** exigir rol para subir, cuotas de pago, cambiar de proveedor IPFS y moderación de contenido.

## Capabilities

### New Capabilities

Ninguna.

### Modified Capabilities
- `plataforma-web`: añade límites de uso comunes a las rutas de subida.

## Impact
- `toklean-front/functions/` (función de Pages) y `toklean-scs/backend/src/api/`, con sus pruebas.
- Sin contratos, migraciones ni cambios de formato. Publicable ahora.
