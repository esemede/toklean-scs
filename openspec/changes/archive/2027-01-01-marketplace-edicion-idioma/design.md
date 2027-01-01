# Design

## Context
`editedMetadata` (`src/services/marketplace.ts`) reconstruye el documento completo y omite campos que la API sí entrega. `updateListing` fija el stock en valor absoluto, y `finish` suma las unidades devueltas. POR no es hoy un medio de pago aceptado (`acceptedPayment(3)` es falso, medido el 2027-01-01), así que su ausencia en el retiro es un defecto latente. El indexador ya descarta un banner de un host no permitido; falta rechazarlo al subirlo. No requiere contratos nuevos ni migración.

## Goals / Non-Goals

**Goals:**
- Que editar un campo no cambie los demás.
- Que el stock enviado sea el que la tienda cree enviar.

**Non-Goals:**
- Resolver por completo la carrera entre una compra y una edición; exige cambiar el contrato.

## Decisions
1. **Conservar desde la respuesta de la API**, sin volver a descargar la metadata. `imageUrls[0]` es la portada y el resto son `images`. Si una imagen no se puede convertir a una URI permitida, la edición se detiene con un error: no se publica una versión recortada.
2. **Stock:** antes de firmar se relee `getListing`. Si la tienda no tocó el stock, se envía el vigente; si lo tocó y el vigente difiere del que vio, se detiene y se muestra el valor nuevo. El campo aclara que son unidades disponibles, sin contar pedidos abiertos.
3. **El stock no está "inflado" por error de suma:** el contrato repone unidades reales. El exceso aparece cuando la tienda escribe el total en vez de lo disponible, o edita con un dato viejo. Por eso la mitigación es mostrar y comprobar el dato.
4. **Errores por código.** Los errores propios llevan un código que se traduce al mostrarlos. Los de la API se traducen por `error.code`, con un texto genérico si el código es desconocido. La función de subida añade `code` y conserva `error`, para no romper clientes.
5. **Sin ventanas `alert` nuevas:** se mantiene el aviso actual de wallet, traducido.

## Risks / Trade-offs
- Queda una ventana corta entre la lectura y la inclusión del bloque; se documenta y la cierra el cambio de contratos.
- Un código nuevo del backend sin traducción mostrará el texto genérico.
- **Amenazas a revisar:** que la edición no acepte URIs de hosts no permitidos y que los errores no expongan detalles internos.
