# Google Gemini

[Español](../es/GEMINI.md) · [Quick guide](QUICKSTART.md)

Official documentation checked **December 2, 2026**. Model names, supported regions, quotas and terms can change.

1. Sign in to Google AI Studio with a Google account. Create or import a Google Cloud project under **Projects** and check its tier and regional availability. Leave billing disabled to stay within the free tier.
2. Create a key for the project under **API keys**. Treat it like a password and keep it out of command lines, logs and issues.
3. In Rory, open **Ajustes → IA → Nube**, select **Gemini**, enter the key and click **Guardar**.
4. Click **Consultar modelos en Google** and choose a model. You can also enter an official model identifier manually. The list reflects advertised `generateContent` support, while actual access depends on the project.
5. Select **Solo nube** and click **Probar** once to verify Gemini directly. Select **Automático** afterward for local fallback. [AI Studio](https://aistudio.google.com/) · [Keys](https://aistudio.google.com/docs/api-key) · [Models](https://aistudio.google.com/api-reference/models/list-models)

**Solo local** uses the engine installed on your machine. **Solo nube** shows the cloud error. **Automático** uses the local model if Gemini is unavailable or fails before the first text. Rory displays the reason. Errors after text starts preserve the partial response.

Check project quotas in AI Studio under **Dashboard → Usage / Rate limits**. Request limits and token limits can reset on different schedules. [Rate limits](https://aistudio.google.com/docs/rate-limits) · [Pricing](https://aistudio.google.com/docs/pricing)

| Failure | What to check |
|---|---|
| 400 | Inspect the status and field reported by Google, the model, thinking settings and project or regional requirements. |
| 401 | Check for a missing, expired or revoked key. |
| 403 | Check key restrictions, project permissions and API availability. |
| 404 | Refresh the catalog and choose a generation model your project can use. |
| 429 | Check quota and reset time, or switch to local AI. |
| Connection | Check DNS, connectivity and TLS. Local mode works with installed models. |

**Rory case.** A project without historical access received a 404 for Gemini 2.5 Flash. Rory also sent `generationConfig.thinkingConfig.thinkingBudget: 0` to all Flash models. The audit changed Gemini 3.5 Flash-Lite to `thinkingLevel: "MINIMAL"` and retained SSE streaming. The maintainer confirmed normal operation after the fix. A controlled comparison of the two requests remains unavailable. [2.5 access notice](https://discuss.ai.google.dev/t/auth-key-can-list-models-but-generatecontent-returns-http-404-not-found-for-gemini-2-5-flash/180197/2) · [Thinking settings](https://aistudio.google.com/docs/thinking?generate-content=true)

Before using an external catalog or generation, select an online mode and give explicit consent for that provider. Saving a key does not consent to transmission. [Data and terms](../PRIVACY.md).

The maintainer tested the live service in their personal installation. This distribution validation did not send requests to Gemini.
