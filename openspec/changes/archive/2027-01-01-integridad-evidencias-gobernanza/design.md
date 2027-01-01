# Design

## Context
- `uploadEvidence` (`toklean-front/src/services/ipfs.ts`) guarda un JSON con `createdAt` y `actor`, y registra su keccak256. El mismo contenido da cada vez otro hash, de modo que igualar hashes no detecta una foto repetida; las fotos van dentro como `files[].keccak256`.
- `BatchRegistered` trae peso declarado. `StepRecorded` trae etapa y peso de cada paso.
- **Medido el 2027-01-01 en Sepolia:** 0 árboles, 0 ideas, 1 lote, 0 propuestas. El documento de reglas del commit fijado en su URI **sí coincide** con `docHash` (`0xf7f697ec…b311`); lo que falta es que alguien lo compruebe y que el texto deje de decir que nada está desplegado.
- La gobernanza solo tiene `PARAMETERS_ROLE` del staking; no lo tiene en marketplace ni catálogo, ni `MINTER_ROLE` del token.

No requiere contratos nuevos ni migración de datos.

## Goals / Non-Goals

**Goals:**
- Que el usuario pueda distinguir contenido comprobado, alterado e ilegible.
- Que las cifras públicas no cuenten material rechazado o solo declarado.

**Non-Goals:**
- Probar que lo que muestra una evidencia es cierto.

## Decisions
1. **Un solo verificador en `services/ipfs.ts`**: descarga con tope de tamaño y tiempo, calcula keccak256 de los bytes y devuelve coincide, no coincide o no disponible. "No disponible" nunca se presenta como alterado.
2. **Propuestas: comprobación automática** al abrirlas, porque se vota según ese texto. Si no coincide, no se muestra el texto. **Evidencias: a pedido**, con un botón junto al enlace, para no descargar decenas de archivos.
3. **Alcance de evidencias:** controles de árbol, pasos de lote, informe de producto, contenido de idea y eventos de producto vivo. La ficha de la unidad viva no tiene hash on-chain y no lleva el botón.
4. **Reciclado = peso del paso "Procesado" de lotes que no terminaron rechazados.** Equivale a `processedGramsByMaterial` menos los rechazos. Se descartó contar desde el acopio: recolectar no es valorizar. Lo confirma el reciclador en la cadena de custodia, no un auditor independiente, y el texto debe decirlo.
5. **Hash de idea:** documento `toklean.idea/1` con título, categoría, descripción y adjuntos (keccak256, tamaño, tipo y URI), claves ordenadas, texto recortado y en NFC, saltos `\n` y adjuntos ordenados por hash. Sin fecha, autor ni nombres de archivo: la fecha y el autor ya están on-chain. Antes de firmar se consulta `ideaIdByContentHash`. Solo prueba identidad exacta: cambiar una letra da otro hash.
6. **Evidencia repetida:** el panel compara hash del documento y hashes de fotos entre los árboles que ya carga (hasta 100) e informa cuántos no pudo leer. En la consulta de lotes se compara el hash de registro con los demás lotes. Es un aviso: decide el verificador. Las limpiezas no tienen pantalla; no se crea una.
7. **Propuestas ejecutables:** `getProposal` ya entrega destino y datos. Si hay destino y la categoría no es `CenterAdmission` ni `FundAllocation`, se avisa de que no se exigirá comité. El guardián puede cancelarla.
8. **Documento de reglas:** un enlace de GitHub fijado a un commit de 40 caracteres se convierte a su versión en bruto para leer los bytes. Comprobado: responde con CORS abierto. Otros enlaces que no sean IPFS se muestran como no comprobables.
9. **`docs/COMUNIDAD.md` se puede corregir** porque la URI on-chain apunta a un commit fijo. El commit debe seguir existiendo; no reescribir la historia.

## Roles pendientes (B14, solo documentación)
Medido el 2027-01-01: ninguna cuenta de `deployments/11155111.accounts.json` tiene `VERIFIER_ROLE` en `TreeNFT`, `RecyclingIdeaNFT` o `CleanupActionNFT`, ni `ORGANIZER_ROLE`. El admin sí puede concederlos desde `/admin`, sección de roles. Son cuatro transacciones que firma el usuario:

| Contrato | Rol | Cuenta propuesta |
|---|---|---|
| `TreeNFT`, `RecyclingIdeaNFT`, `CleanupActionNFT` | `VERIFIER_ROLE` | Auditor |
| `CleanupActionNFT` | `ORGANIZER_ROLE` | Una cuenta distinta del auditor; la define `wallets` |

El contrato impide que el organizador finalice su propia jornada y que un plantador verifique su árbol.

## Risks / Trade-offs
- Las puertas de enlace públicas de IPFS pueden fallar: saldrá "no disponible" con frecuencia.
- Un tercero puede copiar el hash de una idea antes de que se confirme la transacción del autor; ya ocurre hoy.
- Las ideas registradas con el formato anterior conservan su hash.
- **Amenazas a revisar:** contenido de IPFS hostil (tamaño, tipo, HTML), descargas a hosts arbitrarios y texto de propuesta engañoso.
