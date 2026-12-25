# API: bóveda de entrega digital del QR, declaración de producción y revisiones

Contrato entre `backend/` y el frontend. Todo es **aditivo**: ninguna ruta ni campo anterior cambia. Un Worker anterior
responde `404 not_found` a las rutas nuevas y no envía los campos nuevos: el frontend debe tolerarlo.

## 1. Detección

`GET /v1/config` agrega:

```json
{
  "contracts": { "productNFT": "0x9FE7e15D250ae6f648B1A08949dFBf5562Ef69Ec" },
  "features": { "vault": true, "reviews": true },
  "energySources": ["solar", "wind", "hydro", "grid", "diesel", "gasoline", "wood", "other"]
}
```

`features.vault` es `false` si falta `VAULT_KEY` o ProductNFT. Sin `features`, el Worker es anterior: oculta las funciones.

## 2. Firma de las peticiones `POST`

Cabecera (todas las rutas `POST` de este documento):

```
Authorization: ToKlean-Signed <dirección>.<expires>.<nonce>.<firma>
```

El mensaje se firma con `personal_sign` (viem `signMessage({ message })`). Líneas unidas con `\n`, sin salto final:

```
ToKlean: <título>
domain: toklean.cl
chainId: <chainId>
action: <acción>
id: <id decimal>
sha256: <sha256 hex del cuerpo exacto>     <- sólo en las acciones con cuerpo
nonce: <nonce>
expires: <expires>
```

| Ruta | `action` | `<título>` | `id` | `sha256` |
|---|---|---|---|---|
| `POST /v1/vault/:editionId` | `vault.deliver` | `Guardar QR digitales de mi edición` | editionId | sí |
| `POST /v1/vault/orders/:orderId/reveal` | `vault.reveal` | `Ver el QR digital de mi compra` | orderId | no (cuerpo vacío) |
| `POST /v1/reviews/:listingId` | `review.submit` | `Registrar revisión de una declaración` | listingId | sí |

- `domain` es literalmente `toklean.cl` (también en previews y desarrollo).
- `nonce`: 32 caracteres hex en minúscula (16 bytes aleatorios). **De un solo uso**: se consume cuando la firma y el permiso
  son válidos, incluso si la petición falla después. Para reintentar, firma siempre de nuevo.
- `expires`: segundos unix. Debe cumplir `ahora <= expires <= ahora + 300`. Usa `ahora + 240` para tolerar desfase de reloj.
- El sha256 es el de los bytes enviados (serializa una vez y firma eso mismo).
- Se aceptan cuentas EOA (incluidas EIP-7702) y wallets de contrato ERC-1271 / ERC-6492.

Los `POST` y los errores llevan `Cache-Control: no-store`; los `GET` públicos, `public, max-age=5`. Errores: `{ "error": { "code", "message", "details"? } }`.

Errores comunes: `401 auth_missing | auth_format | auth_expired | auth_signature | auth_replay`, `429 rate_limited`,
`400 invalid_json`, `422 invalid_body`, `413 too_large`, `404 not_found`.

Límites por hora (por instancia del Worker): 120 por IP (una red IPv6 /64 cuenta como una), 60 por cuenta y 2000 en total
(este último sólo lo gastan peticiones con firma y permiso válidos). Las verificaciones de wallets de contrato tienen un cupo
aparte: 30 por IP y 500 en total.

## 3. Bóveda del QR

Disponibilidad: sin ProductNFT configurado `404 not_found`; sin `VAULT_KEY` `503 vault_unavailable`.

### 3.1 `POST /v1/vault/:editionId` (vendedor)

Firma el vendedor de la publicación (`ToKleanCatalog.getListing(editionId).seller`). Las llaves deben estar ya registradas
on-chain (`setUnitKeys`). Máximo **10 unidades por petición** (una edición mayor se sube en varias, con una firma por
tanda; ver los límites por hora). El tope acota la CPU del Worker: cada unidad exige derivar su dirección y cifrarla. Cuerpo
máx. 16 KB.

```json
{ "items": [ { "unit": 0, "key": "0x<64 hex>" } ] }
```

Respuesta `200`: `{ "editionId": 7, "stored": 2, "units": [0, 1] }`

Es todo o nada. Volver a subir una unidad reemplaza su llave (p. ej. tras rotarla on-chain) y conserva su asignación.

Errores: `403 not_seller`; `404 not_found` (publicación inexistente) / `404 no_edition`; `422 invalid_body` (incluye unidades
repetidas y llaves mal formadas); `422 unknown_unit` (unidad >= supply o sin llave on-chain), `422 key_mismatch`,
`409 unit_claimed`. En estos tres últimos `details = { "unit": n }`.

### 3.2 `GET /v1/vault/:editionId` (público, sin secretos)

```json
{
  "editionId": 7,
  "chainId": 11155111,
  "digital": true,
  "total": 3,
  "assigned": 1,
  "available": 2,
  "units": [ { "unit": 0, "status": "assigned" }, { "unit": 1, "status": "available" } ]
}
```

`status`: `available`, `assigned` o `unusable` (ya reclamada). Una llave rotada on-chain sin volver a subirla no se entrega,
pero sigue figurando como `available` o `assigned`. Sin entregas
guardadas responde `200` con `digital: false` y ceros (aunque la edición no exista). El estado se actualiza cuando alguien
intenta revelar: no es una lectura en vivo de la cadena.

### 3.3 `POST /v1/vault/orders/:orderId/reveal` (comprador)

Sin cuerpo. Se verifica **on-chain**: `buyer == firmante` y pedido `Shipped` o `Completed`.

Respuesta `200`:

```json
{
  "orderId": 4,
  "listingId": 7,
  "editionId": 7,
  "chainId": 11155111,
  "qty": 2,
  "claimed": 0,
  "missing": 0,
  "units": [ { "editionId": 7, "unit": 0, "key": "0x..." }, { "editionId": 7, "unit": 1, "key": "0x..." } ]
}
```

- `units` trae sólo unidades **aún no reclamadas**, hasta `qty - claimed` (`claimed` = `claimedOfOrder` on-chain). Con todo
  reclamado devuelve `units: []`. Las unidades que el pedido ya no necesita (p. ej. reclamó con el QR físico) vuelven a quedar
  libres para otros; también las de pedidos reclamados por completo.
- Si al asignar faltan unidades libres, se libera además de **otros pedidos** el exceso sobre su `qty - claimed` (aunque
  ese comprador no haya vuelto a revelar), conservando primero las de índice más bajo que coinciden con la cadena. Quien ya
  vio una llave liberada la sigue conociendo (ver el punto sobre reembolsos).
- `missing`: unidades que faltan porque la tienda no subió suficientes. Repite más tarde.
- Idempotente: repetir (con firma nueva) devuelve las mismas unidades.
- El enlace de reclamo lo arma el frontend: `https://toklean.cl/nft/reclamar/<editionId>/<unit>#k=<key>`. No lo guardes en
  almacenamiento persistente ni lo mandes a analítica.
- Si el pedido se reembolsa (o lo resuelve el árbitro) se pierde el acceso y la unidad se puede asignar a otro pedido. Quien
  ya la vio conoce la llave: la tienda debería rotarla (`setUnitKeys`) y volver a subirla.

Errores: `403 not_buyer`; `404 not_found` (pedido), `404 no_edition`, `404 no_digital_delivery`;
`409 order_not_deliverable` (`details = { "status": "paid" }`), `409 units_unavailable` (no queda ninguna para asignar),
`409 units_retry` (no se terminó de revisar, o una llave guardada no coincide con la cadena, quizá por un RPC atrasado:
reintenta más tarde con una firma nueva).

## 4. Declaración de producción

Campo **opcional** `production` en la metadata `toklean.listing/1` (se sube con `POST /v1/metadata?kind=listing`, sin cambios
en esa ruta). La metadata completa sigue limitada a 32 KB y es estricta (un campo desconocido se rechaza).

```ts
production?: {
  lotUnits: number;                       // entero 1..1e9: unidades del lote al que se refieren las cifras
  period?: { from: string; to: string };  // "AAAA-MM-DD", from <= to
  energy: {                               // 1..16 entradas
    source: 'solar' | 'wind' | 'hydro' | 'grid' | 'diesel' | 'gasoline' | 'wood' | 'other';
    kWh: number;                          // 0..1e9, total del lote
  }[];
  materials: {                            // 0..30 (obligatorio, puede ir [])
    name: string;                         // 1..80, sin caracteres de control, bidi ni invisibles
    grams: number;                        // 0..1e12, total del lote
    recycledPct: number;                  // 0..100
    origin?: string;                      // 1..120, sin caracteres de control, bidi ni invisibles
  }[];
  processDescription?: string;            // 1..2000, igual, pero admite saltos de línea (\n o \r\n)
  evidence: {                             // 0..10 (obligatorio, puede ir [])
    label: string;                        // 1..80, sin caracteres de control, bidi ni invisibles
    uri: string;                          // máx. 256: ipfs://<CID de 46..100>[/ruta] o https://<dominio público>
  }[];                                    // https: sin credenciales, sin hosts IP, localhost, .local ni .internal
}
```

Caracteres invisibles: controles (incluido el tabulador), caracteres de formato (bidi, ancho cero; también el unión de ancho
cero de los emojis compuestos), separadores de línea y párrafo Unicode y los rellenos invisibles hangul. Se rechazan con `422`.

La `uri` de una evidencia además rechaza espacios, comillas dobles (`"`), `<`, `>`, barra invertida (`\`) y acento grave (`` ` ``).

`ListingDto` (listados y `GET /v1/listings/:id`) agrega `production: {...} | null`. El backend **no descarga ni comprueba** la
evidencia: es lo que declara la tienda. Las URIs https son de terceros: enlazar con `rel="noopener noreferrer"`.

## 5. Revisión de la declaración

Una revisión es una **"declaración revisada"** guardada por el backend. **No es un certificado on-chain** ni un "producto
limpio" (`cleanVerified` sigue saliendo sólo del contrato). La nota y la dirección del revisor son **públicas**.

### 5.1 `POST /v1/reviews/:listingId`

Firma una cuenta con `DEFAULT_ADMIN_ROLE` en `ToKleanMerchantRegistry` o `VERIFIER_ROLE` en `CircularProductNFT`
(comprobado on-chain). No puede ser el vendedor de la publicación.

```json
{ "decision": "approved", "note": "opcional, máx. 1000", "metadataHash": "0x<64 hex>" }
```

`decision`: `approved | rejected | needs_info`. `metadataHash` = el de la declaración que se está mirando
(`GET /v1/reviews/:listingId` → `metadataHash`, o `keccak256(toBytes(metadataURI))`).

Respuesta `201`: el mismo objeto que `GET /v1/reviews/:listingId`.

Errores: `403 not_reviewer | self_review`; `404 not_found`; `409 metadata_changed` (la publicación cambió),
`409 not_indexed` (la metadata aún se está procesando); `422 no_declaration`.

### 5.2 `GET /v1/reviews/:listingId` (público)

```json
{
  "listingId": 7,
  "metadataHash": "0x...",
  "hasDeclaration": true,
  "status": "approved",
  "stale": false,
  "review": { "decision": "approved", "note": "", "reviewer": "0x...", "metadataHash": "0x...", "createdAt": 1798000000 }
}
```

`status`: `pending | approved | rejected | needs_info`. Si la metadata cambió después de la revisión, `stale: true` y
`status: "pending"` (`review` conserva la anterior). Sin revisión: `review: null`. `404 not_found` si no existe la publicación.

### 5.3 `GET /v1/reviews?status=&limit=&cursor=` (público)

Publicaciones **con declaración** (no cerradas, sin cuentas de `HIDDEN_ACCOUNTS`), más recientes primero. `limit` 1..100
(24 por defecto).

```json
{
  "items": [ { "listingId": 7, "metadataHash": "0x...", "hasDeclaration": true, "status": "pending", "stale": false, "review": null, "listing": { "...": "ListingDto" } } ],
  "total": 1,
  "nextCursor": null,
  "counts": { "pending": 1, "approved": 0, "rejected": 0, "needs_info": 0 }
}
```

## 6. Operación

- Las filas de la bóveda quedan ligadas a la dirección de ProductNFT y las revisiones a la del Catalog: tras un redespliegue no
  se ven las anteriores.
- Rotar `VAULT_KEY`: guardar la clave anterior en el secreto `VAULT_KEY_PREVIOUS` (sólo descifra) y la nueva en `VAULT_KEY`.
  Cada fila recuerda con cuál se cifró; las tiendas vuelven a subir sus llaves para pasar a la nueva. No hay recifrado
  automático.
- Las lecturas de varias unidades o pedidos se agrupan con Multicall3 (`0xcA11...CA11`); si la red no lo tiene (anvil) se
  leen una a una.
