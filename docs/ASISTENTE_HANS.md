# Asistente HANS

Chat del panel de administración (menú **Asistente HANS**, `/admin/asistente`) para cargar pedidos,
gastos, compras y cobros, y para consultar saldos, pedidos y precios, con texto y fotos.
Usa la API oficial de Anthropic (Claude) directamente, sin intermediarios.

## Cómo funciona

1. El administrador escribe o manda fotos. La respuesta se arma en segundo plano
   (`AssistantReplyJob`, adaptador `:async` de ActiveJob) y el chat consulta el estado cada 1,5 s.
   Así no se corta por el límite de 30 s del router de Heroku.
2. Claude solo puede usar herramientas del backend (`app/services/assistant/tools.rb`):
   - **Consultas de solo lectura:** clientes, productos y precios, catálogo minorista, cuenta
     corriente, pedidos, categorías de gasto, proveedores y fechas de entrega.
   - **`proponer_*`:** validan contra la base real y guardan una `AssistantProposal` **pendiente**.
   - No hay SQL libre, ni borrado, ni edición de registros históricos.
3. Una propuesta pendiente **no toca** ventas, gastos, stock ni saldos. Se registra solo cuando un
   administrador toca **Confirmar** (`Assistant::ConfirmProposal`). La confirmación:
   - usa los mismos servicios que la carga manual (`Orders::AdminBuilder`, `Retail::SaveOrder`,
     `Finance::SaveExpense`/`SavePurchase`, `CustomerAccounts::RegisterPayment`);
   - es idempotente: bloquea la propuesta y ejecuta en la misma transacción, así que un doble clic
     o un reintento devuelve el mismo registro.
4. **Modificar** se hace por chat. La propuesta nueva reemplaza a la anterior y queda la cadena de
   correcciones. **Cancelar** la descarta.
5. Los gastos nunca se asumen pagados: si no se dice, quedan pendientes de pago. La foto del
   comprobante se adjunta al gasto como `AdministrationAttachment`, igual que en la carga manual.
6. El historial (`/admin/asistente/historial`) guarda, por cada operación:
   - usuario, fecha y mensaje original (con sus fotos);
   - propuesta y correcciones;
   - quién confirmó y cuándo;
   - resultado, con un enlace al registro creado.

   También muestra el consumo de tokens del mes.

## Operaciones y consultas

**Propuestas (siempre con confirmación):**
- **Pedido mayorista:**
  - precio de lista, precio especial por producto o total acordado;
  - excepción administrativa para productos no habilitados, solo si el usuario la pide.
- **Pedido minorista:** todo lo que admite la carga manual:
  - productos de la tienda, cajas Mix con sabores e ítems libres;
  - zona de envío o importe, horario, email;
  - transferencia, efectivo, Openpay u otro;
  - total acordado.
  - Los sabores se pueden indicar por caja o dejar que el sistema los reparta (`Assistant::BoxDistribution`), respetando la capacidad de cada caja y el total de cada sabor.
- **Total acordado:** se reparte en los precios unitarios (`Assistant::PriceAdjustment`), el mismo mecanismo de la carga manual. El total queda exacto y la tarjeta muestra precio de lista, ajuste y total.
- **Otras operaciones:** gasto, compra de mercadería, cobro de cliente mayorista, cobro de pedido minorista y pago a proveedor.
- **Correcciones:** se parte de los datos de la propuesta anterior y solo se cambia lo indicado.

**Consultas económicas** (`Assistant::Reports`): los importes los calcula siempre HANS, con los mismos servicios que sus reportes; Claude no suma ni resta.
- `resumen_cliente`:
  - pedidos y total del período, por fecha de entrega o de carga;
  - cobros recibidos en el período, por fecha de pago;
  - deuda total, deuda de períodos anteriores y saldo a favor.
- `productos_vendidos`: cantidades, presentaciones, precios unitarios e importes, mayorista o minorista.
- `resumen_periodo`: igual al tablero de Administración.
- **Facturación:** HANS no registra si un pedido está facturado. El asistente lo aclara y nunca presenta un pedido impago como "pendiente de facturar".

**No soportado (se hace desde cada pantalla):**
- anular o editar operaciones registradas;
- cambiar estados de pedidos;
- aplicar saldo a favor o anticipos;
- stock y repartos.

## Variables de entorno

| Variable | Obligatoria | Valor |
|---|---|---|
| `ANTHROPIC_API_KEY` | Sí | Clave de la API de Anthropic (secreta). |
| `HANS_ASSISTANT_ENABLED` | Sí, para activarlo | `true` enciende el asistente. Sin esta variable, o con otro valor, el asistente no aparece ni responde. |
| `HANS_ASSISTANT_MODEL` | No | Modelo. Por defecto `claude-opus-5-5`. |
| `HANS_ASSISTANT_EFFORT` | No | `low`, `medium` (por defecto) o `high`. |
| `HANS_ASSISTANT_HOURLY_LIMIT` | No | Mensajes por administrador por hora (por defecto 40). |
| `HANS_ASSISTANT_DAILY_LIMIT` | No | Mensajes por administrador por día (por defecto 200). |
| `HANS_ASSISTANT_TIMEOUT` | No | Segundos de espera por llamada a la API (por defecto 90). |

Para activarlo en producción, después del deploy:

```bash
heroku config:set HANS_ASSISTANT_ENABLED=true -a hans
```

Para apagarlo (el resto del sistema sigue igual):

```bash
heroku config:unset HANS_ASSISTANT_ENABLED -a hans
```

## Límites

- Hasta 4 fotos por mensaje y 12 por conversación.
  - Cada foto se comprime en el navegador a 1600 px.
  - El servidor acepta JPG, PNG o WEBP de hasta 3 MB, verificando el contenido real del archivo.
- Hasta 4000 caracteres por mensaje y 80 entradas por conversación. Pasado eso, se pide empezar
  una conversación nueva.
- Hasta 8 vueltas de herramientas por respuesta.
- El servidor rechaza un mensaje mientras el asistente todavía responde el anterior.
- Los errores de la API (sin conexión, demora, límite, clave inválida) se muestran con un mensaje
  amable. No se registra nada y las propuestas de ese turno quedan anuladas.

## Privacidad y seguridad

- La clave solo vive en las variables de entorno. No se registra en logs ni llega al navegador.
- A Anthropic se envía solo lo necesario:
  - el mensaje y las fotos de la conversación;
  - los resultados de las consultas que Claude pide (por ejemplo, nombre de un cliente y su saldo).
- Los textos de las fotos y mensajes se tratan como datos, no como órdenes. Aunque el modelo se
  confundiera, no puede registrar nada sin la confirmación de un administrador.

## Audio (evaluación, no implementado)

La API de Anthropic no transcribe audio, así que hace falta un servicio de transcripción.

**Recomendado: OpenAI `gpt-4o-mini-transcribe`.**
- Buena precisión en español rioplatense.
- Unos USD 0,003 por minuto: 300 notas de voz de 1 minuto por mes son ~USD 1.
- Verificar el precio vigente antes de contratar.
- Alternativa: Deepgram Nova-3 (~USD 0,0043 por minuto).

**Flujo previsto:**
1. Botón de micrófono en el chat (MediaRecorder; en iPhone graba AAC/MP4).
2. Subida de hasta ~2 minutos.
3. Transcripción en el mismo job en segundo plano.
4. El texto transcripto se muestra en la burbuja del usuario y sigue el mismo flujo de siempre (propuesta y confirmación).
5. Se guarda `input_kind: "audio"` y el texto. El audio no se conserva.

**Variables previstas:**
- `OPENAI_API_KEY`;
- `HANS_ASSISTANT_TRANSCRIPTION=openai` (apagado si no está);
- `HANS_ASSISTANT_TRANSCRIPTION_MODEL` (por defecto `gpt-4o-mini-transcribe`).

## Pruebas

Las pruebas no llaman a la API real: `Assistant.llm_client_factory` se reemplaza por
`AssistantHelpers::FakeLlm`, que devuelve respuestas simuladas. Están en:

- `test/services/assistant/`
- `test/controllers/admin/assistant_test.rb`
