# Design

## Context
Requiere contratos nuevos; los desplegados no se editan. Lo verificado en el código el 2027-01-01:

| Hecho | Dónde |
|---|---|
| El catálogo solo consulta al registro con `isApproved(address)` | `ToKleanCatalogV2.createListing`, `reserve`, `isAvailable` |
| El marketplace solo le escribe `recordSale` y `recordRating` | `ToKleanMarketplace._complete`, `rate` |
| `ProductImpact` lee el registro desde el marketplace y usa `isApproved` | `ProductImpact` |
| El comprador puede confirmar desde `Paid`, sin que se marque el envío | `confirmReceived` |
| El seguimiento y el motivo de disputa se escriben en la cadena | `markShipped`, `openDispute`, `OrderCard.tsx` |
| La bóveda cifra con AES-256-GCM en el servidor y exige firmas de un solo uso | `vault/crypto.ts`, `api/private.ts` |
| El faucet no se puede desplegar en redes principales conocidas | `TokenFaucet` |

Bytes de runtime: `ToKleanMarketplace` 9.858, `ProductNFT` 9.885, `ToKleanCatalogV2` 9.895, `ProductImpact` 7.545, registro actual 3.390. El catálogo V2 usa 16.322.707 de los 16.777.216 de gas permitidos (margen de 2,7 %): **no admite más código**.

## Goals / Non-Goals

**Goals:**
- Abrir la venta sin tocar el catálogo ni el marketplace.
- Un P2P en el que nadie pueda llevarse los TKLN solo por afirmar que pagó.
- Que ningún dato personal o bancario llegue a la cadena o a IPFS.
- Probar los fraudes en el prototipo, sin dinero ni datos reales.

**Non-Goals:**
- Cumplir hoy los requisitos para operar con dinero real.
- Impedir que una persona bloqueada cree otra wallet. Sin identidad no es posible.

## Decisions: compraventa

1. **La apertura se hace cambiando el registro, no el catálogo.** `OpenSellerRegistry` conserva las funciones que usan los demás contratos. `isApproved` devuelve verdadero para toda wallet no suspendida. Así el margen de gas del catálogo no cambia.
   - Conserva `updateProfile` (opcional), `getMerchant`, `ratingOf`, `recordSale`, `recordRating`, `MERCHANT_ADMIN_ROLE` y `MARKETPLACE_ROLE`. Elimina `applyAsMerchant` y `reviewMerchant`.
   - `setSuspended(account, suspended, reasonURI)` exige motivo. `getMerchant` informa `Approved` o `Suspended`.
   - *Descartado:* aprobar automáticamente desde un bot (clave caliente con rol) y quitar la comprobación del catálogo (pierde la suspensión y obliga a medir y auditar de nuevo).
2. **Dos niveles de moderación.** Ocultar una publicación actúa sobre el índice y la web; suspender una wallet actúa en la cadena. Una publicación oculta **aún se puede comprar llamando al contrato**. Se declara el límite, porque bloquear por publicación exigiría más código en el catálogo.
3. **Qué se publica.** Metadata `toklean.listing/2` con `offer`: `used` o `circular`.
   - `used` exige condición (`like_new`, `good`, `fair`, `for_parts`), al menos una foto y la descripción de los defectos.
   - `circular` es un producto con pasaporte en custodia o una edición de `ProductNFT` vinculada a un pasaporte. Una edición sin pasaporte no basta, porque cualquiera la crea.
   - El contrato no conoce estas reglas: el índice no muestra lo que no las cumple.
4. **Declaración del vendedor.** Va en la metadata: el bien es suyo, no está prohibido, y vende como `occasional` o `business`. No cambia permisos ni orden de resultados, pero el comprador la ve. Hace falta porque la ley sí distingue (ver el enfoque legal). La transacción de la wallet la vincula al hash de la metadata.
5. **Solo TKLN.** El script llama `setAcceptedPayment(2, false)` antes de ceder los roles. El constructor habilita REC por defecto.
   - **Sin POR por defecto.** `MARKETPLACE_POR_BPS` vale 0 y el marketplace nuevo no recibe `MINTER_ROLE`: dos wallets del mismo dueño podían revenderse un pasaporte y emitir POR en cada vuelta, pagando sólo la comisión.
6. **Entrega en mano o envío.** En mano, el vendedor marca la entrega al reunirse y el comprador confirma allí mismo. Ya lo permiten los contratos.
7. **Referencias neutras en la cadena.** `markShipped` recibe `toklean:entrega/<pedido>` y `openDispute` recibe `toklean:disputa/<categoría>`. El detalle va al canal privado.
8. **Reputación.** El promedio on-chain se puede inflar con dos wallets propias y solo cuesta gas y comisión. La web muestra cifras, no un puntaje único: contrapartes distintas, ventas, disputas perdidas y antigüedad. Cada par de wallets cuenta una vez y los pares recíprocos no suman. No hay recompensas por volumen.

**Qué se conserva:** escrow, plazos (7, 14 y 30 días), disputa, retiros, comisión del 2 %, pasaporte en custodia, producto vivo, NFT con QR, bóveda y revisión de producción.

**Qué se retira:** postulación, aprobación, pago en REC, servicios y productos nuevos sin pasaporte.

### Artículos prohibidos (versión 1, por validar con `cumplimiento`)
Armas y municiones; drogas, medicamentos y dispositivos médicos; alcohol y tabaco; alimentos; animales y especies protegidas; bienes robados o falsificados; documentos, cuentas y credenciales; dinero, criptoactivos e instrumentos financieros; productos peligrosos, pilas y baterías sueltas o dañadas, aceites usados y residuos; productos retirados del mercado; artículos que contengan datos personales de terceros; material sexual; inmuebles y vehículos que requieren inscripción.

La lista se publica con versión y fecha. Un filtro de términos deja la publicación en revisión; no la rechaza por sí solo.

## Decisions: intercambio P2P

9. **Un contrato, sin comisión y solo para pruebas.** `P2PEscrow` maneja ofertas y operaciones. El constructor sólo admite Sepolia (11155111) y la red local (31337): una lista de prohibidas dejaba pasar otras redes principales. No hay función que envíe los TKLN a ToKlean ni a un tercero: solo al vendedor o al comprador de la operación.
10. **Ofertas inmutables.** Para cambiar el precio se cierra la oferta y se crea otra. Nadie puede cambiar las condiciones mientras otro firma, y se ahorra código.
11. **Precio en milésimas de peso por TKLN; monto en pesos enteros.** El que toma la oferta indica los pesos y el contrato calcula `tkln = clp * 1e21 / precioMilli`, redondeado hacia abajo. También indica los TKLN que vio en pantalla (`expectedTkln`) y la toma revierte si no coinciden: una reorganización puede asignar el mismo id a otra oferta.

### Oferta

| | Venta de TKLN | Compra de TKLN |
|---|---|---|
| Quién la crea | El vendedor | El comprador |
| Depósito al crear | Todo el monto ofrecido | Ninguno |
| Depósito al tomarla | Ninguno | El vendedor que la toma deposita su parte |
| Datos de cobro | Compromiso fijado en la oferta | Compromiso fijado al tomarla |

Campos: lado, precio, saldo restante, mínimo y máximo por operación, plazo de pago (30 min a 24 h) y estado. Se llena por partes hasta agotar el saldo. Cerrar devuelve lo no tomado y no afecta las operaciones abiertas.

### Operación

| Estado | Quién actúa | Acción | Resultado |
|---|---|---|---|
| `AwaitingPayment` | Comprador | `markPaid(compromisoComprobante)` | `Paid` |
| `AwaitingPayment` | Comprador | `cancelTrade` | `Cancelled`; los TKLN vuelven |
| `AwaitingPayment`, 30 min después del plazo | Cualquiera | `cancelExpired` | `Cancelled`; los TKLN vuelven |
| `AwaitingPayment` o `Paid` | Vendedor | `release` | `Released`; los recibe el comprador |
| `Paid` | Cualquiera de las partes | `openDispute` | `Disputed` |
| `Paid` o `Disputed` | Comprador | `cancelTrade` (desiste) | `Cancelled`; los TKLN vuelven |
| `Disputed` | Vendedor | `release` | `Released` |
| `Disputed`, desde las 48 horas | Árbitro | `resolve(pb al comprador, acta)` | `Resolved`; reparto entre las dos partes |
| `Disputed`, más de 14 días | Árbitro de escalamiento | `resolve` | `Resolved` |

- "Vuelven" significa al saldo de la oferta de venta si sigue abierta; en otro caso, al saldo retirable del vendedor. En una oferta de compra abierta también se repone el monto buscado, para que tomarla y dejarla vencer no la agote.
- Los cobros usan `claimable` y `withdraw`, como en el marketplace: una wallet que rechaza tokens no bloquea a la otra.
- `markPaid` funciona después del plazo mientras nadie haya cancelado. Los 30 minutos de gracia protegen a quien pagó a tiempo y lo declara tarde; la web no los ofrece como plazo para pagar.

12. **Ningún plazo entrega los TKLN por sí solo una vez declarado el pago.** El contrato no puede ver un banco. Liberar por tiempo premia al que miente y apaga al vendedor; devolver por tiempo premia al vendedor que cobró y calla.
    - *Costo aceptado:* si los dos árbitros no actúan y las partes no cooperan, los TKLN quedan retenidos. El escalamiento y los avisos lo mitigan. El reparto automático 50/50 se descartó porque asegura la mitad al estafador paciente.
    - Esto difiere del marketplace, donde el plazo favorece a quien depositó los TKLN.
13. **Separación de funciones.** El árbitro no resuelve operaciones en las que es parte. `ARBITER_ROLE` y `ESCALATION_ROLE` son cuentas distintas; el contrato impide que una tenga ambos. Al desplegar, el admin no puede ser ninguno de los dos.
    - El primer fallo espera 48 horas desde la disputa, para que ambas partes aporten pruebas.
    - Una cuenta nombrada después del despliegue espera 14 días antes de resolver (`rulesFrom`). Así el admin no decide una disputa nombrando a otra cuenta ni se salta el escalamiento cambiando roles. Si se pierde la clave del árbitro, el escalamiento cubre ese plazo.
    - *Queda sin resolver:* un admin que nombre a su cuenta con 14 días de anticipación. Es visible en la cadena; con dinero real exige multisig y timelock.
14. **Compromisos con sal.** La cadena guarda `keccak256(sal, datos)` de los datos de cobro y del comprobante. La web del comprador compara lo descifrado con el compromiso, así que **un backend comprometido no puede cambiar la cuenta de destino sin que se note**. Un hash sin sal se podría adivinar, porque un RUT y una cuenta tienen pocas combinaciones.
15. **Límites iniciales** (decisiones de diseño, sin respaldo estadístico): 200.000 CLP simulados por operación y 5 operaciones sin terminar por comprador, ambos en el contrato y ajustables por `PARAMETERS_ROLE`. Los límites por wallet se eluden con más wallets: reducen el daño, no lo impiden.
    - El cupo se libera sólo cuando la operación termina. Si `markPaid` lo liberara, una wallet podría declarar pagos falsos y retener ofertas enteras.
    - Se sube de 3 a 5 porque ahora también cuentan las operaciones pagadas y en disputa: con 3, un comprador honesto quedaría bloqueado por vendedores lentos. Una wallet puede retener hasta 1.000.000 de CLP simulados, hasta que el árbitro falle.
16. **Pausa.** Bloquea crear y tomar ofertas. Nunca bloquea pagar, liberar, cancelar, disputar, resolver, cerrar ni retirar. La pausa del propio token sí detiene los retiros.
17. **Tamaño.** Objetivo: hasta 9.000 bytes y 15.100.000 de gas (10 % de margen). Si no cabe, `contratos` lo informa y se separa en ofertas y escrow antes de seguir; no se recorta una garantía en silencio.
18. **Invariante.** `saldo TKLN del contrato = saldos de ofertas de venta + operaciones abiertas + claimable`.

### Banco simulado
Los usuarios **no escriben datos bancarios**. El sistema genera un titular y una cuenta ficticios por wallet, con el rótulo "SIMULADO". El comprador pulsa "Simular transferencia" y elige un caso: correcta, monto incompleto, desde un tercero, comprobante sin abono o reversada. El vendedor ve su cartola simulada y decide. Así se prueban el canal y las disputas, no se guardan datos reales y se evita que alguien venda TKLN de prueba por dinero verdadero.

### Fraude típico

| Fraude | Control en el prototipo | Lo que queda sin resolver |
|---|---|---|
| Comprobante falso | Liberar exige que el vendedor declare el monto visto en su cartola; el comprobante se rotula "no prueba el pago"; no hay liberación por tiempo | El vendedor puede no revisar |
| Transferencia desde un tercero | El vendedor ve el titular declarado del pagador y lo compara; si no coincide, no libera y abre disputa | Con dinero real exige verificar identidad |
| Reversa o desconocimiento del cargo | Caso simulado; límite por operación; aviso | **Irreversible en la cadena.** Un titular puede desconocer una transferencia ante su banco (Ley 20.009): es un bloqueo para dinero real |
| Triangulación (una víctima paga por otro) | Código único por operación en el comentario; aviso de que la transferencia compra TKLN; comparación del titular | El estafador puede dar otra explicación a la víctima |
| Suplantación de ToKlean o de la otra parte | Dominio único; sin chat libre ni contacto externo; avisos de que ToKlean nunca pide liberar ni pagar | Contacto por fuera de la web |
| Cambio de la cuenta de cobro | Compromiso con sal fijado en la cadena | Equipo del usuario comprometido |
| Vendedor que niega haber cobrado | Disputa con pruebas; historial de disputas perdidas; suspensión | El árbitro decide con prueba documental |
| Comprobante reutilizado | El backend rechaza un número de operación ya usado | No cubre comprobantes presentados fuera de ToKlean |
| Reputación inflada o wallet comprada | Contrapartes distintas, pares recíprocos fuera, antigüedad visible, sin premios por volumen | Redes grandes de wallets |
| Bloqueo por tomar y no pagar, o por declarar pagos falsos | Tope de operaciones sin terminar, plazo corto, disputa desde el primer momento, tasa de expiración visible | Muchas wallets; el vendedor espera al menos 48 horas el fallo |

Triangulación, suplantación y reversa son patrones conocidos del oficio; no se cita una estadística porque no se verificó ninguna.

### Precio de referencia
Mediana de las operaciones `Released` de los últimos 30 días, con una por par de wallets y sin cuentas ocultas. Exige 5 operaciones y 5 compradores y vendedores distintos; con menos, la web dice "sin referencia". Avisa si una oferta se aleja más de 30 %. No se usa en ningún contrato, no fija precios y se rotula "simulado, no es una cotización".

## Decisions: canal privado

19. **Se reutiliza el patrón de la bóveda, no su tabla.** Mismas firmas de un solo uso y mismo AES-256-GCM, con contexto de red, contrato, tipo, pedido y autor. Clave propia `TRADE_DATA_KEY`: una filtración no afecta a los QR y se rota por separado.
20. **Quién lee.** La contraparte mientras la operación lo justifica, y el árbitro solo en disputa, con acceso registrado. **No es cifrado de extremo a extremo:** quien controle el Worker y su clave puede descifrar. La web lo dice. El cifrado entre wallets se descartó ahora porque no funciona de forma uniforme con wallets de contrato; se reevalúa antes del dinero real.
21. **Retención.** Borrado a los 30 días de terminar, o 180 si hubo disputa. Plazos propuestos, por validar con `cumplimiento`.
22. **Pruebas de disputa.** Texto de hasta 2.000 caracteres y 3 imágenes de hasta 500 KB, sin metadatos EXIF, cifradas en D1. Nunca en IPFS.

## TKLN gratis si llegara a tener valor
Con valor real, el faucet regalaría dinero: 50 TKLN por wallet y día, con wallets ilimitadas. Nadie compraría TKLN y el precio se iría a cero. Por eso:
- Los TKLN de Sepolia **nunca** se canjean, migran ni reconocen en una red con valor. La web lo dice en el faucet y en el intercambio.
- Los bloqueos de la fase 3 son previos y se cumplen todos.

### Bloqueos de la fase 3 (dinero real)
1. Token nuevo sin faucet ni emisión discrecional: `MINTER_ROLE` solo en contratos con calendario y tope fijo. Hoy el admin puede quitar el tope (`setMaxSupply`).
2. Distribución inicial, tenencia del equipo y modelo económico publicados; revisión de REC y POR.
3. Informe jurídico escrito y pronunciamiento de la CMF, o inscripción y autorización si corresponden. Encuadre UAF resuelto.
4. Identidad de las partes y verificación del titular de la cuenta; sin esto no se controlan terceros, triangulación ni lavado.
5. Exigencias del SII a plataformas: inicio de actividades, información anual y operaciones con criptoactivos.
6. Solución para reversas, seguro o fondo de garantía y términos de uso.
7. Protección de datos: bases de licitud, retención y cifrado de extremo a extremo evaluado.
8. Auditoría externa, multisig, timelock y árbitros con responsables y plazos.

## Enfoque legal y tributario (Chile)
**No es asesoría legal.** Consulta del 2027-01-01 con buscador limitado a sitios oficiales. El entorno bloquea la apertura directa de esos sitios, así que se trabajó con extractos: **hay que leer el texto vigente antes de citarlo al público.** Solo cubre Chile; no se extiende a otros países de habla hispana.

Conclusión: "suelen estar exentas" es una simplificación. Una venta ocasional puede quedar **fuera** del IVA, pero depende de la habitualidad, que califica el SII caso a caso. La web no debe prometerlo.

| Tema | Hecho en la fuente | Supuesto o consecuencia para ToKlean | Validar con abogado |
|---|---|---|---|
| IVA y habitualidad | El IVA alcanza a quien vende bienes muebles de forma habitual. El SII mira naturaleza, cantidad, frecuencia y si se compró para usar o revender; la prueba recae en el contribuyente [1][2] | Una persona que vende lo que usó probablemente no es "vendedor". Quien compra para revender, sí, aunque use una wallet personal | Umbrales prácticos; no hay un número oficial verificado |
| Renta por bienes de uso personal | No constituye renta el mayor valor en la enajenación **ocasional** de bienes muebles de uso personal o del mobiliario de la casa: art. 17 **N° 12** LIR, no el N° 8 [3] | Cubre al vendedor ocasional; no al habitual ni a los bienes de inversión | Redacción vigente |
| Pagar con TKLN | Pagar bienes o servicios con criptomonedas es una enajenación y su ganancia se declara [4]. Las permutas no están liberadas de renta ni de IVA si caen en un hecho gravado [5] | Entregar un bien por TKLN se trata como permuta. El comprador puede generar renta por sus TKLN; el vendedor habitual, IVA por el bien | Valoración en pesos de la permuta |
| Venta de criptoactivos | No está afecta a IVA por ser incorporal; la renta se clasifica en el art. 20 N° 5 LIR [5][6] | Aplica a quien venda TKLN por pesos | Si TKLN recibe ese tratamiento |
| Exigencias a plataformas | La Ley 21.713 obliga a las plataformas de intermediación a exigir inicio de actividades a quien ofrece productos. Se exceptúa a quien declara vender usados de forma esporádica; la plataforma informa esas personas, sus operaciones y montos [7][8][9] | **Choca con "persona o tienda es indiferente".** Es indiferente para el contrato; no lo sería con dinero real | Si alcanza a este modelo y desde cuándo: las fuentes mencionan octubre de 2025 y enero de 2026 |
| Abonos bancarios | Los bancos informan al SII las cuentas con más de 50 abonos de 50 personas distintas en un día, semana o mes, o 100 en un semestre [10] | Un vendedor frecuente de TKLN entraría en ese reporte | — |
| Informes sobre criptoactivos | Los proveedores de servicios de criptoactivos informan a usuarios no residentes (DJ 1963) y residentes (DJ 1964) [11][12] | Podría alcanzar a ToKlean si intercambia "por cuenta" de clientes | Calidad de proveedor |
| Ley Fintec 21.521 | Regula sistemas alternativos de transacción, enrutamiento, intermediación y custodia. La definición abarca el lugar virtual que permite cotizar, ofrecer o transar instrumentos financieros [13] | **No custodiar pesos no basta.** Un P2P con ofertas y cierre se parece a un sistema alternativo de transacción | Si TKLN es instrumento financiero para esta ley |
| Canal sin cierre | La NCG 502 excluye el mero canal de comunicación, salvo que incorpore mecanismos para cerrar ofertas [14] | `P2PEscrow` cierra ofertas: la exclusión no parece aplicable | Sí |
| Custodia | La CMF consideró fuera de custodia a una billetera cuyo proveedor **no puede acceder, retener ni transferir** los criptoactivos [15] | El contrato acota el destino a dos partes, pero el árbitro puede decidir entre ellas. El caso no es igual | Sí |
| UAF | Los prestadores inscritos bajo la Ley Fintec son sujetos obligados a reportar operaciones sospechosas [16] | Depende del encuadre ante la CMF | Sí |
| Consumidor | Es proveedor quien vende habitualmente a consumidores por un precio [17] | Por eso conviene que el comprador vea la declaración `business` | Deberes de la plataforma |
| Transferencias desconocidas | La Ley 20.009, modificada por la Ley 21.673, permite desconocer transferencias electrónicas [18] | Riesgo de reversa para el vendedor de TKLN | Plazos vigentes |
| Datos personales | Los datos bancarios y de entrega son datos personales. No se verificó aquí el texto de la Ley 21.719 | El prototipo no pide datos bancarios reales | `cumplimiento` y abogado |

**En el prototipo** los TKLN no tienen valor y los pesos no existen; se supone que no hay hecho tributario ni servicio financiero real. El supuesto se cae si alguien cobra dinero verdadero, y por eso se bloquean las redes principales y los datos reales.

**Texto propuesto para la web:** "Vender de vez en cuando algo que usaste puede tener un trato tributario distinto de vender de forma habitual. Lo determina el SII según tu caso. ToKlean no calcula impuestos ni da asesoría."

### Fuentes (consultadas el 2027-01-01)
1. SII, DL 825: https://www.sii.cl/pagina/jurisprudencia/leyviva1_2.htm
2. SII, Circular 26 de 2021: https://www.sii.cl/normativa_legislacion/circulares/2021/circu26.pdf
3. SII, DL 824: https://www.sii.cl/normativa_legislacion/dl824.pdf ; BCN: https://www.bcn.cl/leychile/navegar?idNorma=6368
4. SII, Guía Práctica Renta 2026: https://www.sii.cl/servicios_online/renta/guia_practica_renta_2026.pdf
5. SII, preguntas frecuentes de permutas y criptoactivos: https://www.sii.cl/preguntas_frecuentes/renta/001_002_1553.htm ; https://www.sii.cl/preguntas_frecuentes/criptomonedas/001_250_7833.htm
6. SII, Oficio 963 de 2018: https://www.sii.cl/normativa_legislacion/jurisprudencia_administrativa/ley_impuesto_renta/2018/ja963.htm
7. SII, Circular 38 de 2025: https://www.sii.cl/normativa_legislacion/circulares/2025/circu38.pdf
8. SII, ejemplos de inicio de actividades: https://www.sii.cl/destacados/ley_cumplimiento_obligaciones_tributarias/ejemplos_inicio_actividades.html ; aviso del 31-12-2025: https://www.sii.cl/noticias/2025/311225noti01pcr.htm
9. SII, Resolución 115 de 2026 (DJ 1966): https://www.sii.cl/normativa_legislacion/resoluciones/2026/reso115.pdf
10. SII, Circular 2 de 2025: https://www.sii.cl/normativa_legislacion/circulares/2025/circu2.pdf
11. SII, Resolución 113 de 2025: https://www.sii.cl/normativa_legislacion/resoluciones/2025/reso113.pdf
12. SII, Resolución 114 de 2025: https://www.sii.cl/normativa_legislacion/resoluciones/2025/reso114.pdf
13. BCN, Ley 21.521, art. 3: https://www.bcn.cl/leychile/navegar?idNorma=1187323
14. CMF, NCG 502: https://www.cmfchile.cl/normativa/ncg_502_2024.pdf
15. CMF, dictamen, oficio 101082 (2026): https://www.cmfchile.cl/institucional/inc/dictamenes_muestra_doc.php?nro_docto=2026060395685&amp=&nro_oficio=101082
16. UAF, Ley 19.913: https://www.uaf.cl/es-cl/normativa/nuestra-ley
17. SERNAC, Ley 19.496, art. 1: https://www.sernac.cl/portal/609/w3-propertyvalue-58648.html
18. BCN, Ley 20.009: https://www.bcn.cl/leychile/Navegar?idNorma=236736

## Migration Plan
**Fase 1** (se ejecuta junto con la parte de catálogo de `redespliegue-contratos-v2`; reemplaza su supuesto de conservar el registro de comercios):
1. Medir en la cadena publicaciones y pedidos abiertos de la V1, ediciones sin reclamar y saldos retirables.
2. Pausar el catálogo V1: bloquea publicar y comprar, y permite terminar, cerrar y retirar.
3. Terminar los pedidos. Cada vendedor cierra sus publicaciones y recupera su pasaporte; nadie puede hacerlo por él.
4. Desplegar `OpenSellerRegistry`, `ToKleanCatalogV2`, `ToKleanMarketplace`, `ProductImpact` y `ProductNFT`; cablear, dejar solo TKLN y ceder roles.
5. Actualizar direcciones, ABIs, índice y web. Publicaciones, pedidos y reputación **no migran**.
6. Mantener la lectura y el reclamo de los NFT y QR de la V1: sus filas de bóveda están ligadas al contrato anterior. No conceder `MINTER_ROLE` al marketplace nuevo (POR en 0) y retirarlo al anterior cuando no queden pedidos.

**Fase 2:** `P2PEscrow` es independiente. No recibe ningún rol sobre el token.

**Vuelta atrás:** antes de abrir al público, se vuelven a las direcciones anteriores y se reanuda el catálogo V1. Después, se pausa lo nuevo y se dejan terminar los pedidos; los fondos siguen siendo retirables.

## Decisiones pendientes del usuario
1. Aprobar las fases 1 y 2. Cada despliegue se aprueba aparte.
2. Retirar los servicios y los productos nuevos sin pasaporte. *Recomendado: sí.*
3. Pedir la declaración `occasional` o `business`, sin efecto en los permisos. *Recomendado: sí.*
4. Usar solo cuentas bancarias ficticias generadas. *Recomendado: sí.*
5. Comisión: 2 % en la compraventa y 0 en el P2P. *Recomendado.*
6. Quiénes serán árbitro y árbitro de escalamiento, en cuentas distintas.
7. **Árbitro que juzga su propio pedido en el marketplace (H6 de la auditoría).** `ToKleanMarketplace.resolveDispute` no comprueba que el árbitro no sea el comprador ni el vendedor: puede comprar, disputar y fallar a su favor. `P2PEscrow` sí lo impide. Opciones: (a) corregir `ToKleanMarketplace` antes del redespliegue, lo que cambia su código y obliga a medir de nuevo (hoy tiene 3 % de margen de gas) y a auditarlo; (b) aceptarlo en el prototipo, con una cuenta de árbitro que no compre ni venda y una alerta en el índice. El contrato **no se ha modificado**.
8. N2 de `redespliegue-contratos-v2` (entrega directa de una unidad registrada): debe resolverse antes, porque el catálogo se despliega una sola vez.

## Risks / Trade-offs
- **Encuadre Fintec del P2P con dinero real**: es el riesgo mayor. El escrow sin pesos no lo elimina.
- **Venta de TKLN de prueba por dinero verdadero** fuera de la web: se mitiga con avisos y cuentas ficticias, pero no se puede impedir.
- Una wallet suspendida puede volver con otra dirección.
- En la compraventa, si el árbitro no actúa en 30 días el comprador recupera todo, incluso si recibió el objeto. Viene del contrato actual; exige plazo interno de 7 días y alertas.
- Si el comprador olvida disputar en 14 días, el vendedor cobra aunque no haya enviado nada. La web debe avisarlo.
- Gas: catálogo, marketplace y `ProductNFT` rozan el tope. Se mide justo antes de desplegar.
- El moderador concentra poder: cada decisión es pública, lleva motivo y admite apelación ante otra cuenta.
- **Amenazas a revisar por `ciberseguridad`:** reentrada por ERC-1155, redondeo de montos, doble salida de fondos, griefing, suplantación de la parte en el canal, fugas en logs, rotación de claves, inyección en textos de disputa y acceso del árbitro.
