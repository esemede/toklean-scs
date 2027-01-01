# Design

## Context
Los destinos del panel salen de `ADMIN_TARGET_KEYS` (`toklean-front/src/config/contracts.ts`) y las acciones de `src/services/admin.ts`. Las direcciones de ambos contratos ya están en los despliegues. El admin tiene `DEFAULT_ADMIN_ROLE` en los dos (medido el 2027-01-01). El ranking estaba vacío en esa fecha, así que el efecto es preventivo. No requiere contratos nuevos ni migración.

## Goals / Non-Goals

**Goals:**
- Cubrir todas las funciones administrativas de los dos contratos con las mismas protecciones del panel.
- Ranking sin cuentas de prueba y con estados correctos.

**Non-Goals:**
- Cambiar las confirmaciones existentes.

## Decisions
1. **Roles:** `ProductNFT` tiene `DEFAULT_ADMIN_ROLE` y `PAUSER_ROLE`; `ProductImpact`, solo `DEFAULT_ADMIN_ROLE` y no tiene pausa propia.
2. **Acciones y límites del contrato:** `ProductNFT.setRewardShare` de 0 a 5.000 bps, `ProductNFT.withdrawFund` y `ProductImpact.setCo2eFactor` de 0 a 10.000 g/kg. Se releen los campos modificados.
3. **`withdrawFund` mueve fondos:** exige `CONFIRMAR`, igual que `mint`, y usa los topes de monto de la interfaz. Para `setCo2eFactor` se avisa de que el factor es estimado y no verificado.
4. **El ranking se filtra antes de ordenar**, para que las posiciones sean correlativas. Se filtra en el servidor con la lista ya existente. `GET /v1/community/points/:address` no cambia.
5. **Estado `voided` nuevo en la API**, en vez de reutilizar `revoked`: la interfaz traduce `revoked` como "Desafiada". Una interfaz anterior lo muestra como "Sin estado", que es lo actual, así que el orden de publicación no importa.

## Risks / Trade-offs
- Excluir cuentas hace que el ranking no se reproduzca solo con los eventos: la especificación lo declara y los puntos on-chain no cambian.
- **Amenazas a revisar:** destino fijo por configuración, confirmación de `withdrawFund` y protección del último administrador en los contratos nuevos.
