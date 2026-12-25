# ABIs completos (Sepolia 11155111)

Un archivo por contrato, generado de los artefactos de Foundry (`out/`) a partir de `deployments/11155111.json`. `index.json` lista dirección y nº de funciones.

**Uso en Etherscan (contratos sin verificar):** abre `https://sepolia.etherscan.io/address/<dirección>#writeContract`, pulsa *Add Custom ABI* (o *Write Contract → Custom ABI*), pega el contenido **completo** del JSON del contrato y guarda. No uses "Magic fill": adivina el ABI de otro contrato.
**Antes de confirmar en MetaMask:** comprueba que el destinatario es la dirección esperada y que el selector (primeros 4 bytes del *Hex data*) es el de la función que quieres.

Aviso: `TreeNFT`, `RecyclingIdeaNFT`, `RecyclingBatchNFT` y `CleanupActionNFT` son contratos **reutilizados** (desplegados antes); sus ABIs salen del código actual y deben contrastarse si dudas.
Regenerar tras cada despliegue (ver `docs/GUIA-PROYECTO.md`).
`ProductImpact` y `ProductNFT` aún no están desplegados: su ABI está aquí para el frontend y no figuran en `index.json`.
