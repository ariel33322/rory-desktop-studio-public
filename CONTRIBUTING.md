# Contribuir / Contributing

**Español.** Parte de una copia limpia. Describe el problema y la versión de Linux, Hyprland, Quickshell y Python. Usa las plantillas de GitHub y datos sintéticos. Mantén la apariencia existente y adjunta comprobaciones separadas para lógica, Qt offscreen y Wayland real. Verifica la licencia antes de añadir un activo. No incluyas claves, IDs de voz, bases de datos ni registros de usuario.

**English.** Start from a clean checkout. Describe the issue and provide Linux, Hyprland, Quickshell and Python versions. Use the issue templates and synthetic data. Preserve existing visuals and report logic, Qt offscreen and real Wayland checks separately. Verify licenses before adding assets. Keep keys, voice IDs, databases and user logs out of submissions.

```sh
python3 -m unittest discover -s tests
python3 assistant/tests/test_gemini.py
python3 assistant/tests/test_voice.py
# Run the following in a test environment that permits local TCP sockets.
python3 assistant/tests/test_core.py
python3 assistant/tests/test_elevenlabs.py
(cd avatar-desktop/engine && deno task build)
```

Cuando cambies el payload de Assistant, actualiza el manifiesto con `python3 installer/update-assistant-manifest.py` y revisa el diff.
When changing the Assistant payload, regenerate the manifest with that command and review its diff.

Usa [el procedimiento Wayland aislado](docs/WAYLAND-REVIEW.md) para verificar la integración gráfica. Ejecuta `python3 installer/audit-release.py` para comprobar el índice y todos los commits alcanzables de las referencias locales. El escáner determinista cubre firmas de credenciales y archivos excluidos. Revisa por separado valores nuevos, permisos, procedencia y artefactos de descarga.

Use [the isolated Wayland procedure](docs/WAYLAND-REVIEW.md) for graphical review. Run `python3 installer/audit-release.py` to scan the index and all reachable commits in local refs. The deterministic scanner checks known credential patterns and excluded files. Review new values, permissions, provenance and download artifacts separately.
