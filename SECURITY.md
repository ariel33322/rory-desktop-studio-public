# Seguridad / Security

Este documento cubre la rama alfa. Antes de compartir una incidencia, ejecuta:

```sh
"$HOME/.local/bin/rory" diagnose
```

Revisa el JSON antes de enviarlo. El diagnóstico informa versiones numéricas, capacidades y comprobaciones de IPC. Su salida excluye claves, texto, perfiles, URL, rutas, PID, nombres del equipo y registros. Si necesitas incluir un registro, censura tus claves, Voice IDs, nombres, rutas, conversaciones y memorias. Usa datos sintéticos para reproducir el problema.

Informa de vulnerabilidades en privado al mantenedor. Si GitHub ofrece **Report a vulnerability** en la pestaña Security, úsalo. Para solicitar un canal privado en una incidencia pública, omite detalles operativos y adjuntos sensibles. Revoca cualquier clave expuesta y verifica si aparece en ramas, tags o artefactos. Una corrección del árbol actual no borra las copias anteriores.

The diagnostic JSON reports numeric versions, capabilities and IPC checks. It excludes credentials, text, profiles, URLs, paths, process IDs, hostnames and logs. Review it before sharing. Redact any separate logs, including API keys, voice IDs, paths, conversations and memories. Use synthetic reproduction data. Report vulnerabilities privately to the maintainer or via GitHub private vulnerability reporting when enabled. Revoke any exposed key.

[Privacidad y servicios externos / Privacy and external services](docs/PRIVACY.md)
