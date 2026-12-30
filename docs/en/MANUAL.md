# Rory manual

[Español](../es/MANUAL.md) · [Quick guide](QUICKSTART.md) · [Studio manual installation](../INSTALACION-MANUAL.md)

## Architecture

Studio is a Quickshell QML shell for Hyprland. It provides a bar, clock, decorations, wallpaper editor, profiles, notifications and visualizer. Crimson Noir provides a phone launcher with drawer, folders, favorites and dock, plus standalone dock and tablet views. This installer uses the current source trees with portable paths and separately supplied resources. Assistant runs a Python core with SQLite, shows the chat in GTK3/WebKitGTK, and controls Avatar Desktop over local IPC. Avatar Desktop uses a transparent layer-shell surface with three.js and three-vrm.

PipeWire sends input to a lightweight detector and a local recognizer. Transcriptions go into the same history as typed messages. The AI streams text; the core extracts its behavior protocol, divides the text into sentences and hands those to synthesis. Visemes drive compatible expressions on the VRM. Chat and the avatar can run separately.

## Requirements

| Use | Dependencies |
|---|---|
| Thermal Control | PySide6, `jq`, `flock`, `notify-send` and `power-profiles-daemon`. |
| Voice Studio | PySide6, FFmpeg with Rubber Band, Assistant and `rory-setup-dora` (x86_64). |
| Documents, images and music in Assistant | Pillow, websockets, Poppler, Tesseract, FFmpeg, ripgrep, `yt-dlp`, `mpv`, `grim` and `playerctl`. |
| Studio | Hyprland, Quickshell, Qt 6 Declarative/SVG, Python and `busctl`. Lua integration was originally tested on Hyprland 0.57. |
| Crimson Noir | Studio requirements, XDG utilities and Qt plugins for the enabled features. |
| Assistant / Avatar | Python 3.12+, PyGObject, Pycairo, GTK 3, GtkLayerShell 0.1, WebKitGTK 4.1, Soup 3, Wayland with layer-shell. |
| Local AI | Linux x86_64 with libraries compatible with the pinned Ubuntu llama.cpp binary, and Linux user and network namespaces via `unshare`. Vulkan and a compatible driver are optional. |
| Local voice | PipeWire, PipeWire-Pulse, `pw-cat`, Pulse libraries, Bash, curl, a C/C++ compiler, venv and build tools. Python voice dependencies are pinned to the configuration evaluated with Python 3.14. |
| Optional modules | CAVA, WirePlumber, EasyEffects, NetworkManager, BlueZ, UPower, power-profiles-daemon, playerctl, KDE Connect, capture and brightness tools. See the [inventory](../../installer/dependencies.json). |

Package names vary by distro. Run `python3 install.py diagnostico --componentes rory assistant`. The reference installation uses Manjaro, Hyprland 0.57.2, Quickshell 0.3.2 and Python 3.14.10. Other distro versions and hardware requirements need independent validation.

## Installation and recovery

Follow the [quick guide](QUICKSTART.md). `personalizada` applies exactly the selected set. `completa` retains the historical Studio selection. `actualizar` and `reparar` use the local manifest. Stop the programs before updating. `restaurar` rolls back an operation using its backup and recorded checksums.

Without `--atajos` and `--inicio-automatico`, the installer leaves `hyprland.lua` intact. Review its plan and verify shortcuts in Hyprland when opting in. An unmanaged existing file causes a conflict. If you have a manual installation, back it up or test with another user. Uninstall retains your history, secrets, avatars and downloaded weights. Personal data remains in the XDG paths and engines and models in `~/.local/share/rory-assistant-app`. Studio may retain preferences and backgrounds you created.

## Desktop and Crimson Noir

Open Studio from the bar to edit themes, clocks, bars and decorations. Settings and profiles stay local. Audio, network, power and brightness panels depend on the tools you install. The visualizer uses CAVA and PipeWire. Adjust layers and particles in Studio or reduce animations under compositor load.

Crimson Noir opens independently with `qs -n -d -p "$HOME/crimson-noir/shell.qml"`. Open the phone with `qs ipc -p "$HOME/crimson-noir/shell.qml" call crimsonNoir open`. Studio can edit its layout, animations, theme, home and lock wallpapers, and shared decorations. The performance monitor reads process and system data locally. Keep its overlay disabled when it is unnecessary. The Hyprland examples, Infinite Desktop and Skwd are optional. Skwd integration requires an explicit import of packages with pinned provenance.

| Shortcut | Action |
|---|---|
| Super+M | Modes: normal, game, study, cinema and night |
| Super+V | Clipboard history |
| Alt+Tab | Window switcher with thumbnails |
| Super+O | Show or hide Thermal Control |

Add them with `--atajos`. Game mode runs `~/.config/rory-hyprland/modo-juego.sh` if you create it.

## Rory Thermal Control

Open it with `rory-thermal`. It shows temperatures, power, active limits, fans and history, and alerts you when something runs too hot. Values your machine does not report appear as "—". Adjust the alerts in Configuración: the defaults come from a Ryzen 7 4800H and an RX 5600M. Automatic cooling is off by default and only requests `power-profiles-daemon` profiles. Curves are drafts and are not applied.

## Rory Voice Studio

Run `rory-setup-dora` once, then open `rory-voice-studio`. Choose a language, voice and style, compare A and B, and save profiles. **Aplicar a Rory** asks for confirmation, and **Ajustes → Restaurar respaldo** reverts the change. All synthesis is offline.

## Avatars and wallpapers

```sh
"$HOME/.local/bin/rory-avatar" import /path/to/my-avatar.vrm
"$HOME/.local/bin/rory-avatar" start
```

Use VRM 1.0 in GLB format with embedded resources. Use `--id` to save additional avatars and `start --avatar ID` to select one. `import --idle file.vrma` adds an idle clip. A VRM without a VRMA displays without clips. The engine serves files from the imported package via a local scheme. Check your avatar's terms before sharing it and keep its credits and watermarks. Face, expressions and watermark appearance depend on the model you provide. When you import only the VRM, Rory uses a generic resting pose with subtle breathing. Import an authorized VRMA with `--idle` to keep a custom animation.

Choose a folder of your own images in the Studio wallpaper editor and open its gallery. The Crimson Noir picker also uses user paths. Studio can import SVG or PNG decorations from its editor. The validator limits file size and rejects scripts and external references. Both shells share the decoration document within the same installation. Wallpapers and assets with unverified permissions stay outside this distribution.

## AI, personality and memory

`rory-setup-local` downloads llama.cpp b12681 and SHA-256-verified GGUF weights. CPU is the initial device. For a compatible GPU, install with `--backend vulkan` and select the actual device index in Settings. The 2B model needs about 1.28 GB on disk. Use `--model` for a smaller alternative, then set it in AI Settings. Choose Local to use installed models offline. [Gemini](GEMINI.md) is optional.

Settings cover personality, history and memory. SQLite persists in the XDG data directory. Memory can be disabled or its capture mode adjusted. A selected remote provider receives the context needed for an answer, including memory selected under your settings. Text and summaries sent as context are subject to provider terms.

## Recognition and synthesis

`rory-setup-voice` installs local recognition assets for Kroko, NeMo and Whisper, Piper and Supertonic voices and the Vosk wake-word engine. Enable microphone access explicitly. Use a manual recording or the configurable runtime Hyprland shortcut. Check devices and sensitivity under Voice. Wake-word recognition is optional and off by default. Human voice and environmental testing remain limited.

Local synthesis works once its assets are installed. Auto mode can fall back to local speech after an ElevenLabs failure. See the [ElevenLabs guide](ELEVENLABS.md). Fallback and limits are configurable. Gaps between sentences and device errors are possible. Some VRM models lack compatible mouth expressions.

## Security and privacy

Local sockets restrict access to the user. Local AI and speech inference workers run in a network namespace. API keys stay in Secret Service when available or a private file. Microphone and synthesis have independent controls. ElevenLabs receives phrases for speech synthesis. Gemini receives text and context when selected. Model output does not execute system commands. Desktop actions come from a closed list (open, close, music, volume, brightness, modes) and can be disabled in Settings.

Keep profiles, logs, SQLite databases, personal wallpapers, keys, voice IDs and screenshots with private content out of issue reports. Use synthetic data for reproductions.

## Performance and experiments

Reference hardware is an Acer Aspire E5-575G with i5-7200U, 940MX 2 GB and Intel HD 620, and 16 GB installed RAM. These are historical development measurements. CPU percentages refer to one thread. The public candidate still needs graphical validation.

| Component | Reference |
|---|---|
| Idle core | 23 MiB PSS, 0% CPU in the sample. |
| Open chat | 214 MiB PSS, 2% CPU and 106 MiB Intel graphics memory. |
| Previous avatar | ≈306 MiB PSS, ≈40% CPU, ≈29.6 FPS; ≈0.66 s to reappear. |
| Qwen3.5 2B/llama.cpp on 940MX | 14.1 tok/s, 0.85 s median first word and ≈1.2 GiB VRAM in the core test. |
| Studio and Crimson | Consumption depends on wallpaper, visualizer, layers, screens and panels. No comparable public metric for this exact combination is available. |
| Full system | Measurements from sessions with different workloads cannot be summed into a total. |
| ElevenLabs | 185 ms to first audio and 32 ms to silence in a session with a **local fake server** and actual PipeWire. These do not measure Internet latency. |

Experiments included QtWebEngine and WebKitGTK for the avatar, CPU, Vulkan and Ollama for local AI and combinations of Piper, Supertonic, Kokoro and local ASR. The reference system favored GTK/WebKitGTK and llama.cpp Vulkan. Synthetic and mixed-corpus speech metrics are not accuracy guarantees.

## Development and known issues

Real Wayland testing is required for layer surfaces and rendering. Run `python3 -m unittest discover -s tests` for installer and package checks. Assistant and component-specific tests live in `assistant/tests` and the QML trees. Build the avatar bundle with `deno task build` from `avatar-desktop/engine`. See [contributing](../../CONTRIBUTING.md), [known issues](../KNOWN-ISSUES.md) and [licenses](../../LICENCIAS.md).

### Standalone dock and tablet

Launch with `qs -n -p "$HOME/crimson-noir/dynamic-dock/shell.qml"` or
`qs -n -p "$HOME/crimson-noir/tablet/shell.qml"`. The dock uses Hyprland windows,
MPRIS through `playerctl`, and CAVA for local visualization. The tablet opens standard
user directories and selected links. To supply tablet icons, place your own PNGs in
a directory and set `RORY_TABLET_ICON_DIR` to its absolute path. Use `video.png`,
`musica.png`, `youtube.png`, `youtube music.png`, `instagram.png`,
`pinterest.png`, `whatsapp.png` and `facebook.png`. A glyph is used without an icon.
[Review from Ghostty](../WAYLAND-REVIEW.md)
