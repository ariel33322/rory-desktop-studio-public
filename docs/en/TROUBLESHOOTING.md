# Troubleshooting

[Español](../es/PROBLEMAS.md) · [Quick guide](QUICKSTART.md) · [Known limits](../KNOWN-ISSUES.md) · [Armidel troubleshooting](https://github.com/ariel33322/armidel/blob/main/docs/TROUBLESHOOTING.md)

Items marked ● happened to us while building or using Rory. The rest are program messages or known limits. The interface is in Spanish, so labels are quoted as shown.

## Three checks first

```sh
python3 install.py diagnostico --componentes rory assistant   # what is missing
"$HOME/.local/bin/rory" status                                # whether Rory is running
"$HOME/.local/bin/rory" log                                   # what happened
```

`rory diagnose` creates a report without history, paths or keys. To restart Rory, run `rory stop`, then `rory start --no-avatar`. If your terminal cannot find `rory`, use `~/.local/bin/rory`.

## Installation

| What you see | Cause and fix |
|---|---|
| "Ejecuta el instalador con tu usuario normal" | Do not use `sudo`. Rory installs into your home folder. |
| "Assistant requiere Python 3.12+, PyGObject…" | GTK libraries are missing, or you are inside a virtual or Conda environment. Install the packages in the [quick guide](QUICKSTART.md#install), leave the environment and use `/usr/bin/python3 install.py …`. |
| "El destino ya existe y no pertenece al instalador" | Files already exist there. Move them to a backup and retry. The installer does not overwrite them. |
| "El destino usa un enlace simbólico" | Common when dotfiles are managed with symlinks. Use a real folder at that path or try another user. |
| "Archivo administrado modificado" | You edited a Rory file. Save your version and run `python3 install.py reparar`, which restores the original. |
| "El atajo con máscara … está asignado" | Another program uses that key. Free it or install without `--atajos`. |
| "Hace falta una configuración existente hyprland.lua" | `--atajos` and `--inicio-automatico` only work with Hyprland's Lua configuration. With `hyprland.conf`, install without them and add your own binds. |
| An update went wrong | `python3 install.py restaurar` undoes the last operation. |
| ● Thermal Control or Voice Studio do not open from the menu | Test copies had a badly written launcher command. Fixed in 0.2.0: update and install again. |
| Voice Studio does not open | The voice is missing. Install the `assistant` component too and run `~/.local/bin/rory-setup-dora` (about 700 MB, x86_64 only). |

## Shortcuts

- ● **Super+C stops opening the chat after a Hyprland reload.** After several quick reloads, Rory mistook its own shortcut for another program's. Fixed in 0.2.0. If it happens again, restart Rory.
- **Super+C or Super+G never work.** Rory registers them at startup, so it must be running. If another action uses the key, Rory leaves it alone: choose another in Ajustes. `hyprctl binds` lists the ones in use.
- **Super+M, Super+V or Alt+Tab do nothing.** They are only added with `--atajos`, and are skipped if already taken.

## Desktop

- ● **Quickshell warns that it was built against another Qt version, crashes or shows nothing.** This happens when Qt updates before Quickshell. Update the whole system, never Qt alone. If the warning stays, wait for your distribution to rebuild Quickshell or rebuild it yourself. Until it is gone, do not use Quickshell as a lock screen: you could be locked out of your session.
- **Studio does not appear.** Start it from a terminal, without `-d`, to read the error: `qs -n -p "$HOME/rory-hyprland/shell.qml"`.
- **The visualizer does not move.** It needs `cava` and PipeWire. Use `wpctl status` to check that audio goes to the device you expect.
- **Changes do not show after updating.** Close Studio and open it again; running programs keep the old version.

## Local AI

- **It does not start.** Run `unshare -rn true`. If it fails, your system blocks the user namespaces that isolate the AI from the network. On Ubuntu 24.04 and later the usual cause is AppArmor. Check how your distribution allows them before changing system security.
- **It is very slow or fills video memory.** The model does not fit. On a 6 GB card we use `Qwen3.5-4B` with Vulkan; a heavier one would not fit. With less memory, use `Qwen3.5-2B` or the CPU:

  ```sh
  ~/.local/bin/rory-setup-local --backend cpu --model Qwen3.5-2B-Q4_K_M.gguf      # less memory or CPU
  ~/.local/bin/rory-setup-local --backend vulkan --model Qwen3.5-4B-Q4_K_M.gguf   # 6 GB GPU
  ```

  Then choose the model and device in **Ajustes → IA**. `rory unload` frees the memory.
- **"SHA-256 incorrecto".** The download is damaged. Move away the file named in the message and retry.
- **Text in images or scanned PDFs is read badly.** The Tesseract language is missing. For Spanish: `tesseract-data-spa` on Arch, `tesseract-ocr-spa` on Debian and Ubuntu.

## Gemini

- ● **Error 404 with a model that is in the list.** Being listed does not mean your project can use it. It happened to us with Gemini 2.5 Flash. Choose `gemini-3.5-flash-lite` or another and press **Probar**.
- **Error 429 or "Se acabó por ahora la cuota".** You reached the free limit, which is per project and shared by the chat and the game companion. Check yours in [AI Studio](https://aistudio.google.com/rate-limit). Meanwhile use **Automático** or **Solo local**.
- **You saved the key and get no answer.** You still need to choose an online mode and consent to sending data to Google.

Other codes are in the [Gemini guide](GEMINI.md).

## Game companion

- **It does not start.** It needs a Gemini key, the game open and Studio running, because Studio shows the indicator. Without a visible indicator it stops by itself.
- **It stays paused.** It only looks while the game is the active window and nothing covers it: no notifications, menus or floating windows.
- ● **It uses a lot of quota.** We measured about 13,000 tokens per minute in live mode, after reducing it to one image every 2 seconds. Busy scenes use more. For long sessions choose every 30 s, every minute, or only when you ask with Super+Shift+G.
- **FPS drop.** Use bubbles instead of voice, which is generated on your PC, or turn it off with Super+G.

## Voice, music and YouTube

- **No sound, or it does not hear you.** Voice and microphone are off by default. Turn them on in **Ajustes → Voz** and check devices with `wpctl status`.
- ● **It opens many YouTube tabs or does not close the previous one.** Install the `plasma-browser-integration` package and the **Plasma Integration** browser extension, then restart the browser. KDE is not required. Rory only closes tabs it opened.
- **Music does not play.** Check that `mpv` and `yt-dlp` are installed. YouTube changes often, so keep `yt-dlp` updated.

## Thermal Control

- **It shows "—".** Your machine does not report that value, or the program does not recognize the sensor.
- **Alerts come too often or too late.** Initial limits are those of a Dell G5 15 SE. Adjust them in Configuración for your processor and graphics card.
- **Automatic cooling does nothing.** It is off by default and needs `k10temp`, `alienware_wmi` and `power-profiles-daemon`.

## If nothing works

Open an [issue](https://github.com/ariel33322/rory-desktop-studio-public/issues) with your distribution, Hyprland and Quickshell versions, the steps and the exact message. Review the `rory diagnose` report before attaching it. Never post keys, conversations or screenshots with personal data.
