# Guía rápida

[English](../en/QUICKSTART.md) · [Manual](MANUAL.md)

**Requisitos.** Linux con Wayland y Hyprland. Studio utiliza Quickshell y Qt 6. Assistant usa Python 3.12+, PyGObject, Pycairo, GTK 3, GtkLayerShell 0.1, WebKitGTK 4.1 y Soup 3. La voz utiliza PipeWire y PipeWire-Pulse. Los binarios locales fijados son para Linux x86_64. [Dependencias y compatibilidad](MANUAL.md#requisitos).

## Instalar

En Arch y derivadas, con Hyprland ya instalado, estas son las dependencias de Studio, Assistant, Thermal Control y Voice Studio. La orden también actualiza el sistema, para que Qt y Quickshell coincidan:

```sh
sudo pacman -Syu --needed git python quickshell qt6-declarative qt6-svg cava pipewire-pulse wireplumber \
  gtk3 gtk-layer-shell webkit2gtk-4.1 libsoup3 python-gobject python-cairo python-pillow python-websockets \
  tesseract tesseract-data-spa tesseract-data-eng poppler ffmpeg yt-dlp mpv playerctl grim slurp wl-clipboard \
  ripgrep pyside6 jq power-profiles-daemon rubberband libnotify
```

En otras distribuciones cambian los nombres; el diagnóstico del instalador indica lo que falta.

Clona el repositorio y selecciona los componentes. El instalador muestra el plan antes de aplicarlo.

```sh
git clone https://github.com/ariel33322/rory-desktop-studio-public.git
cd rory-desktop-studio-public
python3 install.py personalizada --componentes rory crimson-noir assistant
```

Añade `thermal` para Rory Thermal Control y `voice` para Rory Voice Studio. Ambos usan PySide6.

Para solo Studio, usa `--componentes rory crimson-noir`. Para solo Assistant, usa `--componentes assistant`.
El instalador se ejecuta como usuario normal. Agregar atajos e inicio en la configuración de Hyprland requiere los indicadores explícitos correspondientes.

## Iniciar

```sh
qs -n -d -p "$HOME/rory-hyprland/shell.qml"
"$HOME/.local/bin/rory" start --no-avatar
"$HOME/.local/bin/rory" chat open
```

El primer comando es para Studio. Los otros dos abren Assistant. Puedes importar tu propio VRM 1.0 y ejecutar `~/.local/bin/rory-avatar start`. [Importación](MANUAL.md#avatares-y-fondos).

## IA local y voz

```sh
"$HOME/.local/bin/rory-setup-local"
"$HOME/.local/bin/rory" mode local
"$HOME/.local/bin/rory-setup-voice"
```

La primera descarga el motor CPU y un GGUF con SHA-256 fijado. El tercer comando es opcional y descarga los motores de voz locales. `rory-setup-dora` añade la voz Kokoro, necesaria para Rory Voice Studio. En **Ajustes → Voz**, activa el interruptor de micrófono si quieres hablar y el botón **Voz** si quieres oír respuestas. Selecciona **Solo local** para sintetizar sin red, o **Silencioso** para responder por escrito. De fábrica el micrófono y la voz están apagados.

- **Gemini.** Pega tu propia clave en **Ajustes → IA**, pulsa **Consultar modelos en Google** y elige un modelo. Usa **Automático** para habilitar el respaldo local. [Guía Gemini](GEMINI.md).
- **ElevenLabs.** Guarda una clave restringida y el ID de tu voz en **Ajustes → Voz → Proveedor de voz**. Elige un modelo disponible y fija límites. Consulta el saldo antes de pulsar **Probar**. [Guía ElevenLabs](ELEVENLABS.md).

## Errores rápidos y retirada

**[Problemas y soluciones](PROBLEMAS.md)** reúne los fallos que encontramos y cómo resolverlos.

Si falta un módulo GTK o Qt, ejecuta `python3 install.py diagnostico --componentes assistant rory`. Si falla la IA local, revisa la descarga, selecciona CPU y comprueba `unshare -rn true`. Para dispositivos de audio revisa `wpctl status`. Si un servicio devuelve 404 o 429, consulta los catálogos, las guías y el respaldo local.

```sh
"$HOME/.local/bin/rory" stop --all
python3 install.py desinstalar
```

Cierra Studio con el gestor de tu sesión si está abierto. La desinstalación retira los archivos administrados y conserva datos personales y modelos descargados. [Detalles](MANUAL.md#instalación-y-recuperación).

Antes de usar el catálogo o la generación externa, selecciona un modo en línea y activa el consentimiento explícito de ese proveedor. Guardar una clave no autoriza el envío. [Datos enviados y condiciones](../PRIVACY.md).

Para usar el teléfono, inicia `qs -n -d -p "$HOME/crimson-noir/shell.qml"` y abre
`qs ipc -p "$HOME/crimson-noir/shell.qml" call crimsonNoir open`.
[Prueba aislada de Studio y Crimson desde Ghostty](../WAYLAND-REVIEW.md).
