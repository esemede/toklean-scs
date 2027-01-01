# Proposal

## Why
Al editar una publicación desde la web se pierden imágenes adicionales, condición, CO2e estimado y certificaciones, y se puede fijar un stock equivocado si hubo ventas mientras tanto. Hay fondos en POR que el panel de retiro no mostraría, un banner cuyo origen no se valida al subirlo y mensajes de error solo en español. Cubre B10, B12 (parte sin contratos) y B13.

## What Changes
- La edición conserva todos los datos de la publicación que el formulario no modifica.
- La edición parte del stock on-chain vigente y se detiene si cambió.
- El panel de retiro muestra también POR.
- El backend rechaza un perfil con banner en un host no permitido, como ya hace con el logo.
- Los errores propios y el aviso de conexión de wallet salen en el idioma elegido.

**Material o residuo:** contenido reciclado y certificaciones declarados por la tienda, que dejan de perderse.
**Ley REP:** sin efecto.
**Fuera de alcance:** editar imágenes, condición o certificaciones desde el formulario; corrección del stock en contrato (`redespliegue-contratos-v2`); traducir errores de bibliotecas de wallet y nombres de estados o materiales.

## Capabilities

### New Capabilities

Ninguna.

### Modified Capabilities
- `marketplace`: edición de publicaciones, retiro en POR y validación del banner.
- `plataforma-web`: errores en el idioma de la interfaz.

## Impact
- `toklean-front`: servicios y componentes del marketplace, hooks con errores fijos, función de subida y textos es/en.
- `toklean-scs/backend`: validación de metadata.
- Sin contratos ni migraciones. Publicable ahora.
