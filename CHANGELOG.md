# Changelog

## v0.2.0 Alpha

- **Rory Thermal Control** (`thermal`): temperaturas, consumo, límites, historial y avisos en una ventana. Sin administrador y sin escribir en los ventiladores.
- **Rory Voice Studio** (`voice`): diseña voces Kokoro, compáralas y aplícalas a Rory. `rory-setup-dora` instala la voz con versiones y sumas fijadas.
- Studio: modos del escritorio (Super+M), historial del portapapeles (Super+V), selector de ventanas (Alt+Tab), avisos de captura, monitor de cuotas de IA, centro de actualizaciones y nuevos diseños de barras.
- Assistant: documentos e imágenes adjuntas, acciones del escritorio y de música, búsqueda web, personalidad y emociones, y compañera de juego con Gemini. Todo lo que usa Internet empieza apagado y pide autorización.
- El tono de aviso se sintetiza en el equipo. No se distribuyen audios, capturas ni logotipos de terceros.
- Grabación siempre en 1920 × 1080.
- Instalador: al actualizar reconoce sus propios atajos con la configuración Lua de Hyprland. Antes los tomaba por ajenos y se detenía.

## v0.1.0 Alpha

- Distribución modular de Studio, Crimson Noir y Assistant. Instalación con plan y reversión para cada usuario.
- Assistant con IA local GGUF, Gemini, memoria y voz opcional de dispositivo o ElevenLabs.
- Motor VRM con importación local y recursos personales separados de Git.
- Defaults portables para CPU y modo local, instalación de motores con sumas fijadas y documentación bilingüe.
- Cierre del destino de la clave de ElevenLabs al endpoint oficial y redacción antes de extraer errores.
- Migra Studio y Crimson Noir al código local vigente, incluido monitor, teléfono y organizador. Separa el arte y los perfiles de usuario y corrige dependencias ausentes del dock independiente.
