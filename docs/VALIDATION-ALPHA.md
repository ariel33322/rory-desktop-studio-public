# Validación de v0.1.0 Alpha / v0.1.0 Alpha validation

## Español

Pruebas de la distribución a partir de `1efa47b`, en la Acer Aspire E5-575G de referencia. Estos resultados no se extrapolan a otras distribuciones, equipos o compositores.

| Prueba | Resultado observado |
|---|---|
| Instalación limpia, desinstalación y reinstalación | Se extrajo el archivo verificado en un entorno aislado. Studio, Crimson Noir y Assistant se instalaron y reinstalaron. El instalador no creó una configuración principal de Hyprland. |
| Importación VRM 1.0 | Se importó un VRM local real. Su SHA-256 coincidió con el original y el archivo importado se conservó al desinstalar. El mantenedor comprobó visualmente la corrección de la pose T y del giro de cabeza de un segundo avatar en Hyprland. |
| Qwen, Piper, Whisper | Qwen 3.5 2B Q4_K_M generó texto en CPU. Piper produjo 2,52 s de audio en español. Whisper transcribió una muestra de cinco segundos en español. Los procesos se ejecutaron en un espacio de red cuyo único dispositivo era loopback y sin rutas externas. |
| Repetición | Se forzó una salida repetitiva con una gramática de llama.cpp. El detector de Rory la identificó en la salida real de Qwen y el arnés terminó y recogió el proceso. Este resultado no cubre el control de cancelación del chat. |
| Memoria y recuperación | SQLite persistió una memoria de prueba, convirtió una respuesta abandonada en «interrumpida» tras reabrir la base y creó el archivo con permisos 0600. |

La sesión de validación no pudo abrir los sockets Wayland, D-Bus ni PipeWire. El núcleo tampoco pudo crear su socket UNIX privado. Quedaron sin verificar en esa sesión el arranque y cierre integrados, los editores y atajos en el compositor, Crimson Noir completo, reproducción con visualizador, suspensión de recursos de la sesión, micrófono, sincronización labial e interrupciones desde la interfaz. Gemini y ElevenLabs se habían comprobado en la instalación personal del mantenedor. La verificación de esta distribución no envió solicitudes a esos servicios. Los resultados de los motores en la tabla son ejecuciones reales por componente. Las pruebas unitarias y los servicios simulados se registran por separado.

## English

The distribution was tested from `1efa47b` on the reference Acer Aspire E5-575G. These results apply to that system and provide no compatibility claim for other distributions, hardware or compositors.

| Test | Observed result |
|---|---|
| Clean install, uninstall and reinstall | Studio, Crimson Noir and Assistant installed from the verified archive in an isolated environment and reinstalled successfully. The installer left the main Hyprland configuration untouched. |
| VRM 1.0 import | A real local VRM imported with matching SHA-256 and survived uninstall. The maintainer visually confirmed the second avatar's T-pose and recurring head rotation fixes in Hyprland. |
| Qwen, Piper and Whisper | Qwen 3.5 2B Q4_K_M generated text on CPU. Piper produced 2.52 seconds of Spanish audio. Whisper transcribed a five-second Spanish recording. The only network device in the test namespace was loopback, with no external routes. |
| Repetition | A llama.cpp grammar forced repetitive output. Rory's detector identified the repetition in the real Qwen output, and the harness terminated and reaped the process. The chat stop control was outside this test. |
| Memory and recovery | SQLite persisted a test memory, marked an unfinished response as interrupted after reopening and created the database with mode 0600. |

This validation session could not open Wayland, D-Bus or PipeWire sockets. The core could not bind its private UNIX socket. Integrated startup and shutdown, compositor UI and shortcuts, full Crimson Noir operation, live audio visualization, graphical resource release, microphone capture, lip sync and in-app interruptions therefore remain unverified in this session. Gemini and ElevenLabs were previously verified by the maintainer in their personal installation. This distribution verification made no requests to either service. The listed engine runs are real component tests. Unit tests and simulated services are tracked separately.
