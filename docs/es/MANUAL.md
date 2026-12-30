# Manual de Rory

[English](../en/MANUAL.md) · [Guía rápida](GUIA-RAPIDA.md) · [Instalación manual de Studio](../INSTALACION-MANUAL.md)

## Arquitectura

Studio es una shell QML de Quickshell sobre Hyprland. Abarca barra, reloj, decoraciones, editor de fondos, perfiles, notificaciones y visualizador. Crimson Noir ofrece un lanzador tipo teléfono con cajón, carpetas, favoritos y dock, además de vistas independientes de dock y tableta. El instalador incorpora el código vigente de ambos componentes desde los árboles locales, con rutas portables y recursos separados. Assistant ejecuta un núcleo Python con SQLite, presenta el chat en GTK3/WebKitGTK y controla Avatar Desktop por IPC local. Avatar Desktop usa una superficie layer-shell transparente y three.js/three-vrm.

La entrada de voz pasa de PipeWire a un detector ligero y al reconocedor local. Las transcripciones entran al mismo historial que la escritura. El proveedor IA produce texto progresivo. El núcleo extrae el protocolo de comportamiento, separa frases y envía a síntesis. Los visemas se aplican a expresiones compatibles del VRM. La conversación y el avatar se pueden usar por separado.

## Requisitos

| Uso | Dependencias |
|---|---|
| Thermal Control | PySide6, `jq`, `flock`, `notify-send` y `power-profiles-daemon`. |
| Voice Studio | PySide6, FFmpeg con Rubber Band, Assistant y `rory-setup-dora` (x86_64). |
| Documentos, imágenes y música en Assistant | Pillow, websockets, Poppler, Tesseract, FFmpeg, ripgrep, `yt-dlp`, `mpv`, `grim` y `playerctl`. |
| Studio | Hyprland, Quickshell, Qt 6 Declarative/SVG, Python y `busctl`. La integración Lua se probó originalmente en Hyprland 0.57. |
| Crimson Noir | Los anteriores, utilidades XDG y complementos Qt cuando se usan las funciones correspondientes. |
| Assistant / Avatar | Python 3.12+, PyGObject, Pycairo, GTK 3, GtkLayerShell 0.1, WebKitGTK 4.1, Soup 3, sesión Wayland con layer-shell. |
| IA local | Linux x86_64 con bibliotecas compatibles con el binario Ubuntu de llama.cpp, espacios de usuario y red de `unshare`. Vulkan y controlador compatible si habilitas GPU. |
| Voz local | PipeWire, PipeWire-Pulse, `pw-cat`, bibliotecas Pulse, Bash, curl, compilador C/C++, venv y herramientas de compilación. Las versiones Python de voz están fijadas para la configuración evaluada con Python 3.14. |
| Módulos opcionales | CAVA, WirePlumber, EasyEffects, NetworkManager, BlueZ, UPower, power-profiles-daemon, playerctl, KDE Connect, utilidades de captura y brillo. Consulta el [inventario](../../installer/dependencies.json). |

Cada distribución usa nombres de paquetes distintos. Ejecuta `python3 install.py diagnostico --componentes rory assistant`. La sesión de referencia usa Manjaro, Hyprland 0.57.2, Quickshell 0.3.2 y Python 3.14.10. No se ha establecido compatibilidad universal por distro ni un mínimo universal de recursos.

## Instalación y recuperación

Usa el instalador en [Guía rápida](GUIA-RAPIDA.md). `personalizada` instala la selección completa que indiques. `completa` conserva la selección histórica de Studio. `actualizar` y `reparar` usan el manifiesto local. Detén los procesos antes de actualizar. `restaurar` revierte una operación según los respaldos y las sumas guardadas.

Sin `--atajos` ni `--inicio-automatico`, el instalador deja intacto `hyprland.lua`. Si activas la integración, revisa el plan y comprueba accesos en una sesión Hyprland. Un archivo previo ajeno al instalador produce un conflicto. Si ya tienes una instalación manual, respáldala o prueba con otro usuario. La desinstalación conserva el historial, los secretos, los avatares y los pesos descargados. Esos datos siguen en sus rutas XDG y en `~/.local/share/rory-assistant-app` para los motores y modelos. Studio puede conservar preferencias y fondos que creó el usuario.

## Escritorio y Crimson Noir

Abre Studio en la barra y sus editores de tema, reloj, barras y decoraciones. Los ajustes y perfiles persisten localmente. Los paneles de audio, red, brillo y energía dependen de las herramientas instaladas. El visualizador usa CAVA y PipeWire. Ajusta sus capas y partículas desde Studio; reduce animaciones si el compositor está saturado.

Crimson Noir se abre aparte con `qs -n -d -p "$HOME/crimson-noir/shell.qml"`. Abre el teléfono con `qs ipc -p "$HOME/crimson-noir/shell.qml" call crimsonNoir open`. Studio permite editar la vista, las animaciones, el tema, los fondos de inicio y bloqueo y las decoraciones compartidas. El monitor muestra procesos y uso del sistema con lectura local. Mantén desactivada su superposición si no la necesitas. El módulo de ejemplos de Hyprland, Infinite Desktop y Skwd son opcionales. Para Skwd se requieren paquetes fijados por su procedencia y una importación explícita.

| Atajo | Acción |
|---|---|
| Super+M | Modos: normal, juego, estudio, cine y noche |
| Super+V | Historial del portapapeles |
| Alt+Tab | Selector de ventanas con miniaturas |
| Super+O | Mostrar u ocultar Thermal Control |

Se añaden con `--atajos`. En modo juego se ejecuta `~/.config/rory-hyprland/modo-juego.sh` si lo creas.

## Rory Thermal Control

Ábrelo con `rory-thermal`. Muestra temperaturas, consumo, límites activos, ventiladores e historial, y avisa cuando algo se calienta demasiado. Lo que tu equipo no informe aparece como «—». Ajusta los avisos en Configuración: los valores iniciales son de un Ryzen 7 4800H y una RX 5600M. La ventilación automática está apagada al instalar y solo pide perfiles a `power-profiles-daemon`. Las curvas son borradores y no se aplican.

## Rory Voice Studio

Ejecuta `rory-setup-dora` una vez y abre `rory-voice-studio`. Elige idioma, voz y estilo, compara A y B y guarda perfiles. **Aplicar a Rory** pide confirmación y **Ajustes → Restaurar respaldo** deshace el cambio. Todo se sintetiza sin red.

## Avatares y fondos

```sh
"$HOME/.local/bin/rory-avatar" import /ruta/a/mi-avatar.vrm
"$HOME/.local/bin/rory-avatar" start
```

Usa VRM 1.0 en GLB con recursos incrustados. `--id` permite guardar más de un avatar y seleccionarlo con `start --avatar ID`. `import --idle archivo.vrma` añade un clip de reposo. Un VRM sin VRMA se muestra sin clips. El motor solo sirve archivos del paquete importado por su protocolo local. Revisa los términos del avatar antes de compartirlo y conserva créditos y marcas. La cara, las expresiones y las marcas de agua originales dependen del avatar aportado. Si importas solo el VRM, Rory aplica una pose genérica de reposo con respiración ligera. Para conservar una animación personalizada, importa un VRMA autorizado con `--idle`.

Para fondos, configura una carpeta de imágenes propias desde el editor de fondos de Studio y abre la galería. El selector de Crimson Noir también toma rutas del usuario. Studio permite importar decoraciones SVG o PNG desde su editor. El validador limita tamaño y rechaza referencias externas y scripts. Las dos shells comparten ese documento de decoraciones dentro de la misma instalación. Los fondos y recursos cuyos derechos no se verificaron quedan fuera de esta distribución.

## IA, personalidad y memoria

`rory-setup-local` descarga llama.cpp b12681 y pesos GGUF verificados por SHA-256. El dispositivo inicial es CPU. Para GPU compatible instala `--backend vulkan` y selecciona el índice real en los ajustes. El peso de 2B requiere aproximadamente 1,28 GB en disco. Puedes descargar una variante menor mediante `--model` y seleccionarla en IA. Activa el modo local para usar los modelos instalados sin red. [Gemini](GEMINI.md) ofrece un proveedor online opcional.

La personalidad, memoria e historial se administran desde Ajustes. SQLite persiste en el directorio de datos XDG. La memoria se puede deshabilitar y su modo de captura se puede ajustar. En modo remoto se envía el contexto necesario para responder, incluida la memoria seleccionada según tus ajustes. Cualquier resumen o texto sensible usado como contexto está sujeto a los términos del proveedor.

## Reconocimiento y síntesis

Instala los modelos y motores con `rory-setup-voice`. Incluye reconocimiento local Kroko, NeMo y Whisper, voces Piper y Supertonic y detección por nombre Vosk. El micrófono se habilita expresamente. Usa una toma manual o el atajo configurable que Rory registra en Hyprland cuando corresponde. Comprueba los dispositivos y sensibilidad desde Voz. La escucha por nombre es opcional y sigue deshabilitada inicialmente. La validación con voz humana y distintos ambientes sigue siendo limitada.

La síntesis local funciona después de descargar sus activos. El modo automático puede respaldar ElevenLabs con voz local. Consulta la [guía de ElevenLabs](ELEVENLABS.md). El respaldo y límites son configurables. Pueden aparecer pausas entre frases o errores de dispositivo. Algunos avatares carecen de expresiones de boca adecuadas.

## Seguridad y privacidad

Los sockets locales tienen acceso restringido al usuario. El motor IA local y los trabajadores de inferencia local se aíslan de la red. Las claves se guardan en Secret Service cuando está disponible o en un archivo privado. Micrófono y síntesis se controlan por separado. ElevenLabs recibe las frases sintetizadas. Gemini recibe texto y contexto de conversación al seleccionarlo. Rory no ejecuta instrucciones del modelo como órdenes del sistema. Las acciones del escritorio pertenecen a una lista cerrada (abrir, cerrar, música, volumen, brillo, modos) y se pueden desactivar en Ajustes.

Evita compartir perfiles, registros, datos SQLite, fondos, claves, identificadores de voz y capturas con datos privados. Usa datos sintéticos para incidencias.

## Rendimiento e historial

Acer Aspire E5-575G, i5-7200U, 940MX 2 GB e Intel HD 620, 16 GB instalados. Datos históricos de pruebas reales del desarrollo, con CPU relativa a un hilo. El rendimiento del candidato público permanece sujeto a validación gráfica.

| Componente | Referencia |
|---|---|
| Núcleo en reposo | 23 MiB PSS, 0 % CPU en la muestra. |
| Chat abierto | 214 MiB PSS, 2 % CPU y 106 MiB gráficos Intel. |
| Avatar anterior | ≈306 MiB PSS, ≈40 % CPU, ≈29,6 FPS; ≈0,66 s al reaparecer. |
| Qwen3.5 2B/llama.cpp en 940MX | 14,1 tok/s y 0,85 s de primera palabra mediana; ≈1,2 GiB VRAM en prueba con núcleo. |
| Studio y Crimson | La carga depende de fondo, visualizador, capas, pantallas y paneles. No hay una medición pública comparable para esta combinación exacta. |
| Total del sistema | No se infiere sumando métricas de sesiones con cargas distintas. |
| ElevenLabs | 185 ms hasta audio y 32 ms hasta silencio en una sesión con **servidor simulado local** y PipeWire real. No representan latencia de Internet. |

Experimentos previos incluyeron QtWebEngine y WebKitGTK para el avatar, CPU, Vulkan y Ollama para IA local, y distintas combinaciones de Piper, Supertonic, Kokoro y reconocimiento local. En los ensayos del equipo de referencia se prefirieron GTK/WebKitGTK y llama.cpp Vulkan. Las métricas de voz de corpus sintéticos o mixtos no son garantías de precisión.

## Desarrollo y problemas conocidos

Las superficies y el renderizado requieren una sesión Wayland real para validarse. `python3 -m unittest discover -s tests` cubre el instalador y paquetes. Las pruebas específicas están en `assistant/tests` y en los componentes QML. El bundle del avatar se regenera con `deno task build` en `avatar-desktop/engine`. Consulta [contribuciones](../../CONTRIBUTING.md), [problemas conocidos](../KNOWN-ISSUES.md) y [licencias](../../LICENCIAS.md).

### Dock independiente y tableta

Las entradas se abren con `qs -n -p "$HOME/crimson-noir/dynamic-dock/shell.qml"` y
`qs -n -p "$HOME/crimson-noir/tablet/shell.qml"`. El dock obtiene ventanas de Hyprland,
medios de MPRIS mediante `playerctl` y visualización local mediante CAVA. La tableta abre
directorios estándar y enlaces elegidos desde accesos directos. Para restaurar sus iconos,
coloca imágenes PNG propias en una carpeta y pasa su ruta absoluta en `RORY_TABLET_ICON_DIR`.
Usa los nombres `video.png`, `musica.png`, `youtube.png`, `youtube music.png`,
`instagram.png`, `pinterest.png`, `whatsapp.png` y `facebook.png`. Sin una imagen disponible,
el acceso muestra un símbolo. [Revisión desde Ghostty](../WAYLAND-REVIEW.md)
