# Proposal

## Why
Ante un incidente, el administrador no puede pausar `ProductNFT` desde `/admin`, ni gestionar sus roles o los de `ProductImpact`, porque esos contratos no figuran en el panel. Además, el ranking público puede mezclar cuentas de prueba con comercios reales, y una atestación anulada aparece "sin estado". Cubre B4 y B9.

## What Changes
- `/admin` incorpora `ProductNFT` y `ProductImpact`: roles, pausa de `ProductNFT` y sus tres funciones administrativas existentes.
- El ranking excluye las cuentas de `HIDDEN_ACCOUNTS`.
- Una atestación anulada se informa como anulada, distinta de una impugnada.

**Material o residuo:** ninguno en particular; los factores de `ProductImpact` son por material y estimados.
**Ley REP:** sin efecto.
**Fuera de alcance:** publicar reglas, atestar o impugnar desde el panel, `setCriteria`, y ocultar atestaciones o alertas de cuentas de prueba.

## Capabilities

### New Capabilities

Ninguna.

### Modified Capabilities
- `administracion-roles`: contratos y acciones que cubre el panel.
- `comunidad`: cuentas excluidas del ranking y estado de una atestación anulada.

## Impact
- `toklean-front`: configuración y servicios de administración, página de comunidad y textos.
- `toklean-scs/backend`: servicio y rutas de comunidad.
- Sin contratos ni migraciones. Publicable ahora.
