# Spec Delta

## ADDED Requirements

### Requirement: Solo red de pruebas

`P2PEscrow` SHALL desplegarse sólo en Sepolia (11155111) y en la red local (31337), y MUST rechazar cualquier otra. MUST NOT cobrar comisión ni tener una función que envíe TKLN a una cuenta que no sea parte de la oferta u operación.

#### Scenario: Red principal

- **WHEN** se intenta desplegar en la red 137 o en cualquier red que no esté permitida
- **THEN** la creación revierte con `MainnetNotAllowed`

### Requirement: Oferta de venta

Toda wallet no suspendida SHALL crear una oferta de venta depositando todos los TKLN, con precio mayor que cero, mínimo y máximo por operación dentro del límite global, plazo de pago de 30 minutos a 24 horas y compromiso de datos de cobro distinto de cero.

#### Scenario: Oferta válida

- **WHEN** se crea una oferta por 100 TKLN con aprobación y saldo
- **THEN** el contrato retiene 100 TKLN y emite `OfferCreated`

#### Scenario: Mínimo mayor que el máximo

- **WHEN** el mínimo supera al máximo
- **THEN** revierte con `InvalidLimits`

### Requirement: Oferta de compra

Toda wallet no suspendida SHALL crear una oferta de compra sin depositar. Al tomarla, el vendedor MUST depositar los TKLN de su parte y fijar el compromiso de sus datos de cobro.

#### Scenario: Vendedor que la toma

- **WHEN** un vendedor toma parte de una oferta de compra
- **THEN** sus TKLN quedan retenidos y el creador de la oferta es el comprador de la operación

### Requirement: Llenado parcial

`takeOffer` SHALL recibir un monto en pesos enteros dentro de los límites, calcular los TKLN con el precio de la oferta redondeando hacia abajo y descontarlos del saldo. MUST recibir los TKLN que espera quien firma y revertir si no son exactamente los calculados. MUST rechazar la oferta propia, pausada, cerrada o de una wallet suspendida, y montos que superen el saldo.

#### Scenario: Dos operaciones sobre una oferta

- **WHEN** una oferta de 100 TKLN a 1.000 pesos recibe una toma de 30.000 pesos y otra de 20.000
- **THEN** hay dos operaciones de 30 y 20 TKLN y quedan 50 disponibles

#### Scenario: Monto sobre el saldo

- **WHEN** se piden más TKLN de los disponibles
- **THEN** revierte con `InsufficientOffer`

#### Scenario: Monto distinto del esperado

- **WHEN** el id corresponde a otra oferta y los TKLN calculados difieren de los esperados
- **THEN** revierte con `UnexpectedAmount` y no se deposita nada

#### Scenario: Oferta propia

- **WHEN** el creador toma su oferta
- **THEN** revierte con `SelfTrade`

### Requirement: Cierre y pausa de ofertas

Solo el creador SHALL pausar, reanudar o cerrar su oferta, cuyos términos MUST NOT poder editarse. Cerrar una oferta de venta MUST acreditarle el saldo no tomado sin afectar las operaciones abiertas.

#### Scenario: Cierre con una operación abierta

- **WHEN** se cierra una oferta con 50 TKLN libres y 30 en una operación
- **THEN** se acreditan 50 y la operación de 30 continúa

### Requirement: Declaración de pago

Solo el comprador SHALL llamar `markPaid`, desde `AwaitingPayment`, con un compromiso de comprobante distinto de cero. `markPaid` MUST NOT transferir TKLN.

#### Scenario: Pago declarado

- **WHEN** el comprador declara el pago
- **THEN** la operación pasa a `Paid` y los TKLN siguen retenidos

#### Scenario: Declara quien no es el comprador

- **WHEN** el vendedor u otra cuenta llama `markPaid`
- **THEN** revierte con `NotBuyer`

### Requirement: Liberación por el vendedor

Solo el vendedor SHALL liberar una operación `AwaitingPayment`, `Paid` o `Disputed`, acreditando todos los TKLN al comprador. Ningún plazo MUST liberar los TKLN a favor del comprador.

#### Scenario: Liberación

- **WHEN** el vendedor libera una operación `Paid`
- **THEN** queda `Released` y el comprador puede retirar los TKLN

#### Scenario: Vendedor ausente

- **WHEN** pasan 30 días desde `markPaid` sin liberación ni disputa
- **THEN** la operación sigue `Paid` y los TKLN siguen retenidos

### Requirement: Cancelación y vencimiento

El comprador SHALL poder cancelar mientras la operación no haya terminado. Cualquiera SHALL poder cancelar una `AwaitingPayment` desde 30 minutos después de vencer su plazo, y MUST NOT poder cancelar por vencimiento una `Paid`. Los TKLN MUST volver a la oferta de venta si sigue abierta o, si no, al saldo retirable del vendedor. Si la oferta es de compra y sigue abierta, el monto cancelado MUST volver a estar disponible en ella.

#### Scenario: Plazo vencido sin pago

- **WHEN** pasan 30 minutos del vencimiento y un tercero llama `cancelExpired`
- **THEN** la operación queda `Cancelled` y los TKLN vuelven a la oferta

#### Scenario: Declaración durante la gracia

- **WHEN** el comprador llama `markPaid` un minuto después de vencer el plazo
- **THEN** la operación pasa a `Paid`, porque `cancelExpired` aún revierte con `TooEarly`

#### Scenario: Oferta de compra tomada y vencida

- **WHEN** se cancela por vencimiento una operación de una oferta de compra abierta
- **THEN** los TKLN se acreditan al vendedor y la oferta recupera ese monto

#### Scenario: Pago ya declarado

- **WHEN** el vendedor llama `cancelExpired` en una operación `Paid`
- **THEN** revierte con `InvalidTradeStatus`

#### Scenario: Oferta ya cerrada

- **WHEN** se cancela una operación de una oferta de venta cerrada
- **THEN** los TKLN se acreditan al vendedor

### Requirement: Disputa y árbitro

Cualquiera de las partes SHALL abrir una disputa desde `Paid`. Solo `ARBITER_ROLE` SHALL resolverla, repartiendo entre comprador y vendedor de 0 a 10.000 pb, con una URI de acta sin datos personales. El árbitro MUST NOT ser parte de la operación ni resolver antes de 48 horas de abierta la disputa.

#### Scenario: Comprobante sin abono

- **WHEN** el árbitro resuelve con 0 pb para el comprador
- **THEN** todos los TKLN se acreditan al vendedor y la operación queda `Resolved`

#### Scenario: Pago incompleto

- **WHEN** resuelve con 6.000 pb
- **THEN** el comprador recibe el 60 % y el vendedor el 40 %

#### Scenario: Fallo inmediato

- **WHEN** el árbitro resuelve antes de 48 horas de la disputa
- **THEN** revierte con `TooEarly`

#### Scenario: Árbitro interesado

- **WHEN** el árbitro es el comprador o el vendedor
- **THEN** revierte con `ArbiterIsParty`

### Requirement: Escalamiento

Pasados 14 días de la disputa sin resolución, `ESCALATION_ROLE` también SHALL poder resolverla. Ninguna cuenta MUST tener a la vez `ARBITER_ROLE` y `ESCALATION_ROLE`, y al desplegar el admin MUST NOT ser ninguno de los dos. Una cuenta que reciba uno de esos roles después del despliegue MUST esperar 14 días para resolver. El vencimiento MUST NOT repartir los TKLN por sí solo.

#### Scenario: Escalamiento anticipado

- **WHEN** la cuenta de escalamiento resuelve antes de 14 días
- **THEN** revierte con `TooEarly`

#### Scenario: Roles combinados

- **WHEN** el admin concede ambos roles a una cuenta
- **THEN** la segunda concesión revierte

#### Scenario: Roles cambiados durante una disputa

- **WHEN** el admin nombra árbitro a otra cuenta, o a la de escalamiento, con una disputa abierta
- **THEN** esa cuenta no puede resolver hasta 14 días después de su nombramiento

### Requirement: Límites del contrato

`P2PEscrow` SHALL aplicar un máximo de pesos por operación (200.000 inicial) y de operaciones sin terminar por comprador (5 inicial), ambos ajustables por `PARAMETERS_ROLE` sin afectar operaciones abiertas. Una operación MUST ocupar cupo hasta quedar `Released`, `Cancelled` o `Resolved`.

#### Scenario: Sexta operación sin terminar

- **WHEN** un comprador con cinco operaciones sin terminar abre otra
- **THEN** revierte con `TooManyOpenTrades`

#### Scenario: Pagos declarados sin pagar

- **WHEN** un comprador declara pagadas sus cinco operaciones
- **THEN** el cupo sigue ocupado y no puede tomar otra

#### Scenario: Monto sobre el máximo

- **WHEN** se toma una oferta por 200.001 pesos
- **THEN** revierte con `InvalidLimits`

### Requirement: Retiros y conservación de saldo

Los TKLN acreditados SHALL retirarse con `withdraw`, ejecutable por cualquiera y siempre hacia su dueño. El saldo del contrato MUST ser igual a la suma de ofertas de venta, operaciones abiertas y montos por retirar.

#### Scenario: Wallet que rechaza tokens

- **WHEN** el comprador es un contrato que rechaza ERC-1155 y el vendedor libera
- **THEN** la operación queda `Released` y solo falla el retiro del comprador

### Requirement: Pausa del intercambio

La pausa SHALL bloquear crear y tomar ofertas, y MUST NOT bloquear pagar, liberar, cancelar, disputar, resolver, cerrar ni retirar.

#### Scenario: Liberación en pausa

- **WHEN** el vendedor libera con el contrato pausado
- **THEN** la operación queda `Released`

### Requirement: Banco simulado

El backend SHALL generar un titular y una cuenta ficticios por wallet, rotulados "SIMULADO", y permitir simular una transferencia correcta, incompleta, desde un tercero, con comprobante sin abono o reversada. Cada transferencia simulada SHALL tener un número de operación que MUST NOT aceptarse en otra operación. La aplicación MUST NOT ofrecer campos para escribir datos bancarios reales.

#### Scenario: Comprobante sin abono

- **WHEN** el comprador simula un comprobante sin abono
- **THEN** el vendedor ve el comprobante, pero su cartola simulada no muestra el ingreso

#### Scenario: Comprobante reutilizado

- **WHEN** se presenta un número de operación ya usado
- **THEN** el backend responde 409 `receipt_reused`

#### Scenario: Transferencia desde un tercero

- **WHEN** se simula un pago desde un tercero
- **THEN** el vendedor ve que el titular no coincide con el declarado y se le recomienda no liberar

### Requirement: Integridad de los datos de cobro

La web del comprador SHALL comparar los datos de cobro descifrados con el compromiso de la operación antes de mostrarlos. Si no coinciden, MUST ocultarlos y ofrecer cancelar.

#### Scenario: Datos alterados en el backend

- **WHEN** la base de datos devuelve una cuenta distinta de la comprometida
- **THEN** la web no la muestra y advierte que fue alterada

### Requirement: Controles antes de liberar

La web SHALL mostrar el código único de la operación, el titular declarado del pagador y el aviso de que un comprobante no prueba el pago. Antes de liberar, el vendedor MUST escribir el monto que ve en su cartola, y la web MUST detenerse si difiere del pactado.

#### Scenario: Monto distinto

- **WHEN** el vendedor escribe un monto menor que el pactado
- **THEN** no se pide la firma y se ofrece abrir una disputa

### Requirement: Historial de contrapartes

Antes de tomar una oferta, la web SHALL mostrar operaciones terminadas, contrapartes distintas, tasa de vencimiento, disputas perdidas y antigüedad, sin contar pares recíprocos ni repetidos. El volumen MUST NOT generar recompensas, puntos ni mejor posición.

#### Scenario: Historial entre dos wallets

- **WHEN** dos wallets cierran veinte operaciones entre sí
- **THEN** cada una muestra una sola contraparte distinta

### Requirement: Precio de referencia

La API SHALL calcular la mediana de operaciones `Released` de los últimos 30 días, con una por par de wallets y sin cuentas ocultas, solo si hay al menos 5 operaciones, 5 compradores y 5 vendedores distintos. MUST rotularse como simulada y MUST NOT usarse en ningún contrato.

#### Scenario: Datos insuficientes

- **WHEN** hay cuatro operaciones válidas
- **THEN** la API responde sin precio y la web muestra "sin referencia"

#### Scenario: Oferta alejada

- **WHEN** una oferta se aparta más de 30 % de la referencia
- **THEN** se muestra una advertencia y se puede continuar
