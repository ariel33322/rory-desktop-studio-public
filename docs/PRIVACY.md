# Privacidad / Privacy

## Español

**Local.** Los ajustes, memoria y conversaciones permanecen en los directorios de datos de Rory. Selecciona **Solo local** tanto para IA como para voz. El reconocimiento se ejecuta localmente. Micrófono, activación por nombre y respuestas habladas están apagados al instalar. llama.cpp usa socket Unix y namespace de red obligatorio. Los servidores gestionados o compatibles mediante TCP se limitan a IP loopback. Un backend instalado por el usuario puede tener sus propias conexiones. Para una prueba de aislamiento usa llama.cpp dentro de un namespace.

**Gemini.** Con autorización explícita y un modo en línea, Rory envía instrucciones de personalidad, texto de la solicitud o su transcripción, historial contextual y memorias seleccionadas según ajustes. También envía el modelo y los parámetros de inferencia. El audio del micrófono, todo el archivo SQLite y las credenciales de otros servicios quedan en el equipo. La consulta del catálogo envía autenticación, sin conversación. Los términos para servicios no pagados contemplan uso de contenido enviado y respuestas para mejorar productos y posible revisión humana. Las condiciones publicadas incluyen restricciones de región, edad y uso profesional. Google exige servicios de pago al poner clientes API a disposición de usuarios en el EEE, Suiza o Reino Unido. Revisa la aplicabilidad antes de distribuir o activar la integración. [Términos de Gemini](https://aistudio.google.com/docs/terms)

**Imágenes y documentos.** Una imagen adjunta solo sale del equipo si confirmas el destino que muestra el chat. El texto de los archivos que Rory lee con sus acciones se queda en el equipo; el de un documento que adjuntes se envía al proveedor que responda. Usa **Solo local** si no quieres que salga.

**Compañera de juego.** Usa solo Gemini. Tras autorizarlo en Ajustes y confirmar ventana y duración en el chat, envía a Google un fotograma de esa ventana cada dos segundos en directo, o cada 30 a 120 s en los otros ritmos. No guarda las imágenes, muestra un indicador mientras dura y cada arranque empieza sin permiso. Lo que aparezca en la ventana, incluidos chats y nombres de otras personas, también se envía.

**Internet.** Apagado al instalar. Al activarlo, tus búsquedas llegan a Wikipedia, DuckDuckGo, BBC Mundo, DW, NASA, Openverse, Wikimedia, Open-Meteo o Frankfurter según la pregunta, y a Tavily si guardas su clave. Las páginas que Rory abra ven tu dirección IP. Pedir música o videos consulta YouTube.

**Thermal Control, Voice Studio y monitor de IA.** No envían datos. El monitor lee en el equipo los registros de cuota de Claude Code y Codex. El centro de actualizaciones consulta los repositorios de tu distribución, AUR y Flathub.

**ElevenLabs.** Con autorización y un modo de voz en línea, recibe las frases a sintetizar, Voice ID, modelo, idioma cuando corresponde y ajustes de síntesis. Recibe la clave en cabecera. Las consultas explícitas de catálogo y saldo usan la clave sin enviar conversaciones. Rory no envía el micrófono, texto del usuario, archivos o la base de datos a ElevenLabs. Una frase de respuesta puede repetir texto personal, por lo que su contenido sigue siendo relevante para la privacidad. El plan gratuito tiene restricciones de uso y la política contempla tratamiento de entradas y salidas. El usuario puede revisar **Terms and Privacy → Data use** para optar por excluir el uso de contenido para entrenamiento en los términos aplicables. Esto no vuelve local la síntesis ni elimina procesamientos necesarios para prestar el servicio. [Política de privacidad](https://elevenlabs.io/privacy-policy) · [Términos](https://elevenlabs.io/terms-of-use) · [Términos EEE](https://elevenlabs.io/terms-of-use-eu)

## English

**Local.** Select Local separately for AI and speech. Wake-word recognition, microphone capture and spoken replies are off by default. llama.cpp is required to use a Unix socket and a network namespace. Compatible TCP backends are limited to loopback IPs. A user-managed server can have its own networking behavior.

**Gemini.** After explicit consent and selection of an online mode, Rory sends personality instructions, the current text or transcript, selected conversation context and memories, and model settings. Audio and the local database remain on-device. Catalog requests include authentication without conversation content. Google's Unpaid Services terms cover the use of submissions and responses to improve products and possible human review. The terms cover age, region and professional use and require paid services when making API clients available in the EEA, Switzerland, or the UK. Check applicability before distribution or activation. [Gemini terms](https://aistudio.google.com/docs/terms)

**Images and documents.** An attached image leaves the computer only after you confirm the destination shown in the chat. Text from files Rory reads through its actions stays local; text from a document you attach goes to whichever provider answers. Use **Solo local** to keep it on-device.

**Game companion.** Gemini only. After you authorize it in Settings and confirm window and duration in the chat, it sends Google one frame of that window every two seconds in live mode, or every 30 to 120 s otherwise. Images are not stored, an indicator stays visible, and every start begins without permission. Anything shown in the window, including other people's chats and names, is sent too.

**Internet.** Off by default. Once enabled, queries reach Wikipedia, DuckDuckGo, BBC Mundo, DW, NASA, Openverse, Wikimedia, Open-Meteo or Frankfurter depending on the question, and Tavily if you save its key. Pages Rory opens see your IP address. Music and video requests query YouTube.

**Thermal Control, Voice Studio and AI monitor.** They send no data. The monitor reads Claude Code and Codex quota records locally. The update center queries your distribution repositories, AUR and Flathub.

**ElevenLabs.** After consent, online synthesis sends reply sentences, voice ID, model, applicable language and voice settings. A reply can quote user-provided content. Credentials are in a header. Explicit balance and catalog queries send no conversation. Free usage is restricted, and the privacy terms describe processing of inputs and outputs. Check **Terms and Privacy → Data use** for applicable training opt-out settings. An opt-out does not make synthesis local. [Privacy policy](https://elevenlabs.io/privacy-policy) · [Terms](https://elevenlabs.io/terms-of-use) · [EEA terms](https://elevenlabs.io/terms-of-use-eu)

Términos consultados / Terms checked: 2026-12-02.
