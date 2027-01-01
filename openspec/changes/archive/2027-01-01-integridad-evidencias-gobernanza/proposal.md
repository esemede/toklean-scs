# Proposal

## Why
ToKlean promete evidencias comprobables, pero la web no las comprueba: no compara el contenido de IPFS con el hash on-chain, suma como reciclado lo solo declarado o rechazado, genera un hash distinto para una misma idea y no avisa de evidencias repetidas ni de propuestas ejecutables sin revisión del comité. Cubre B5, B7, B8 y B11, mitiga B3 y B6, y documenta B14.

## What Changes
- Comprobación del contenido contra su hash en propuestas, evidencias y documento de reglas.
- El contador de material reciclado y su CO2e estimado usan solo lotes procesados y no rechazados; lo declarado se muestra aparte.
- Una idea con el mismo contenido produce siempre el mismo hash, sea quien sea su autor.
- El panel del verificador enlaza la evidencia del árbol y avisa si se repite.
- Una propuesta con acción ejecutable muestra su destino y avisa si el contrato no exigirá comité.
- Se corrigen los documentos que dicen que los contratos comunitarios no están desplegados y se documentan los roles pendientes.

**Material o residuo:** todos los de los lotes; el peso que cuenta es el de salida del reciclador.
**Ley REP:** los kilos no acreditan metas de ningún productor; el reciclador no está verificado como gestor autorizado.
**Fuera de alcance:** impedir on-chain evidencias repetidas o propuestas sin comité (`redespliegue-contratos-v2`), detección de fotos parecidas, conceder roles y publicar una versión 2 de las reglas.

## Capabilities

### New Capabilities

Ninguna.

### Modified Capabilities
- `plataforma-web`: comprobación de contenido contra el hash on-chain.
- `impacto-nft`: contadores, hash de ideas y aviso de evidencia repetida.
- `token-gobernanza`: descripción comprobada y aviso de acción ejecutable.
- `comunidad`: comprobación del documento de reglas.

## Impact
- `toklean-front`: servicios de impacto e IPFS, hooks, paneles y textos es/en.
- Documentos de `toklean-scs`. Sin contratos ni backend. Publicable ahora.
- El total de material reciclado puede bajar al publicarse; es la corrección, no una pérdida de datos.
