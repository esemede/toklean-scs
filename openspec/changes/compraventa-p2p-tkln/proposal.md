# Proposal

## Why
Hoy solo venden tiendas aprobadas por el comité y el catálogo mezcla productos nuevos, servicios y usados. El usuario quiere una **compraventa de bienes muebles usados** abierta a cualquier wallet, pagada en TKLN, y una forma de cambiar pesos chilenos por TKLN. Reutilizar un objeto evita que se convierta en residuo antes de tiempo, y ese es el vínculo con la economía circular.

**Hecho que condiciona el diseño:** en los contratos, el único que emite TKLN de forma automática es el faucet (50 por wallet cada 24 h). El staking y la comunidad emiten REC, y las compras con pasaporte emiten POR. Aparte del faucet, solo se reciben TKLN de quien ya los tiene o de una cuenta con `MINTER_ROLE`.

## Decisiones del usuario (2027-01-01)
1. Intercambio P2P con escrow en la cadena: el contrato retiene TKLN y los pesos van por transferencia directa entre las partes. ToKlean nunca recibe pesos. No hay pool con CLP.
2. Vende cualquier wallet, sin aprobación previa. ToKlean no distingue persona de tienda.
3. Prototipo en Sepolia con **pesos simulados**. Nadie transfiere dinero real.

## What Changes

**Fase 1: compraventa de usados**
- **BREAKING** Cualquier wallet no suspendida publica. Desaparecen la postulación y la aprobación; queda la suspensión con motivo.
- Solo se paga en TKLN. Se publican bienes usados y productos circulares con pasaporte (con o sin NFT con QR); salen los servicios y lo nuevo sin pasaporte.
- Declaración del vendedor, lista de artículos prohibidos, denuncias, moderación pública y reputación resistente a cuentas coludidas.
- Canal privado cifrado para la dirección de entrega, el seguimiento y las pruebas de una disputa, que hoy irían a la cadena en texto público.

**Fase 2: intercambio P2P de TKLN por CLP simulados**
- Contrato nuevo `P2PEscrow`: ofertas de venta y de compra, llenado parcial, límites, plazos, disputa y árbitro. Rechaza redes principales.
- Banco simulado: cuentas y transferencias ficticias generadas por el sistema, con casos de fraude para probar.
- Precio de referencia informativo, calculado con operaciones cerradas.

**Fase 3: dinero real. No se autoriza aquí.** Exige otra propuesta y cumplir la lista de bloqueos de `design.md`.

**Material o residuo:** textiles, muebles, electrónica que funciona, libros, juguetes, herramientas y otros bienes reutilizables. Se excluyen residuos peligrosos, pilas y baterías sueltas o dañadas.

**Ley REP:** la reutilización ocurre antes de que exista un residuo. Una venta de usados no acredita valorización ni metas, y ToKlean no cumple la Ley REP por ningún productor.

**Fuera de alcance:** dinero real; verificación de identidad; pool AMM; otras monedas o países; transferencia de las participaciones 90/10 junto con la reventa de un producto vivo; chat libre; app móvil; migrar pedidos o reputación.

## Capabilities

### New Capabilities
- `intercambio-p2p`: ofertas, operaciones con escrow, disputas, antifraude y precio de referencia.
- `canal-privado`: datos cifrados entre las partes de un pedido u operación.

### Modified Capabilities
- `marketplace`: venta abierta, TKLN como único pago, artículos admitidos, moderación y reputación.
- `administracion-roles`: suspensión y moderación en lugar de aprobación de comercios.
- `plataforma-web`: subida de publicaciones sin aprobación y avisos del prototipo.
- `nft-producto-qr`: ediciones de cualquier wallet no suspendida.

## Impact
- **Contratos nuevos:** `OpenSellerRegistry` (fase 1) y `P2PEscrow` (fase 2). `ToKleanCatalogV2` y `ToKleanMarketplace` se usan **sin cambiar su código**, solo con otro registro. Se redespliegan también `ProductImpact` y `ProductNFT`.
- **Depende de** `redespliegue-contratos-v2`: el catálogo V2 se despliega una sola vez, con el registro nuevo. Ese cambio se archiva antes que este.
- **Backend:** índice, esquema de publicación, moderación, canal privado, banco simulado y tablas D1 nuevas.
- **Frontend:** `/marketplace`, página nueva del intercambio y `/admin`, en español e inglés.
- **Legal y tributario:** ninguna pantalla dirá que la venta está exenta de impuestos. Ver `design.md`.
- Cada despliegue necesita su propia aprobación del usuario.
