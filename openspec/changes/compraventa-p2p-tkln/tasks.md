# Tasks

## 0. Decisiones previas
- [x] 0.1 Usuario: aprobada con las opciones recomendadas (fases 1 y 2, en la rama, sin desplegar). Árbitros y N2 se deciden antes de desplegar.
- [ ] 0.2 `cumplimiento`: leer el texto vigente de las fuentes citadas, validar la lista de artículos prohibidos, los avisos y la retención de datos; preparar las preguntas para el abogado.

## 1. Fase 1 · contratos
- [x] 1.1 `src/v2/OpenSellerRegistry.sol`: venta abierta, perfil opcional, suspensión con motivo, ventas y valoraciones, con las funciones que usan catálogo, marketplace y `ProductImpact`.
- [x] 1.2 Ejecutar las suites de catálogo V2, marketplace, `ProductNFT` e invariantes con el registro nuevo, sin cambiar el código de esos contratos.
- [x] 1.3 Script de despliegue de la fase 1: cableado, `setAcceptedPayment(2, false)` y cesión de roles; prueba que compruebe el estado final.
- [x] 1.4 `forge test`, `forge fmt --check`, `forge build --sizes` y gas de creación medido en Sepolia de los cinco contratos.

## 2. Fase 1 · backend
- [x] 2.1 Esquema `toklean.listing/2` con tipo, condición, defectos, declaración y versión de las reglas; seguir leyendo `listing/1` de la V1.
- [x] 2.2 Indexar `OpenSellerRegistry`; subir publicaciones sin aprobación y rechazar wallets suspendidas.
- [x] 2.3 Filtro de artículos, denuncias, moderación, apelación y registro público; tablas D1.
- [x] 2.4 Reputación por contrapartes distintas, excluyendo pares recíprocos y cuentas ocultas.
- [x] 2.5 Canal privado: clave `TRADE_DATA_KEY`, firmas de un solo uso, permisos leídos de la cadena, acceso del árbitro registrado, límites y borrado programado.
- [x] 2.6 `pnpm check`, `pnpm check:alignment` y `pnpm worker:release --dry-run`; medir CPU y tamaño de fila con 3 imágenes. Medido en workerd local (3 imágenes de 500 KB, una fila por imagen): fila ~683 KB (tope D1 2 MB); con el base64 nativo de workerd, tiempo de reloj local ~5 ms al cifrar una, ~16 ms al leer 3 y ~28 ms al leer 6 (incluye ~6 ms de HTTP): la lectura puede superar los 10 ms de CPU del plan gratuito; medir en Cloudflare antes de publicar.

## 3. Fase 1 · frontend
- [x] 3.1 Publicar sin postular: formulario de usado o circular, declaración, reglas y aviso tributario.
- [x] 3.2 Precios solo en TKLN; filtros por condición; ficha con cifras de reputación y declaración del vendedor.
- [x] 3.3 Entrega en mano o envío, datos privados, referencias neutras en la cadena y avisos de plazos.
- [x] 3.4 Denunciar, ver el motivo de una moderación y apelar; `/admin` con moderación y suspensión.
- [x] 3.5 Lectura y reclamo de NFT de la V1. Textos en es y en, accesibilidad y `pnpm check`.

## 4. Fase 1 · ciberseguridad
- [ ] 4.1 Revisar registro, permisos de moderación, canal privado, manejo de claves y fugas en cadena, IPFS, logs y analítica.

## 5. Fase 1 · qa, wallets, deploys y cierre
- [ ] 5.1 `qa`: cada escenario de `marketplace`, `canal-privado`, `administracion-roles`, `plataforma-web` (fase 1) y `nft-producto-qr`, con prueba y evidencia.
- [ ] 5.2 `wallets`: cuentas de moderador, apelación y árbitro, todas distintas; verificar con `hasRole`.
- [ ] 5.3 Usuario: aprobar el despliegue de la fase 1 junto con el catálogo V2.
- [ ] 5.4 `deploys`: inventario, pausa y cierre de la V1, despliegue, verificación y vuelta atrás según `design.md`.
- [ ] 5.5 `qa`: recorrido en Sepolia con wallet real: publicar, comprar, entregar, disputar, denunciar y suspender.

## 6. Fase 2 · contratos
- [x] 6.1 `src/v2/P2PEscrow.sol` según `design.md`: ofertas, operaciones, compromisos, límites, disputas, escalamiento, pausa y retiros.
- [x] 6.2 Pruebas por escenario, fuzz de montos e invariante de saldo; wallets que rechazan tokens y reentrada.
- [x] 6.3 Medir tamaño y gas. Si supera 9.000 bytes o 15.100.000 de gas, detenerse e informar para dividir el diseño.

## 7. Fase 2 · backend
- [x] 7.1 Indexar ofertas y operaciones; API con filtros, historial y precio de referencia.
- [x] 7.2 Cuentas ficticias, cartola simulada y los cinco casos de transferencia; rechazar números de operación repetidos.
- [x] 7.3 Datos de cobro y comprobantes en el canal privado, con compromiso comprobable por el cliente.

## 8. Fase 2 · frontend
- [x] 8.1 Página del intercambio: ofertas, crear, tomar, pagar, liberar, cancelar, disputar y retirar.
- [x] 8.2 Aviso permanente de pesos simulados, comparación con el compromiso, código de referencia y advertencias antifraude.
- [x] 8.3 Panel de disputas para ambos árbitros. Textos en es y en, accesibilidad y `pnpm check`.

## 9. Fase 2 · ciberseguridad
- [ ] 9.1 Auditar `P2PEscrow` (no el autor) y repetir la tabla de fraude como ataques.

## 10. Fase 2 · qa, deploys y cierre
- [ ] 10.1 `qa`: cada escenario de `intercambio-p2p` y los de fase 2 de `plataforma-web`, con los cinco casos de transferencia y ambos lados de la oferta.
- [ ] 10.2 Usuario: aprobar el despliegue de la fase 2.
- [ ] 10.3 `deploys` y `wallets`: desplegar, verificar roles separados y que `P2PEscrow` no tenga roles en el token.
- [ ] 10.4 `qa`: recorrido en Sepolia con dos wallets reales.
- [ ] 10.5 `experto-circular`: archivar después de `redespliegue-contratos-v2`, y actualizar el documento técnico y el mapa del proyecto.

## 11. Fase 3 · dinero real (bloqueada)
- [ ] 11.1 No iniciar. Requiere otra propuesta, con los ocho bloqueos de `design.md` cumplidos y aprobación explícita del usuario.
