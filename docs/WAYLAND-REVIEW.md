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

## Ghostty · revisión del escritorio vigente

Abre un terminal nuevo de Ghostty en tu sesión Hyprland y ejecuta:

```sh
cd "$HOME/rory-release-v0.1.0-alpha"
git branch --show-current           # release/v0.1.0-alpha-current
installer/wayland-review.sh /ruta/a/tu-avatar.vrm
```

Dentro de la shell de revisión, usa **las rutas del HOME temporal** que el lanzador preparó.

```sh
qs ipc -p "$HOME/rory-hyprland/shell.qml" call rory toggleStudio
qs ipc -p "$HOME/rory-hyprland/shell.qml" call rory toggleMonitor
qs ipc -p "$HOME/crimson-noir/shell.qml" call crimsonNoir open
rory diagnose
```

### Lista de comprobaciones

- **Coexistencia.** Las instancias de prueba aparecen sobre las ya abiertas. Abre Studio, el teléfono de Crimson, el avatar y el chat. Comprueba que abren y cierran desde el IPC de las rutas temporales. La revisión no agrega enlaces de teclado ni recarga Hyprland.
- **Studio.** Cambia de tema, prueba el editor de reloj y sus perfiles, elige un fondo propio, cambia barras y taskbars, activa una capa del visualizador y abre el monitor y su overlay. Restablece un ajuste en la instancia temporal y comprueba la persistencia si decides reiniciarla.
- **Decoraciones.** Importa un SVG o PNG propio compatible desde el editor, actívalo en una superficie y verifica que Studio y el teléfono leen el documento temporal compartido. Usa contenido propio y evita cambiar el fondo de una instancia externa.
- **Crimson.** Prueba el teléfono, el cajón, el dock y el organizador. Pon una app en favoritos, arrastra otra a una carpeta, mueve un icono del dock, verifica la vista previa desde Studio y prueba un fondo de inicio y otro de bloqueo. Usa apps de prueba al verificar lanzamientos.
- **Avatar y Assistant.** Importa el VRM local, comprueba foco y animación disponible y prueba primero texto con el simulador. Sigue los pasos anteriores para IA local, audio local y proveedores externos. Gemini y ElevenLabs requieren autorización y credenciales distintas.
- **Aislamiento.** El compositor y PipeWire se comparten. El bus D-Bus de revisión está separado. MPRIS y notificaciones deben probarse con un emisor de prueba lanzado desde la misma shell. Evita operar controles de energía, volumen, servicios del sistema, grabación y otros controles que cambien estado global.

### Recuperación

Escribe `exit` en la shell de revisión. El lanzador detiene su núcleo y avatar por los sockets privados, y sus dos procesos Quickshell por PID. Si la shell se congela, abre otra terminal y usa el directorio privado que el lanzador imprimió. Reemplaza el ejemplo antes de ejecutar:

```sh
trial=/ruta/privada/anunciada
app="$trial/home/.local/share/rory-assistant-app"
env RORY_HOME="$trial/assistant" RORY_RUNTIME="$trial/ipc/core" \
    RORY_AVATAR_SOCK="$trial/ipc/avatar/control.sock" "$app/assistant/bin/rory" stop --all
cat "$trial/assistant/review-qs.pids"
ps -o pid,args -p "$(paste -sd, "$trial/assistant/review-qs.pids")"
```

Si queda un proceso de prueba, verifica en `ps` que su ruta QML pertenece a ese directorio temporal y solo entonces termina ese PID. No uses `killall` o `pkill qs`. La recuperación no requiere reiniciar ni recargar el escritorio personal. Los datos temporales permanecen privados para la inspección que autorices.

### Regresión de avatares importados y D-Bus

Repite el lanzamiento con el VRM que quedaba en pose T. Sin proporcionar un VRMA, espera la pose de reposo genérica. Mueve el cursor cerca de la cara durante varios segundos, retíralo y comprueba que la cabeza vuelve a la pose previa. Repite después de ocultar y mostrar el avatar. Puedes usar `rory-avatar set-follow-cursor enabled=false` en la shell aislada para comprobar el retorno a reposo con el seguimiento desactivado.

La sesión aislada permite que sus aplicaciones publiquen nombres, como hacen MPRIS y las notificaciones, y no carga directorios de activación de la sesión normal. En la shell de revisión, comprueba que `org.freedesktop.systemd1` no aparece entre los servicios activables. Revisa también los logs de Studio y Crimson tras interactuar con la interfaz y abrir el panel de batería.

```sh
gdbus call --session --dest org.freedesktop.DBus \
  --object-path /org/freedesktop/DBus --method org.freedesktop.DBus.ListActivatableNames
```
