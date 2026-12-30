# Problemas y soluciones

[English](../en/TROUBLESHOOTING.md) · [Guía rápida](GUIA-RAPIDA.md) · [Límites conocidos](../KNOWN-ISSUES.md) · [Problemas de Armidel](https://github.com/ariel33322/armidel/blob/main/docs/PROBLEMAS.md)

Los marcados con ● nos ocurrieron al desarrollar o usar Rory. El resto son avisos del programa o límites conocidos.

## Primero, tres comprobaciones

```sh
python3 install.py diagnostico --componentes rory assistant   # qué falta por instalar
"$HOME/.local/bin/rory" status                                # si Rory está en marcha
"$HOME/.local/bin/rory" log                                   # qué ocurrió
```

`rory diagnose` crea un informe sin historial, rutas ni claves. Para reiniciar a Rory: `rory stop` y después `rory start --no-avatar`. Si la terminal no encuentra `rory`, usa `~/.local/bin/rory`.

## Instalación

| Qué ves | Causa y solución |
|---|---|
| «Ejecuta el instalador con tu usuario normal» | No uses `sudo`. Rory se instala en tu carpeta personal. |
| «Assistant requiere Python 3.12+, PyGObject…» | Faltan bibliotecas GTK o estás en un entorno virtual o Conda. Instala las de la [guía rápida](GUIA-RAPIDA.md#instalar), sal del entorno y usa `/usr/bin/python3 install.py …`. |
| «El destino ya existe y no pertenece al instalador» | Tienes archivos previos en ese lugar. Muévelos a una copia de seguridad y repite. El instalador no los sobrescribe. |
| «El destino usa un enlace simbólico» | Común si gestionas tus configuraciones con enlaces. Usa una carpeta real en esa ruta o prueba con otro usuario. |
| «Archivo administrado modificado» | Editaste un archivo de Rory. Guarda tu versión y ejecuta `python3 install.py reparar`, que restaura el original. |
| «El atajo con máscara … está asignado» | Otro programa usa esa tecla. Libérala o instala sin `--atajos`. |
| «Hace falta una configuración existente hyprland.lua» | `--atajos` e `--inicio-automatico` solo funcionan con la configuración Lua de Hyprland. Con `hyprland.conf`, instala sin ellos y añade tus atajos a mano. |
| Algo salió mal al actualizar | `python3 install.py restaurar` deshace la última operación. |
| ● Thermal Control o Voice Studio no abren desde el menú | Las copias de prueba tenían mal escrita la orden del lanzador. Está corregido en la 0.2.0: actualiza y repite la instalación. |
| Voice Studio no abre | Falta la voz. Instala también el componente `assistant` y ejecuta `~/.local/bin/rory-setup-dora` (unos 700 MB, solo x86_64). |

## Atajos

- ● **Super+C deja de abrir el chat tras recargar Hyprland.** Con varias recargas seguidas, Rory tomaba su propio atajo por el de otro programa. Corregido en la 0.2.0. Si vuelve a pasar, reinicia a Rory.
- **Super+C o Super+G nunca funcionan.** Rory los registra al arrancar, así que debe estar en marcha. Si otra acción usa esa tecla, Rory no se la quita: elige otra en Ajustes. `hyprctl binds` muestra las ocupadas.
- **Super+M, Super+V o Alt+Tab no responden.** Solo se añaden con `--atajos` y se omiten si estaban ocupados.

## Escritorio

- ● **Quickshell avisa de que se compiló con otra versión de Qt, se cierra o no muestra nada.** Pasa cuando Qt se actualiza antes que Quickshell. Actualiza el sistema completo, nunca solo Qt. Si el aviso sigue, espera a que tu distribución recompile Quickshell o recompílalo tú. Mientras aparezca, no uses Quickshell como pantalla de bloqueo: podrías quedarte fuera de la sesión.
- **Studio no aparece.** Ábrelo desde una terminal, sin `-d`, para leer el error: `qs -n -p "$HOME/rory-hyprland/shell.qml"`.
- **El visualizador no se mueve.** Necesita `cava` y PipeWire. Comprueba con `wpctl status` que el audio salga por el dispositivo que esperas.
- **Los cambios no se ven tras actualizar.** Cierra Studio y vuelve a abrirlo; lo que está en marcha conserva la versión anterior.

## Inteligencia artificial local

- **No arranca.** Ejecuta `unshare -rn true`. Si da error, tu sistema bloquea los espacios de nombres de usuario que aíslan a la IA de la red. En Ubuntu 24.04 y posteriores suele deberse a AppArmor. Consulta cómo permitirlos en tu distribución antes de cambiar la seguridad del sistema.
- **Va muy lenta o llena la memoria gráfica.** El modelo no cabe. En una gráfica de 6 GB usamos `Qwen3.5-4B` con Vulkan; uno más pesado no cabría. Con menos memoria usa `Qwen3.5-2B` o la CPU:

  ```sh
  ~/.local/bin/rory-setup-local --backend cpu --model Qwen3.5-2B-Q4_K_M.gguf      # menos memoria o CPU
  ~/.local/bin/rory-setup-local --backend vulkan --model Qwen3.5-4B-Q4_K_M.gguf   # gráfica de 6 GB
  ```

  Después elige el modelo y el dispositivo en **Ajustes → IA**. `rory unload` libera la memoria.
- **«SHA-256 incorrecto».** La descarga quedó dañada. Aparta el archivo que indica el mensaje y repite.
- **No lee bien textos en español de una imagen o PDF escaneado.** Falta el idioma de Tesseract: `tesseract-data-spa` en Arch, `tesseract-ocr-spa` en Debian y Ubuntu.

## Gemini

- ● **Error 404 con un modelo que sí aparece en la lista.** Que aparezca no significa que tu proyecto pueda usarlo. Nos pasó con Gemini 2.5 Flash. Elige `gemini-3.5-flash-lite` u otro y pulsa **Probar**.
- **Error 429 o «Se acabó por ahora la cuota».** Alcanzaste el límite gratuito, que es por proyecto y lo comparten el chat y la compañera de juego. Mira el tuyo en [AI Studio](https://aistudio.google.com/rate-limit). Mientras, usa **Automático** o **Solo local**.
- **Guardaste la clave y no contesta.** Falta elegir un modo en línea y aceptar el envío de datos a Google.

Los demás códigos están en la [guía de Gemini](GEMINI.md).

## Compañera de juego

- **No empieza.** Necesita una clave de Gemini, el juego abierto y Studio en marcha, porque ahí se muestra el indicador. Sin indicador visible se detiene sola.
- **Se queda en pausa.** Solo mira cuando el juego es la ventana en uso y nada lo tapa: ni avisos, ni menús, ni ventanas flotantes.
- ● **Gasta mucha cuota.** Medimos unos 13.000 tokens por minuto en directo, después de reducir el envío a una imagen cada 2 segundos. Con mucha acción gasta más. Para partidas largas elige cada 30 s, cada minuto o solo cuando se lo pidas con Super+Mayús+G.
- **Bajan los FPS.** Usa globitos en lugar de voz, que se genera en tu PC, o apágala con Super+G.

## Voz, música y YouTube

- **No se oye o no te escucha.** De fábrica, la voz y el micrófono están apagados. Actívalos en **Ajustes → Voz** y revisa los dispositivos con `wpctl status`.
- ● **Abre muchas pestañas de YouTube o no cierra la anterior.** Instala el paquete `plasma-browser-integration` y la extensión **Plasma Integration** en tu navegador, y reinícialo. No hace falta usar KDE. Rory solo cierra las pestañas que abrió ella.
- **La música no suena.** Comprueba que tengas `mpv` y `yt-dlp`. YouTube cambia a menudo, así que mantén `yt-dlp` actualizado.

## Thermal Control

- **Aparece «—».** Tu equipo no informa ese dato o el programa no reconoce el sensor.
- **Avisa demasiado o demasiado tarde.** Los límites iniciales son de un Dell G5 15 SE. Ajústalos en Configuración según tu procesador y tu gráfica.
- **La ventilación automática no actúa.** Está apagada al instalar y necesita `k10temp`, `alienware_wmi` y `power-profiles-daemon`.

## Si nada funciona

Abre una [incidencia](https://github.com/ariel33322/rory-desktop-studio-public/issues) con tu distribución, las versiones de Hyprland y Quickshell, los pasos y el mensaje exacto. Revisa el informe de `rory diagnose` antes de adjuntarlo. No publiques claves, conversaciones ni capturas con datos personales.
