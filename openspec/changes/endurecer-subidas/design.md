# Design

## Context
Hay dos rutas de subida: la función de Pages para evidencias y el Worker para imágenes y metadata del marketplace. Ambas exigen firma de wallet. No requiere contratos nuevos ni migración de datos.

## Goals / Non-Goals

**Goals:**
- Límites por cuenta y por origen de red en las dos rutas.
- Uso normal sin cambios: un registro con varias fotos se completa sin repetir firmas.

**Non-Goals:**
- Un contador global exacto entre instancias.

## Decisions
1. **Reutilizar el patrón existente** (ventana deslizante en memoria y clave por red de `backend/src/auth.ts`) en vez de añadir una dependencia. La función de Pages vive en otro repositorio, así que lleva su propia copia mínima.
2. **Sin almacenamiento nuevo.** Persistir el contador (D1 o KV) exige que el usuario cree un enlace en Cloudflare. Queda como mejora si las mediciones lo justifican.
3. **Los valores y los casos de prueba de seguridad** los entrega el orquestador por canal reservado. Si este documento no basta para implementar algo, se pregunta; no se escribe aquí.

## Risks / Trade-offs
- Los límites en memoria son por instancia: reducen el abuso, no lo eliminan. Se complementan con reglas de la plataforma, que decide y configura el usuario.
- Un límite por red puede afectar a varias personas detrás de una misma conexión; el valor debe ser holgado.
- **Amenazas a revisar por `ciberseguridad`:** las del hallazgo reservado y el crecimiento de memoria del limitador.
