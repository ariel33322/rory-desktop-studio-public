# Google Gemini

[English](../en/GEMINI.md) · [Guía rápida](GUIA-RAPIDA.md)

Documentación oficial consultada el **2 de diciembre de 2026**. Los modelos, países admitidos, límites y condiciones pueden cambiar.

1. Inicia sesión con una cuenta de Google en AI Studio. En **Projects** crea un proyecto o importa uno de Google Cloud. Comprueba el nivel de uso y la disponibilidad en tu región. Para mantenerte en la cuota gratuita, deja la facturación desactivada.
2. En **API keys**, crea una clave vinculada a ese proyecto. Trátala como contraseña y evita pegarla en comandos, registros o incidencias.
3. En Rory abre **Ajustes → IA → Nube**, elige **Gemini**, pega la clave y pulsa **Guardar**.
4. Pulsa **Consultar modelos en Google** y elige un identificador. También puedes copiar uno de la ficha oficial al campo manual. La lista se filtra por compatibilidad anunciada con `generateContent`. Que aparezca un modelo no garantiza que tu proyecto pueda generar con él.
5. Para comprobar Gemini directamente, selecciona **Solo nube** y pulsa **Probar** una vez. Después elige **Automático** si quieres respaldo. [AI Studio](https://aistudio.google.com/) · [Claves](https://aistudio.google.com/docs/api-key) · [Catálogo](https://aistudio.google.com/api-reference/models/list-models)

**Solo local** usa el motor instalado en tu equipo. **Solo nube** muestra el error si Gemini falla. **Automático** usa el motor local si falta acceso remoto o si Gemini falla antes del primer texto. Rory muestra el motivo del respaldo. Un error después del primer texto conserva la respuesta parcial.

Verifica el límite del proyecto en **Dashboard → Usage / Rate limits** de AI Studio. Las peticiones por minuto o día y los tokens pueden tener límites distintos. [Cuotas](https://aistudio.google.com/docs/rate-limits) · [Precios](https://aistudio.google.com/docs/pricing)

| Error | Qué revisar |
|---|---|
| 400 | Lee el estado y campo devueltos. Revisa el modelo, la configuración de razonamiento y los requisitos del proyecto o la región. |
| 401 | Revisa si la credencial falta, caducó o fue revocada. |
| 403 | Revisa restricciones de clave, permisos del proyecto y API habilitada. |
| 404 | Actualiza el catálogo y prueba otro identificador compatible con generación y con tu proyecto. |
| 429 | Revisa cuotas y espera el reinicio de la ventana. Usa IA local si necesitas seguir. |
| Conexión | Revisa DNS, conectividad y TLS. El modo local funciona con los modelos ya instalados. |

**Caso Rory.** Gemini 2.5 Flash devolvió 404 con un proyecto sin acceso histórico. Rory también enviaba `generationConfig.thinkingConfig.thinkingBudget: 0` a todos los modelos Flash, incluido Gemini 3.5 Flash-Lite. La auditoría cambió la petición a `thinkingLevel: "MINIMAL"` para ese modelo manteniendo el flujo SSE. El mantenedor confirmó que Gemini funcionó después del cambio. Es una validación funcional posterior, sin una comparación controlada de ambas peticiones. [Compatibilidad 2.5](https://discuss.ai.google.dev/t/auth-key-can-list-models-but-generatecontent-returns-http-404-not-found-for-gemini-2-5-flash/180197/2) · [Configuración de razonamiento](https://aistudio.google.com/docs/thinking?generate-content=true)

Antes de usar el catálogo o la generación externa, selecciona un modo en línea y activa el consentimiento explícito de ese proveedor. Guardar una clave no autoriza el envío. [Datos enviados y condiciones](../PRIVACY.md).

La comprobación en vivo del mantenedor se realizó en su instalación personal. La validación de esta distribución no incluyó solicitudes a Gemini.
