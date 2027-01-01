# Spec Delta

## ADDED Requirements

### Requirement: Edición sin pérdida de datos
Al guardar una edición desde la aplicación, la metadata nueva SHALL conservar sin cambios los campos entregados por la API que la tienda no modificó, incluidas imágenes adicionales, condición, CO2e estimado y certificaciones. Si una imagen entregada no se puede conservar, MUST NOT enviarse la transacción. Limitación conocida: las imágenes adicionales que la API omite por su origen no llegan a la aplicación y se pierden sin aviso al cambiar los textos o la producción.

#### Scenario: Cambio de descripción
- **WHEN** la tienda cambia solo la descripción de una publicación con tres imágenes, condición y certificaciones
- **THEN** la metadata nueva difiere de la anterior solo en la descripción

#### Scenario: Imagen no recuperable
- **WHEN** una de las imágenes no se puede convertir en una URI permitida
- **THEN** la edición se detiene con un mensaje y la publicación no cambia

#### Scenario: Cambio de precio o stock
- **WHEN** la tienda cambia solo el precio o el stock
- **THEN** se reutiliza la URI vigente y no se sube metadata nueva

### Requirement: Stock vigente al editar
Antes de pedir la firma de una edición, la aplicación SHALL releer el stock on-chain. Si la tienda no lo cambió, MUST enviar el vigente; si lo cambió y el vigente difiere del mostrado, MUST detenerse y mostrar el valor nuevo.

#### Scenario: Venta mientras se edita el precio
- **WHEN** se venden 3 de 10 unidades mientras la tienda edita solo el precio
- **THEN** la edición se envía con stock 7

#### Scenario: Venta mientras se edita el stock
- **WHEN** la tienda escribe un stock nuevo y el stock on-chain cambió desde que abrió el formulario
- **THEN** no se pide firma y se muestra el stock vigente

#### Scenario: Pedidos abiertos
- **WHEN** la publicación tiene pedidos abiertos
- **THEN** el formulario aclara que el stock son unidades disponibles y que un reembolso antes del envío las repone

### Requirement: Retiro de saldo en POR
El panel de retiro SHALL mostrar y permitir retirar el saldo acreditado en TKLN, REC y POR.

#### Scenario: Saldo en POR
- **WHEN** una cuenta tiene saldo acreditado en POR
- **THEN** ve el monto y puede retirarlo

### Requirement: Origen del banner
El backend MUST rechazar la metadata de una tienda cuyo banner esté en un host no permitido, con la misma regla que el logo.

#### Scenario: Banner en un host ajeno
- **WHEN** se sube un perfil con un banner en un host no permitido
- **THEN** responde 422 `invalid_media_uri` y no se guarda
