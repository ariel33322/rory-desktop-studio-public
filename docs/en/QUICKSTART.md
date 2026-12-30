# Quick guide

[Español](../es/GUIA-RAPIDA.md) · [Manual](MANUAL.md)

**Requirements.** Linux with Wayland and Hyprland. Studio uses Quickshell and Qt 6. Assistant uses Python 3.12+, PyGObject, Pycairo, GTK 3, GtkLayerShell 0.1, WebKitGTK 4.1 and Soup 3. Voice uses PipeWire and PipeWire-Pulse. The pinned local binaries target Linux x86_64. [Dependencies and compatibility](MANUAL.md#requirements).

## Install

On Arch-based systems with Hyprland already installed, these are the dependencies for Studio, Assistant, Thermal Control and Voice Studio. The command also updates the system so Qt and Quickshell match:

```sh
sudo pacman -Syu --needed git python quickshell qt6-declarative qt6-svg cava pipewire-pulse wireplumber \
  gtk3 gtk-layer-shell webkit2gtk-4.1 libsoup3 python-gobject python-cairo python-pillow python-websockets \
  tesseract tesseract-data-spa tesseract-data-eng poppler ffmpeg yt-dlp mpv playerctl grim slurp wl-clipboard \
  ripgrep pyside6 jq power-profiles-daemon rubberband libnotify
```

Package names differ on other distributions; the installer's diagnosis lists what is missing.

Clone the repository and select the components. The installer shows the file plan before applying it.

```sh
git clone https://github.com/ariel33322/rory-desktop-studio-public.git
cd rory-desktop-studio-public
python3 install.py personalizada --componentes rory crimson-noir assistant
```

Add `thermal` for Rory Thermal Control and `voice` for Rory Voice Studio. Both use PySide6.

Use `--componentes rory crimson-noir` for Studio only, or `--componentes assistant` for Assistant only. Run as a normal user. Adding Hyprland shortcuts or autostart requires explicit installer flags.

## Start

```sh
qs -n -d -p "$HOME/rory-hyprland/shell.qml"
"$HOME/.local/bin/rory" start --no-avatar
"$HOME/.local/bin/rory" chat open
```

The first command opens Studio, the other two open Assistant. Import a personal VRM 1.0 and run `~/.local/bin/rory-avatar start` to display it. [Import guide](MANUAL.md#avatars-and-wallpapers).

## Local AI and voice

```sh
"$HOME/.local/bin/rory-setup-local"
"$HOME/.local/bin/rory" mode local
"$HOME/.local/bin/rory-setup-voice"
```

The first command fetches a CPU engine and a pinned GGUF. The optional third command fetches local speech engines. `rory-setup-dora` adds the Kokoro voice that Rory Voice Studio needs. In **Ajustes → Voz** (Settings → Voice), enable the microphone switch for speech input and the **Voz** button for output. Select **Solo local** for offline synthesis or **Silencioso** for text only. Microphone and spoken answers are off by default.

- **Gemini.** Save your key in **Ajustes → IA**, click **Consultar modelos en Google**, and choose a model. Use **Automático** to allow local fallback. [Gemini guide](GEMINI.md).
- **ElevenLabs.** Save a restricted key and your voice ID in **Ajustes → Voz → Proveedor de voz**. Choose a model, set limits and check the balance before using **Probar**. [ElevenLabs guide](ELEVENLABS.md).

## Quick fixes and uninstall

**[Troubleshooting](TROUBLESHOOTING.md)** lists the problems we ran into and how to fix them.

For missing GTK or Qt modules, run `python3 install.py diagnostico --componentes assistant rory`. For local AI errors, check the model download, select CPU and run `unshare -rn true`. Use `wpctl status` to inspect audio devices. For HTTP 404 or 429, check the provider catalog and guide, or use local mode.

```sh
"$HOME/.local/bin/rory" stop --all
python3 install.py desinstalar
```

Close the Studio instance through your session manager if it is still open. Uninstall removes managed files and retains personal data and models. [Details](MANUAL.md#installation-and-recovery).

Before using an external catalog or generation, select an online mode and give explicit consent for that provider. Saving a key does not consent to transmission. [Data and terms](../PRIVACY.md).

To use the phone, start `qs -n -d -p "$HOME/crimson-noir/shell.qml"`, then run
`qs ipc -p "$HOME/crimson-noir/shell.qml" call crimsonNoir open`.
[Isolated Studio and Crimson review from Ghostty](../WAYLAND-REVIEW.md).
