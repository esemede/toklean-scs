# Interfaz de los contratos para backend y frontend

Estado: implementado y probado en la rama; **nada desplegado**. Si este texto y el código difieren, manda el código.

## ABIs
Generadas desde `out/`; no se editan a mano. Las anteriores no cambian.

| Contrato | Backend (`backend/src/generated/abis.ts`) | Web (`toklean-front/src/abi/impact`) |
|---|---|---|
| `OpenSellerRegistry` | `openSellerRegistryAbi` | `openSellerRegistryAbi` |
| `ToKleanCatalogV2` | `toKleanCatalogV2Abi` | `toKleanCatalogV2Abi` |
| `P2PEscrow` | `p2PEscrowAbi` | `p2PEscrowAbi` |

`ToKleanMarketplace`, `ProductImpact` y `ProductNFT` se redespliegan con el mismo código: usan sus ABIs actuales. Si cambia un contrato: `forge build`, `cd backend && pnpm abis` y `make abis`.

## Direcciones
`script/DeployCompraventa.s.sol` agrega estas claves a `deployments/<chainId>.json` sin tocar las de la V1: `OpenSellerRegistry`, `ToKleanCatalogV2`, `ToKleanMarketplaceV2`, `ProductImpactV2`, `ProductNFTV2` y `compraventaStartBlock`. En las tres que repiten nombre, `V2` indica la dirección nueva, no otro código. Los esquemas y `check:alignment` todavía no las conocen. `script/DeployP2P.s.sol` (fase 2) agrega `P2PEscrow` y `p2pStartBlock`.

## Cambios tras la auditoría (2027-01-01)
| Antes | Ahora | Afecta a |
|---|---|---|
| `takeOffer(offerId, clp, payoutCommitment)` | **`takeOffer(offerId, clp, expectedTkln, payoutCommitment)`** | web |
| `unpaidTrades(address)`, `maxUnpaidTrades()` | **`openTrades(address)`, `maxOpenTrades()`**; cuentan hasta que la operación termina; valor inicial 5 | web (`/admin`) |
| `cancelExpired` desde `deadline` | desde **`deadline + 1800`** | web y avisos |
| el árbitro resuelve de inmediato | desde **`deadline - 1036800`** (48 h de la disputa) | panel de disputas |
| — | `rulesFrom(address)`: desde cuándo puede resolver una cuenta nombrada después del despliegue | panel de disputas |
| — | error `UnexpectedAmount()` | web |
| cancelar no reponía la oferta de compra | la repone si sigue abierta | índice: releer `getOffer` en todo `Cancelled` |
| lista de redes prohibidas | sólo 11155111 y 31337 | — |
| POR de 10 % por defecto en la fase 1 | **0**, sin `MINTER_ROLE`: `PorRewarded` no se emite | web: no prometer POR por comprar |

Las firmas de los eventos no cambian. Los argumentos de `setLimits` y `LimitsUpdated` cambian de nombre, no de tipo.

## Convenciones
- TKLN es el id 1 del token y tiene 18 decimales. El contrato desplegado lo llama `TKN`.
- Los ids empiezan en 1; 0 no existe. Los tiempos van en segundos.
- Los enum llegan como número, en el orden de las tablas.
- Las URI llevan de 1 a 256 bytes y **nunca** datos personales.

---

## Fase 1: `OpenSellerRegistry`

| Función | Quién | Nota |
|---|---|---|
| `updateProfile(string profileURI)` | cualquier wallet no suspendida | opcional; no hace falta para vender |
| `setSuspended(address account, bool suspended, string reasonURI)` | `MERCHANT_ADMIN_ROLE` | motivo obligatorio también al reintegrar; nadie decide sobre su propia wallet |
| `isApproved(address) → bool` | vista | **significa "no suspendida"**, no "verificada" |
| `getMerchant(address) → Merchant` | vista | misma forma que en la V1 |
| `ratingOf(address) → (uint256 average100, uint256 count)` | vista | se puede inflar: no mostrarlo como puntaje |
| `recordSale`, `recordRating` | `MARKETPLACE_ROLE` | sólo el marketplace |

`Merchant { status, completedSales, ratingCount, ratingSum, since, profileHash }`
- `status` sólo vale **2 `Approved`** o **4 `Suspended`**. Una wallet sin actividad da 2.
- `since` es el primer perfil o la primera venta; 0 = sin actividad.
- `profileHash` es `keccak256` de la URI; 0 = sin perfil.

| Evento | Cambio respecto de la V1 |
|---|---|
| `MerchantApplied(address indexed merchant, string profileURI)` | igual; ahora significa "perfil creado o cambiado" |
| `MerchantSuspended(address indexed merchant, bool suspended, address indexed by, string reasonURI)` | **topic distinto**: agrega `reasonURI` |
| `SaleRecorded(address indexed merchant, uint32 completedSales)` | igual |
| `Rated(address indexed merchant, uint8 score)` | igual |

Ya no existen `applyAsMerchant`, `reviewMerchant`, `MerchantReviewed`, `NotMerchant`, `NotPending` ni `AlreadyRegistered` en el registro.

Errores: `ZeroAddress()`, `InvalidUri()`, `InvalidScore(uint8)`, `AccountSuspended(address)`, `NotSuspended(address)`, `SelfReview()`.

**Vendedores sin perfil:** pueden no emitir ningún evento del registro antes de publicar. El índice debe crear al vendedor desde `ListingCreated`.

### Catálogo y marketplace con este registro
- `createListing` y `createEdition` de una wallet suspendida revierten con `NotMerchant(address)`; comprarle, con `ListingNotAvailable(uint256)`.
- Publicar con el id de pago 2 revierte con `PaymentNotAccepted(2)`.
- `createListing(kind, paymentId, price, stock, metadataURI, hasProduct, productTokenId, expectLiving)` y `updateListing(listingId, price, expectedStock, stock, metadataURI)` llevan parámetros nuevos respecto del catálogo V1.
- El contrato acepta servicios, metadata antigua y artículos ocultos: filtrarlos es tarea del índice.
- Referencias en la cadena: `markShipped(id, "toklean:entrega/<id>")` y `openDispute(id, "toklean:disputa/<categoría>")`.

---

## Fase 2: `P2PEscrow`

### Enumeraciones
| | 0 | 1 | 2 | 3 | 4 | 5 |
|---|---|---|---|---|---|---|
| `Side` | `Sell` | `Buy` | | | | |
| `OfferStatus` | `Active` | `Paused` | `Closed` | | | |
| `TradeStatus` | `AwaitingPayment` | `Paid` | `Disputed` | `Released` | `Cancelled` | `Resolved` |

Los estados 0 a 2 de una operación están abiertos; 3 a 5 son finales.

### Estructuras
`getOffer(uint256) → Offer`
| Campo | Tipo | Nota |
|---|---|---|
| `maker` | address | |
| `side`, `status` | uint8 | |
| `paymentWindow` | uint32 | 1.800 a 86.400 segundos |
| `remaining` | uint128 | TKLN (wei) por tomar. Puede ser 0 con la oferta `Active`: mostrarla como agotada |
| `priceMilli` | uint96 | milésimas de peso por TKLN entero (1.000 pesos = `1000000`) |
| `minClp`, `maxClp` | uint64 | pesos enteros |
| `payoutCommitment` | bytes32 | 0 en ofertas de compra |

`getTrade(uint256) → Trade`
| Campo | Tipo | Nota |
|---|---|---|
| `buyer`, `seller` | address | el comprador es quien paga pesos |
| `clp` | uint64 | pesos enteros pactados |
| `status` | uint8 | |
| `deadline` | uint64 | en 0 y 1, límite para pagar; en `Disputed`, desde cuándo puede actuar el escalamiento (el árbitro, 12 días antes) |
| `tkln` | uint128 | wei retenidos |
| `offerId` | uint128 | |
| `payoutCommitment` | bytes32 | siempre presente |
| `receiptCommitment` | bytes32 | 0 hasta `markPaid` |

### Ofertas
| Función | Quién | Condiciones |
|---|---|---|
| `createOffer(uint8 side, uint128 amount, uint96 priceMilli, uint64 minClp, uint64 maxClp, uint32 paymentWindow, bytes32 payoutCommitment) → offerId` | no suspendida | `Sell` deposita `amount` y exige compromiso; `Buy` no deposita y exige compromiso **0** |
| `takeOffer(uint256 offerId, uint64 clp, uint256 expectedTkln, bytes32 payoutCommitment) → tradeId` | no suspendida, distinta del creador | sobre `Sell`: compromiso **0**; sobre `Buy`: quien toma deposita y manda su compromiso |
| `setOfferPaused(uint256 offerId, bool paused)` | creador | |
| `closeOffer(uint256 offerId)` | creador | definitivo; acredita lo no tomado |

`tkln = clp * 10^21 / priceMilli`, hacia abajo (división entera con `bigint`). `expectedTkln` es ese mismo valor exacto, calculado con la oferta **que se mostró al usuario**; no releerla justo antes de firmar, porque anularía la protección. Quien deposita necesita antes `token.setApprovalForAll(p2p, true)`.

### Operaciones
| Función | Quién | Desde | Hacia |
|---|---|---|---|
| `markPaid(uint256 tradeId, bytes32 receiptCommitment)` | comprador | 0 | `Paid` |
| `release(uint256 tradeId)` | vendedor | 0, 1, 2 | `Released`; todo al comprador |
| `cancelTrade(uint256 tradeId)` | comprador | 0, 1, 2 | `Cancelled` |
| `cancelExpired(uint256 tradeId)` | cualquiera, con `block.timestamp >= deadline + 1800` | 0 | `Cancelled` |
| `openDispute(uint256 tradeId)` | comprador o vendedor | 1 | `Disputed` |
| `resolve(uint256 tradeId, uint256 buyerBps, string rulingURI)` | `ARBITER_ROLE` desde `deadline - 1036800` (48 h); `ESCALATION_ROLE` desde `deadline` (14 días); ambos, además, desde `rulesFrom(cuenta)` | 2 | `Resolved` |
| `withdraw(address account)` | cualquiera; paga a `account` | | |

Al cancelar, los TKLN vuelven a `remaining` si la oferta es de venta y no está cerrada. En otro caso pasan a `claimable[seller]`. En una oferta de compra abierta ocurren ambas cosas: se repone `remaining` (es el monto buscado, no un depósito) y los TKLN van a `claimable[seller]`.

Otras vistas: `offerCount()`, `tradeCount()`, `claimable(address)`, `openTrades(address)`, `maxClpPerTrade()`, `maxOpenTrades()`, `rulesFrom(address)`, `paused()`, `token()`, `registry()`, `hasRole(bytes32,address)`.

Administración: `setLimits(uint64 maxClpPerTrade, uint32 maxOpenTrades)` con `PARAMETERS_ROLE`; `pause()` y `unpause()` con `PAUSER_ROLE`.

### Eventos
Dicen **qué cambió**; el detalle se relee del contrato.

| Evento | Qué releer |
|---|---|
| `OfferCreated(uint256 indexed offerId, address indexed maker, uint8 side, uint256 amount)` | `getOffer`; `amount` es el monto inicial y **sólo está aquí** |
| `OfferStatusChanged(uint256 indexed offerId, uint8 status)` | `getOffer` |
| `TradeOpened(uint256 indexed tradeId, uint256 indexed offerId, address indexed buyer, address seller, uint256 tkln)` | `getTrade` y `getOffer(offerId)` |
| `TradeStatusChanged(uint256 indexed tradeId, uint8 status, address indexed by)` | `getTrade`; con `Cancelled`, también `getOffer(trade.offerId)` |
| `DisputeResolved(uint256 indexed tradeId, uint256 buyerBps, string rulingURI)` | reparto y acta, que **sólo están aquí**; va tras el `TradeStatusChanged` con `Resolved` |
| `Withdrawn(address indexed account, uint256 amount)` | `claimable(account)` |
| `LimitsUpdated(uint64 maxClpPerTrade, uint32 maxOpenTrades)` | límites |

No hay evento propio de pago, liberación, cancelación ni disputa: se distinguen por `status`. La hora de cada cambio es la del bloque.

`seller` no está indexado en `TradeOpened`. El historial de una wallet sale del índice, no de filtrar logs.

### Errores
Ninguno lleva argumentos salvo `MainnetNotAllowed(uint256 chainId)`.

| Error | Cuándo |
|---|---|
| `AccountSuspended` | quien crea, quien toma o el creador de la oferta está suspendido |
| `ZeroAmount` | monto o precio 0, o los pesos no alcanzan para 1 wei |
| `InvalidLimits` | mínimo 0, mínimo > máximo, sobre el límite global o pesos fuera de rango |
| `InvalidWindow` | plazo fuera de 30 minutos a 24 horas |
| `InvalidCommitment` | falta un compromiso, o sobra donde debe ir 0 |
| `OfferNotAvailable` | oferta pausada o cerrada |
| `InsufficientOffer` | se piden más TKLN de los disponibles |
| `UnexpectedAmount` | `expectedTkln` no es el monto exacto: volver a mostrar la oferta |
| `SelfTrade` | el creador toma su oferta |
| `TooManyOpenTrades` | el **comprador** ya tiene el máximo sin terminar; en ofertas de compra es el creador |
| `InvalidTradeStatus` | la acción no vale en ese estado |
| `TooEarly` | falta la gracia de 30 minutos, las 48 h del árbitro, los 14 días del escalamiento o la espera de una cuenta recién nombrada |
| `NotMaker`, `NotBuyer`, `NotSeller`, `NotParty` | cuenta equivocada |
| `ArbiterIsParty` | quien resuelve es comprador o vendedor |
| `InvalidBps`, `InvalidUri` | reparto sobre 10.000 o acta inválida |
| `UnknownOffer`, `UnknownTrade` | id inexistente |
| `RoleConflict` | la cuenta reuniría `ARBITER_ROLE` y `ESCALATION_ROLE` |
| `NothingToWithdraw`, `DirectTransferNotAllowed`, `ZeroAddress` | |

De OpenZeppelin: `EnforcedPause()` y `AccessControlUnauthorizedAccount(address,bytes32)`. Del token, al depositar: `ERC1155MissingApprovalForAll` y `ERC1155InsufficientBalance`.

### Compromisos
El contrato sólo exige que no sean cero; **no conoce el formato**. Backend y web deben usar el mismo:

```
compromiso = keccak256(concat(sal, datos))
sal   = 32 bytes aleatorios, una por compromiso
datos = bytes UTF-8 del JSON exacto que se guarda cifrado (no volver a serializar)
```

La sal se guarda cifrada junto a los datos. En una oferta de venta, el mismo compromiso sirve para todas sus operaciones.

### Lo que la web debe cuidar
- **Plazo vencido:** ocultar los datos de cobro y no invitar a pagar. Cualquiera puede cancelar 30 minutos después, aunque el comprador haya transferido sin declararlo. Esa gracia es para declarar un pago ya hecho, no para pagar: no anunciarla como plazo.
- Declarar el pago apenas se transfiere: es lo que impide la cancelación por vencimiento.
- `release` y `cancelTrade` son irreversibles. `cancelTrade` después de pagar devuelve los TKLN al vendedor.
- Terminar una operación no envía los TKLN: queda el paso `withdraw`.
- Un `Paid` sin disputa no vence nunca. Ofrecer la disputa a ambas partes.
- La pausa del contrato no impide terminar ni retirar; la del token sí detiene retiros y depósitos.

---

# API del backend (compraventa, moderación, canal privado, P2P)

Todo es **aditivo** y sólo existe si el Worker tiene las direcciones. Sin ellas, la API responde como antes (las rutas nuevas dan 404 `not_found`).

## Activación
| Bloque | Variables del Worker (todas juntas) | Claves de `deployments` |
|---|---|---|
| Compraventa | `OPEN_SELLER_REGISTRY`, `CATALOG_V2`, `MARKETPLACE_V2`, `PRODUCT_IMPACT_V2`, `PRODUCT_NFT_V2`, `COMPRAVENTA_START_BLOCK` | `OpenSellerRegistry`, `ToKleanCatalogV2`, `ToKleanMarketplaceV2`, `ProductImpactV2`, `ProductNFTV2`, `compraventaStartBlock` |
| P2P | `P2P_ESCROW`, `P2P_START_BLOCK` | `P2PEscrow`, `p2pStartBlock` |
| Canal privado | secreto `TRADE_DATA_KEY` (32 bytes base64, distinto de `VAULT_KEY`); opcional `TRADE_DATA_KEY_PREVIOUS` | — |

## `GET /v1/config`
Con compraventa activa, `contracts` apunta a los contratos nuevos (`registry`, `catalog`, `marketplace`, `productNFT`, `productImpact`) y se agregan:
- `legacy: { registry, catalog, marketplace, productNFT? }` (V1: lectura y reclamo de NFT y QR).
- `contracts.p2p` (si P2P).
- `features.compraventa`, `features.p2p`, `features.privateChannel` (booleanos; `features.vault` y `reviews` como antes).
- `compraventa: { schema: "toklean.listing/2", rulesVersion }`.

## Catálogo (compraventa activa)
`/v1/listings`, `/v1/merchants`, `/v1/orders`, `/v1/accounts`, `/v1/stats`, `/v1/sync` leen los contratos nuevos. Publicaciones, pedidos y reputación de la V1 no migran.
- `GET /v1/listings` sólo muestra admitidas (`listing/2`, producto, TKLN) y visibles (ni `hidden` ni `in_review`). Filtros nuevos: `offer=used|circular`, `condition=like_new|good|fair|for_parts`.
- `GET /v1/listings/{id}` responde siempre y agrega: `offer`, `defects` (string[]), `declaration: { ownItem, notProhibited, rulesVersion, sellerType: "occasional"|"business" } | null` (no verificada), `admission: { admitted, missing: string[] }` (`metadata_v2`, `product_kind`, `tkln`, `passport`, `passport_used`: el pasaporte ya tiene edición en la V1; tampoco cuenta como `cleanVerified`), `moderation: { status: "visible"|"in_review"|"hidden", reason, category, decisionId, terms: string[], appeal: { status: "open"|"resolved", createdAt } | null }`.
- `GET /v1/sellers/{address}/listings` → `{ items }`: todas las del vendedor, con esos mismos campos (para ver qué falta o por qué se ocultó).
- `GET /v1/sellers/{address}/reputation` → `{ address, hasHistory, completedSales, counterparties, ratingAvg: number|null, ratingCount, lostDisputes, since }`. También viene como `reputation` en `GET /v1/merchants/{address}`. No mostrar `ratingAvg` de `seller` como puntaje.
- `GET /v1/orders/{id}` agrega `disputed`, `closedAt`.
- Reputación: sólo suman ventas de **5 TKLN o más** (las disputas perdidas cuentan siempre).
- **Impacto:** no sumar `impactOf` de `ProductImpact` V1 y V2 (un mismo pasaporte podría estar en ambos); mostrar cada uno por separado. El backend no expone ese total.

### Metadata `toklean.listing/2` (`POST /v1/metadata?kind=listing`, misma firma de siempre)
Estricta. Con compraventa activa `listing/1` se rechaza (422); sin ella, `listing/2` se rechaza.
```jsonc
{ "schema": "toklean.listing/2",
  "offer": "used",                       // "used" | "circular"
  "name": "…", "description": "…",       // 1-120, 1-2000
  "image": "ipfs://…", "images": [],     // images máx. 6
  "category": "home",                    // sin "services" ni "food"
  "tags": [],                            // opcional, máx. 8
  "condition": "good",                   // obligatorio en used: like_new|good|fair|for_parts (for_parts no en electronics)
  "defects": [],                         // obligatorio en used: 0-10 textos de 1-200; [] declara "sin defectos"
  "declaration": { "ownItem": true, "notProhibited": true, "rulesVersion": "<config>", "sellerType": "occasional" },
  "production": {…},                     // opcional, sólo circular (igual que en listing/1)
  "shipping": { "regions": [], "days": 3 } } // opcional
```
No existen `sustainability` (B3). Errores: 422 `invalid_metadata`, 403 `seller_suspended`.

### Imágenes (`POST /v1/media`, siempre, con o sin compraventa)
El backend quita EXIF (GPS incluido), XMP, IPTC y comentarios antes de guardar; sólo conserva la orientación de un JPEG. Se sigue firmando el `sha256` del cuerpo enviado; la respuesta trae `uri` del archivo limpio. Imagen ilegible o truncada: 415 `unsupported_media`.

## Firmas (moderación, canal y P2P)
Igual que la bóveda (`docs/API-VAULT-REVIEWS.md`): `Authorization: ToKlean-Signed <dirección>.<expires>.<nonce>.<firma>`, un solo uso, vida máx. 300 s, admite ERC-1271/6492. Mensaje:
```
ToKlean: <título>
domain: toklean.cl
chainId: <n>
action: <acción>
id: <id>
sha256: <hex del cuerpo>      (sólo si la petición lleva cuerpo)
nonce: <32 hex>
expires: <unix>
```
| Acción | Título | `id` |
|---|---|---|
| `report.submit` | Denunciar una publicación | publicación |
| `moderation.queue` | Ver la cola de moderación | 0 |
| `moderation.decide` | Moderar una publicación | publicación |
| `moderation.appeal` | Apelar una moderación | publicación |
| `moderation.resolve` | Resolver una apelación | publicación |
| `order.write` / `order.read` / `order.erase` | Guardar datos de mi pedido / Ver datos privados de un pedido / Borrar mis datos de un pedido | pedido |
| `trade.write` / `trade.read` / `trade.erase` | Guardar datos de mi operación / Ver datos privados de una operación / Borrar mis datos de una operación | operación |
| `payout.create` | Generar mis datos de cobro simulados | 0 |
| `bank.read` | Ver mi cartola simulada | 0 |

Las peticiones "sin cuerpo" no envían cuerpo ni línea `sha256`. Errores comunes: 401 `auth_missing|auth_format|auth_expired|auth_signature|auth_replay`, 429 `rate_limited`, 422 `invalid_body`, 400 `invalid_json`, 413 `too_large`.

## Moderación (compraventa activa)
| Ruta | Quién | Cuerpo | Respuesta / errores |
|---|---|---|---|
| `GET /v1/compraventa/rules` | público | — | `{ version, date, prohibited: [{ id, es, en }], policy: { es, en } }` |
| `POST /v1/moderation/listings/{id}/reports` (`report.submit`) | cualquier wallet | `{ category, text? }` (text ≤500) | 201 `{ ok }`; 409 `already_reported`, 403 `self_review`, 404, 503 sin `TRADE_DATA_KEY` |
| `POST /v1/moderation/queue` (`moderation.queue`) | `MERCHANT_ADMIN_ROLE` o admin del registro | — | `{ items: [{ listingId, status, reports, categories, details: [{ category, text, createdAt }], terms, appeal: { text, decisionId } \| null }] }`; 403 `not_moderator` |
| `POST /v1/moderation/listings/{id}` (`moderation.decide`) | `MERCHANT_ADMIN_ROLE` | `{ action: "hide"\|"show", category, reason (1-300, sin datos personales), metadataHash }` | 201; 403 `not_moderator`/`self_review`, 409 `metadata_changed` |
| `POST /v1/moderation/listings/{id}/appeal` (`moderation.appeal`) | vendedor | `{ text (1-500) }` | 201; 403 `not_seller`, 409 `not_hidden`/`already_appealed` |
| `POST /v1/moderation/listings/{id}/appeal/resolve` (`moderation.resolve`) | otro moderador o admin | `{ action, reason, metadataHash, category? }` (sin `category` se hereda la de la decisión apelada) | 201; 403 `same_reviewer`/`self_review`/`not_moderator`, 409 `no_open_appeal` |
| `GET /v1/moderation/log?limit` | público | — | `{ items: [{ listingId, kind: "decision"\|"appeal", action, category, reason, moderator, createdAt }], suspended: [{ address, reasonURI }] }` |

Categorías (denuncia y decisión): `prohibited`, `stolen_or_fake`, `misleading`, `personal_data`, `other`.
Una publicación oculta **aún se puede comprar llamando al contrato**: la web no debe ofrecerlo.

## Canal privado
Sin `TRADE_DATA_KEY` válida: 503 `private_channel_unavailable`. No es cifrado de extremo a extremo. Datos de entrega, seguimiento, cuentas y comprobantes son **ficticios y los genera el sistema**: ningún cuerpo admite dirección ni datos bancarios.

### Pedidos (compraventa activa)
`POST /v1/private/orders/{id}` (`order.write`):
| `type` | Quién | Estado | Cuerpo | Respuesta |
|---|---|---|---|---|
| `delivery` | comprador | `paid` | `{ "type": "delivery" }` | `{ data: { simulated, name, street, city, region, note } }` |
| `tracking` | vendedor | `paid`, `shipped` | `{ "type": "tracking" }` | `{ data: { simulated, carrier, code } }` |
| `evidence` | parte | `disputed` | `{ "type": "evidence", "text": "…" }` (1-2000, una vez por parte) | `{ ok }` |

`POST /v1/private/orders/{id}/evidence/{n}` (`order.write`, n = 0..2): cuerpo = bytes de la imagen (PNG, JPEG o WebP ≤ 500 KB, **sin EXIF**: quitarlo en la web). 422 `exif_present`, 415 `unsupported_media`, 413 `too_large`, 409 `already_submitted`.

Referencias en la cadena: `markShipped(id, "toklean:entrega/<id>")`, `openDispute(id, "toklean:disputa/<categoría>")`.

`POST /v1/private/orders/{id}/read` (`order.read`, sin cuerpo) →
```jsonc
{ "role": "buyer|seller|arbiter", "status": "paid",
  "delivery": {…}|null, "tracking": {…}|null,
  "evidence": [{ "author": "0x…", "text": "…"|null, "images": [{ "slot": 0, "contentType": "image/webp", "base64": "…" }] }] }
```
Cada quien recibe lo de la **contraparte** (el árbitro, todo). 403 `not_party`/`no_open_dispute`, 409 `record_closed` (pedido terminado), 404.
`GET /v1/private/orders/{id}/access` → `{ items: [{ account, at }] }` (lecturas del árbitro).
`POST /v1/private/orders/{id}/erase` (`order.erase`, sin cuerpo): borra lo que escribió el firmante; sólo con el pedido terminado y sin disputa (si no, 409 `record_open`).
Errores de escritura: 403 `not_party`/`not_buyer`/`not_seller`, 409 `invalid_state`, 409 `already_submitted` (cada dato se guarda una vez; repetir `delivery` o `tracking` también da 409).

### Operaciones P2P (rutas iguales con `trades`)
- `POST /v1/p2p/payout` (`payout.create`, sin cuerpo) → `{ commitment, salt, data }`. `data` es la cadena JSON exacta (claves ordenadas) `{"account":…,"bank":…,"chainId":…,"contract":"<P2PEscrow en minúsculas>","holder":…,"seller":"<vendedor en minúsculas>","simulated":true}`; `commitment = keccak256(concat(salt, utf8(data)))`. La web comprueba el hash **y que `chainId`, `contract` y `seller` sean los de la oferta u operación** (si no, ocultar los datos y ofrecer cancelar), y usa `commitment` en `createOffer` (venta) o `takeOffer` (compra). Se borra si en 7 días no aparece en la cadena. Máx. 5 sin usar por wallet: 409 `too_many_payouts`.
- `POST /v1/private/trades/{id}/transfer` (`trade.write`): comprador, operación `AwaitingPayment`. Cuerpo `{ "case": "correct"|"partial"|"third_party"|"no_credit"|"reversed", "operationNumber"?: "…" }` → `{ operationNumber, commitment, salt, data }` (data = comprobante JSON exacto); usar `commitment` en `markPaid`. Máx. 3 por operación (409 `too_many_transfers`). `operationNumber` de otra operación: 409 `receipt_reused`.
- `POST /v1/private/trades/{id}` (`trade.write`): `{ "type": "evidence", "text" }` en disputa, e imágenes en `/evidence/{n}`. `{ "type": "payout" }` siempre responde 409 `payout_locked`.
- `POST /v1/private/trades/{id}/read` (`trade.read`) → `{ role, status, code, payout: { commitment, salt, data }|null, payer: { holder }|null, receipts: [{ operationNumber, commitment, salt, data }], evidence: […] }`.
  - `cancelExpired` tiene además 30 min de gracia en el contrato, pero la web deja de invitar a pagar en `deadline`.
  - Comprador: `payout` (oculto si venció el plazo sin pagar) y sus `receipts`. Vendedor: `payer` (titular declarado) y `receipts`. Árbitro (en disputa y con `rulesFrom` ya cumplido; el de escalamiento sólo pasado `deadline`): todo.
  - La web **debe** comparar `keccak256(salt‖data)` con `payoutCommitment` de la cadena antes de mostrar la cuenta, y `receiptCommitment` con el comprobante.
- `POST /v1/private/bank/statement` (`bank.read`, sin cuerpo) → `{ simulated: true, account: {holder,bank,account}, entries: [{ tradeId, operationNumber, code, from, clp, at, kind: "credit"|"reversal" }] }`. La reversa aparece 120 s después del abono; `no_credit` no aparece.

## P2P público
`priceMilli`, `tkln`, `remaining`, `amount` son strings. Estados: oferta `active|paused|closed`; operación `awaiting_payment|paid|disputed|released|cancelled|resolved`.
| Ruta | Respuesta |
|---|---|
| `GET /v1/p2p/offers?side=sell\|buy&status&maker&limit&cursor` | `{ items: [Offer], total, nextCursor }`; por defecto `status=active`, sin agotadas ni creadores suspendidos u ocultos |
| `GET /v1/p2p/offers/{id}` | `Offer` |
| `GET /v1/p2p/trades?account=0x…&status&limit&cursor` (`account` obligatorio) | `{ items: [Trade], total, nextCursor }` |
| `GET /v1/p2p/trades/{id}` | `Trade` |
| `GET /v1/p2p/accounts/{address}` | `{ address, finished, counterparties, expiryRate: number\|null, lostDisputes, concededDisputes, since: number\|null }` |
| `GET /v1/p2p/reference` | `{ simulated: true, windowDays: 30, priceMilli: string\|null, trades, buyers, sellers }` (`null` = "sin referencia") |

`Offer = { id, maker, side, status, amount, remaining, priceMilli, minClp, maxClp, paymentWindow, payoutCommitment, createdAt, exhausted, referenceDeviationPct: number|null }`
`Trade = { id, offerId, buyer, seller, clp, tkln, priceMilli, status, deadline, payoutCommitment, receiptCommitment, code, createdAt, paidAt, disputedAt, closedAt, buyerBps, rulingURI }`
`/v1/sync` indexa también el P2P.

**Qué cuenta:** en contrapartes, terminadas y precio de referencia sólo entran operaciones de **5.000 CLP simulados o más**; una `released` que nunca pasó por `paid` no cuenta. Las canceladas siguen en `finished` y en `expiryRate`. `concededDisputes`: disputas que terminaron con el comprador desistiendo o el vendedor liberando (se atribuyen al que cedió).

**Alertas:** el Worker escribe líneas `ALERT ...` en sus logs por cada disputa abierta, cada fallo de disputa (pedidos y P2P) y cada tarea del cron que falla.

## Bóveda del QR y revisiones
- `/v1/vault/*` **sin parámetro sigue siendo la V1**. Para los NFT nuevos, añadir `?contract=<ProductNFTV2>` (la firma no cambia).
- `/v1/reviews*` usa el catálogo activo.

## Retención
Datos de pedidos y operaciones: borrado 30 días después de terminar (180 si hubo disputa); nunca más de 365 días desde que se guardaron. Datos de cobro sin usar: 7 días. Texto y wallet de denunciantes: 180 días (queda un HMAC con clave, para no aceptar denuncias repetidas: es seudónimo, no anónimo, para quien tenga la clave). Relatos e imágenes cuentan como disputa. Registro de accesos: 365 días. Cloudflare D1 conserva copias recuperables (Time Travel: 7 días en plan gratuito, 30 en pago): el aviso debe decirlo.
