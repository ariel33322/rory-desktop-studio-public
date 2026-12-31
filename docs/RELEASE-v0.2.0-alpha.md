# Rory v0.2.0 Alpha

## Español

Se suman dos programas, **Rory Thermal Control** y **Rory Voice Studio**, y se pone al día todo lo demás. Cada componente se instala por separado.

```sh
python3 install.py personalizada --componentes rory crimson-noir thermal voice assistant
"$HOME/.local/bin/rory-setup-dora"   # voz Kokoro, necesaria para Voice Studio
```

- **Thermal Control** se midió en un Dell G5 15 SE. En otros equipos muestra los sensores que reconozca. La ventilación automática empieza apagada y solo pide un perfil a `power-profiles-daemon`.
- **Compañera de juego** envía a Google imágenes de la ventana que elijas, solo tras autorizarlo y con un indicador visible.
- **Actualizar** desde v0.1.0: detén Rory y ejecuta `python3 install.py actualizar`. `actualizar` conserva los componentes que ya tenías. Para añadir los nuevos usa `personalizada` con la lista completa.
- El centro de actualizaciones consulta y muestra novedades. Instalarlas desde Studio requiere un servicio aparte que no se incluye.

**Armidel · complemento opcional.** Desde Android puedes trabajar en los proyectos de tu PC, conversar con Rory y otras IA en un mismo chat y decidir qué cambios requieren tu permiso. Se instala por separado. [Guía de instalación](https://github.com/ariel33322/armidel) · [Descargas para Linux y Android (APK)](https://github.com/ariel33322/armidel/releases).

Lee los [problemas conocidos](KNOWN-ISSUES.md), los [datos que se envían](PRIVACY.md) y los [cambios](../CHANGELOG.md).

## English

This release adds two programs, **Rory Thermal Control** and **Rory Voice Studio**, and refreshes everything else. Each component installs separately, using the commands above. `rory-setup-dora` installs the Kokoro voice that Voice Studio needs.

- **Thermal Control** was measured on a Dell G5 15 SE. Other machines show the sensors it recognizes. Automatic cooling is off by default and only requests a `power-profiles-daemon` profile.
- **Game companion** sends images of the window you choose to Google, only after you authorize it and with a visible indicator.
- **Upgrading** from v0.1.0: stop Rory and run `python3 install.py actualizar`. It keeps the components you already had. To add the new ones, use `personalizada` with the full list.
- The update center checks and lists updates. Installing them from Studio needs a separate service that is not included.

**Armidel · optional companion.** From Android, you can work on projects on your PC, chat with Rory and other AI assistants in one place, and choose which changes need your approval. Install it separately. [Installation guide](https://github.com/ariel33322/armidel#english) · [Linux and Android (APK) downloads](https://github.com/ariel33322/armidel/releases).

Read the [known issues](KNOWN-ISSUES.md), [data sent to providers](PRIVACY.md) and [changes](../CHANGELOG.md).
