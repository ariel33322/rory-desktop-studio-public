# Validación real aislada

Desde la terminal de Hyprland, ejecuta el siguiente comando con un VRM 1.0 autorizado para uso local. El script prueba primero el socket Wayland. Crea directorios y sockets privados para Assistant y el avatar y usa un bus de sesión separado. Emplea el compositor y audio de la sesión actual. Deshabilita los atajos de Rory y no importa configuraciones, credenciales o historial de la instalación habitual.

```sh
installer/wayland-review.sh /ruta/a/tu-avatar.vrm
```

1. Con el proveedor simulado, confirma barra y controles de Studio, dock de Crimson, avatar importado y chat. Comprueba un turno de texto y los estados del avatar. Evita operaciones del escritorio que cambien servicios del sistema o preferencias globales. Verifica permisos con `rory diagnose`.
2. Ejecuta `rory-setup-local` y `rory-setup-voice` si deseas descargar los artefactos verificados en el entorno aislado. Desactiva el simulador. En **Solo local** para IA y voz, prueba texto, reproducción y pulsar para hablar. Mantén apagada la activación por nombre durante esta comprobación.
3. Gemini requiere autorización separada del usuario. Comprueba el plan y términos aplicables. Usa una clave tuya en la interfaz de prueba, selecciona Gemini, activa el consentimiento explícito y prueba una sola petición sintética en **Solo nube**. Verifica la insignia del proveedor.
4. ElevenLabs requiere otra autorización. Usa una clave restringida tuya y el Voice ID de una voz de tu cuenta. Después de autorizar el envío y verificar el saldo, usa una prueba breve. Comprueba aviso del proveedor, audio, visemas y cancelación. Vuelve a **Solo local** y verifica el respaldo. Guarda los resultados sin clave, Voice ID ni conversaciones personales.
5. Revoca las credenciales temporales en los proveedores si corresponde. Escribe `exit` para detener los procesos de revisión. Los registros quedan en el directorio privado anunciado. Usa el comando de diagnóstico y adjunta solo material censurado.

En esta sesión, la conexión al socket Wayland se rechazó con EPERM antes de crear la instalación de revisión. Las pruebas de proveedor en vivo se mantienen separadas de la auditoría automática.
