# ElevenLabs

[Español](../es/ELEVENLABS.md) · [Quick guide](QUICKSTART.md)

Optional service. Official documentation checked **December 2, 2026**. Plans, models, output licenses and limits can depend on the account.

1. Create an ElevenLabs account. Check your plan and balance before generating.
2. From **Voices → My Voices**, open **Voice Design**, describe a new voice, audition the options and save one. Use an original voice identity with applicable rights and consent.
3. In **My Voices**, open the saved voice's menu and use **Copy voice ID**. Use a voice in your account. The free tier restricts API access to voices from the public Voice Library.
4. Create a **restricted** API key. Enable **Text to Speech** for synthesis. For catalogs and balance display in Rory, add read access for **Voices**, **Models** and **User/Subscription** as available in the dashboard. Manual voice ID entry is available if voice reads are disabled. Design the voice on the website so Rory's key only needs synthesis and optional reads. Set a credit quota for the key if available and leave unrelated permissions disabled.
5. In **Ajustes → Voz → Proveedor de voz**, save the key, enter the voice ID or choose your voice after **Actualizar**, and select a supported model available to your account. The development report recommends **Eleven v4 Turbo** when available.
6. Set daily and period limits in Rory. Click **Actualizar** to check the balance, use **Probar ElevenLabs** once and compare the actual deduction. The local counter estimates charging, which can depend on model, plan and submitted text. Provider limits and actual balance take precedence.
7. Choose **Automático** with local fallback and install offline voices. **Solo ElevenLabs** reports provider errors. **Solo local** synthesizes on-device. **Silencioso** keeps text only. AI and voice modes are independent.

**General Voice Design instructions.** Describe an original Spanish-speaking voice, specify the register and cadence you want, and compare previews with a short line of your own before saving.

[ElevenLabs](https://elevenlabs.io/) · [Voice Design](https://elevenlabs.io/voice-design) · [Text to Speech](https://elevenlabs.io/docs/overview/capabilities/text-to-speech) · [Pricing](https://elevenlabs.io/pricing/api)

## Voice and testing

The development report describes an **adult, sweet, flirtatious and mischievous** voice. The actual preview says “Hola, soy Rory. ¿Me estabas buscando? Qué casualidad… yo también a ti.” The exact Voice Design prompt, additional dialogues and final settings are pending maintainer confirmation. The maintainer verified the live service and was satisfied with the voice quality. Lab timings from the fake server are documented separately.

PCM arrives with character timestamps. Rory uses them to approximate lip movements, or uses phoneme timing from a compatible local engine. Latency depends on the connection, model and machine. Interrupting stops network reading and local playback. An accepted request may incur credits even if interrupted. Emotional delivery depends on the model and configured tone. The AI's end-of-response emotion tag cannot guide speech that has already played.

**Errors.** For 401, verify the key. For 402 or insufficient quota, verify balance and limits. For 403, check permissions and voice access. For 404, check the ID. For 422, check model settings. A 429 or network failure may trigger a temporary cooldown and local fallback. After a mid-sentence cut, existing audio plays as received and subsequent phrases can use fallback. Free-tier limitations can cover concurrency, voices and commercial use. Check your account terms before redistributing audio.

Rory's code defaults are stability 0.5, similarity 0.75 and speed 1.0. Its initial estimated limits are 300 credits per day and 7,000 per period. Adjust those limits for your plan and verify the actual balance.

Before using an external catalog or generation, select an online mode and give explicit consent for that provider. Saving a key does not consent to transmission. [Data and terms](../PRIVACY.md).

The maintainer tested the live service in their personal installation. This distribution validation did not send requests to ElevenLabs.
