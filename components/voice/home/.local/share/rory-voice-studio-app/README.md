# Rory Voice Studio

Abre **Rory Voice Studio** desde el menú de aplicaciones o ejecuta `~/.local/bin/rory-voice-studio`.

## Diseñar y escuchar

1. En **Voz**, elige idioma y voz. La biblioteca permite abrir las 41 voces probadas. El texto se pronuncia en el idioma elegido, sin traducción.
2. Elige un estilo y afina los controles. Cada receta cambia velocidad, tono, volumen y pausas. Puedes editar las cifras junto a los deslizadores. Restaurar Dora restablece el editor sin cambiar Rory.
3. Escribe una frase o escógela en **Pruebas**. Pulsa **Generar audio**. El primer uso carga el modelo. La síntesis se ejecuta en otro proceso y **Detener** también cancela la generación. Los cambios mientras se sintetiza requieren volver a generar.
4. **A** genera y reproduce Dora original en español. **B** usa la versión editada. La comparación mantiene el texto. Si la muestra ya se generó, la reproduce desde la memoria. **Guardar WAV** exporta la muestra visible, A o B, a 24 kHz mono, 16 bits.
5. **Guardar perfil** guarda los parámetros, sin texto ni audio. Escribe otro nombre para guardar una variante. En **Perfiles** puedes abrir, duplicar, renombrar, eliminar e intercambiar JSON. El perfil Dora original está protegido.

## Aplicación y reversión

En la integración estándar, **Aplicar a Rory** activa Dora española offline, velocidad y volumen usando el socket local de Rory. Los demás efectos están disponibles en Studio y en WAV. El editor pide confirmación para aplicar solo los valores admitidos. Si Rory está hablando espera a que termine. **Ajustes → Restaurar respaldo** recupera los parámetros anteriores, incluida la voz de otro motor. Cambiar o eliminar un perfil guardado no cambia automáticamente la voz activa.

## Límites

Kokoro controla locutor, idioma, velocidad y pausas. El tono utiliza FFmpeg con Rubber Band y se mide en semitonos. La normalización fija los picos cerca de −1 dB antes de aplicar volumen. Las pausas de frase amplían silencios que detecta el motor. La pausa personalizada de coma separa fragmentos tras coma, punto y coma o dos puntos seguidos de espacio. Puede cambiar la entonación. Los estilos son aproximaciones acústicas. Susurro baja el volumen y ralentiza la voz, sin generar fonación susurrada. Los estilos no entrenan ni clonan voces.

## Archivos

- Código y pruebas en `~/.local/share/rory-voice-studio-app`.
- Perfiles, preferencias y respaldos de voz en `~/.local/share/rory-voice-studio`.
- Kokoro se ejecuta con la instalación que crea `rory-setup-dora` en `~/.local/share/rory-assistant-app/runtime/voice/kokoro`, usando un espacio de red aislado.
- `test_studio.py` usa perfiles temporales.
