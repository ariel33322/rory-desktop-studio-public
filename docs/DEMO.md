# Demostración verificable / Reproducible demo

Esta prueba se ejecutó desde una exportación del índice Git y un directorio personal temporal. Se cargaron artefactos de descarga en caché y se verificaron por SHA-256. El proceso de inferencia se ejecutó en un namespace con solo loopback. Los datos y el prompt fueron sintéticos.

This test used an export of the Git index and a temporary home. Cached download artifacts were checked against pinned SHA-256 values. Inference ran in a network namespace containing only loopback. The data and prompt were synthetic.

| Acción / Action | Resultado / Result |
|---|---|
| Instalar / Install Studio + Crimson Noir + Assistant | Plan aplicado y respaldo creado / Applied file plan, created backup |
| Configurar / Set up llama.cpp CPU + Qwen3.5-0.8B | Archivo y modelo verificados / Archive and model verified |
| Inferencia de consola offline / Offline CLI inference | `¡Hola! ¿En qué puedo ayudarte` |
| Desinstalar / Uninstall | Lanzadores retirados y GGUF conservado / Launchers removed, GGUF retained |

El proceso de prueba de la aplicación no pudo abrir su socket Unix en el entorno de auditoría. Esta demostración cubre el instalador y el motor CLI.
The application's test process could not bind its Unix socket in the audit environment. This demo covers installation and CLI inference.
