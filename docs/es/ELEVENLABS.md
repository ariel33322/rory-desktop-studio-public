# ElevenLabs

[English](../en/ELEVENLABS.md) · [Guía rápida](GUIA-RAPIDA.md)

Servicio opcional. Documentación consultada el **2 de diciembre de 2026**. El plan, los modelos, las licencias de salida y los límites dependen de la cuenta.

1. Crea una cuenta en ElevenLabs. Revisa el plan y el saldo antes de generar.
2. Desde **Voices → My Voices**, abre **Voice Design**, describe una voz nueva, escucha las opciones y guarda una. Usa una identidad vocal original, con los derechos y consentimientos aplicables.
3. En **My Voices**, abre el menú de la voz guardada y usa **Copy voice ID**. Usa una voz de tu cuenta. El plan gratuito restringe el acceso a voces de la biblioteca pública por API.
4. En el panel de API, crea una clave **restringida**. Habilita **Text to Speech** para sintetizar. Para consultar los catálogos y el saldo desde Rory, añade lectura de **Voices**, **Models** y **User/Subscription** según las opciones de tu panel. Puedes introducir el ID manualmente si omites el permiso de lectura de voces. El diseño se hace en la web, por lo que la clave de Rory no necesita permisos de creación o clonación. Fija una cuota de créditos en la clave, si el panel la ofrece, y evita habilitar productos ajenos a la síntesis.
5. En **Ajustes → Voz → Proveedor de voz**, guarda tu clave, escribe el ID o selecciona tu voz después de **Actualizar**, y selecciona un modelo compatible que aparezca en tu cuenta. El informe de desarrollo recomienda **Eleven v4 Turbo** cuando esté disponible.
6. Fija límites diarios y por período en Rory. Consulta el saldo con **Actualizar**, pulsa **Probar ElevenLabs** una vez y compara la deducción real. El contador local estima el coste, que puede variar por modelo, plan o contenido enviado. Los límites del proveedor y el saldo tienen prioridad.
7. Usa **Automático** con respaldo local habilitado e instala las voces offline. **Solo ElevenLabs** avisa si el proveedor falla. **Solo local** sintetiza sin enviar el texto. **Silencioso** deja solo texto. La elección de IA y de voz son independientes.

**Procedimiento general de Voice Design.** Describe una voz original en español, especifica el registro y el ritmo deseados, y compara varias muestras con una frase breve propia antes de guardar la voz.

[ElevenLabs](https://elevenlabs.io/) · [Voice Design](https://elevenlabs.io/voice-design) · [Text to Speech](https://elevenlabs.io/docs/overview/capabilities/text-to-speech) · [Precios](https://elevenlabs.io/pricing/api)

## Voz y prueba

El informe registra una voz **adulta, dulce, coqueta y traviesa**. La frase real del botón es «Hola, soy Rory. ¿Me estabas buscando? Qué casualidad… yo también a ti.». El prompt exacto de Voice Design, otros diálogos y ajustes finales quedan pendientes de confirmación del mantenedor. El mantenedor comprobó el servicio real y consideró satisfactoria la calidad. Las cifras de laboratorio con servidor simulado se documentan por separado.

El audio llega en fragmentos PCM con marcas por carácter. Rory aproxima los movimientos de boca y puede usar la información de los fonemas del motor local. La latencia depende de red, modelo y equipo. Al interrumpir se corta la lectura de red y la cola local. Una frase ya aceptada puede consumir créditos aunque se haya cancelado. La interpretación emocional depende del modelo y del tono configurado. La etiqueta emocional generada por la IA llega al final y no guía las frases ya habladas.

**Errores.** Un 401 indica revisar la clave. Para 402 o cuota agotada revisa saldo y límites. Para 403 revisa permisos y restricciones de voz, para 404 el ID y para 422 los ajustes del modelo. Un 429 o un fallo de red puede activar una pausa temporal y el respaldo local. Un corte después de iniciada una frase conserva el audio recibido y las frases siguientes pueden pasar al respaldo. El plan gratuito puede limitar concurrencia, voces y uso comercial de la salida. Consulta las condiciones de tu cuenta antes de redistribuir audio.

Como punto de partida, el código de Rory fija estabilidad 0,5, similitud 0,75 y velocidad 1,0. Son valores predeterminados de la integración. El límite inicial estimado es de 300 créditos al día y 7000 por período. Ajusta estas cifras según tu plan y confirma el saldo real.

Antes de usar el catálogo o la generación externa, selecciona un modo en línea y activa el consentimiento explícito de ese proveedor. Guardar una clave no autoriza el envío. [Datos enviados y condiciones](../PRIVACY.md).

La comprobación en vivo del mantenedor se realizó en su instalación personal. La validación de esta distribución no incluyó solicitudes a ElevenLabs.
