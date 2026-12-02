"""Small IPC surface for the voice controller and future resource profiles."""
import asyncio

from . import elevenlabs, engines, wake
from .audio import ASR_MODELS, VOICES
from .controller import DEMO, DEMO_CLOUD


def current_conv(core, req):
    if 'conv' in req:
        conv = req['conv']
        if conv is not None and (type(conv) is not int or not core.store.conv_get(conv)):
            raise ValueError('Conversación desconocida')
        return conv
    conv = core.voice.active_conv
    if conv == 0:
        return None
    if conv and core.store.conv_get(conv):
        return conv
    convs = core.store.conv_list()
    return convs[0]['id'] if convs else None


async def focus(core, req):
    if 'conv' not in req:
        raise ValueError('Indica la conversación activa')
    async with core.voice_lock:
        core.voice.active_conv = current_conv(core, req) or 0
    return {}


async def status(core, req):
    return {**core.voice.status(), 'shortcut': core.ptt.status()}


async def catalog(core, req):
    return {'voices': [[k, label, engines.voice_installed(k)] for k, (_, _, label) in VOICES.items()],
            'models': list(ASR_MODELS),
            'piper': engines.PIPER.is_file(), 'whisper': engines.WHISPER.is_file(),
            'wake_available': wake.available()}


async def devices(core, req):
    try:
        return await engines.devices()
    except (OSError, TimeoutError):
        raise ValueError('PipeWire no está disponible') from None


async def listen(core, req):
    async with core.voice_lock:
        voice = core.voice
        if not core.settings['voice']['mic_enabled'] or voice.suspended:
            raise ValueError('El micrófono de Rory está desactivado')
        conv = current_conv(core, req)
        ptt = req['cmd'] == 'voice.ptt.down'
        if ptt and voice.end_capture and voice.ptt:
            return voice.status()
        # Stop the foreground answer before opening capture (half-duplex).
        if core.foreground and core.foreground.task and not core.foreground.task.done():
            core.foreground.cancel.set()
        was_playing = voice.state == 'reproducción'
        await voice.cancel(interrupt=True)
        if was_playing:
            await asyncio.sleep(0.12)
        voice.listen(conv, automatic=core.settings['voice']['automatic'] and not ptt,
                     test=req['cmd'] == 'voice.mic.test', ptt=ptt)
        return voice.status()


async def end(core, req):
    async with core.voice_lock:
        voice = core.voice
        if voice.end_capture and (req['cmd'] != 'voice.ptt.up' or voice.ptt):
            voice.end_capture.set()
        return voice.status()


async def preview(core, req):
    """«Probar voz»: solo cuando el usuario lo pide (abrir los ajustes nunca genera audio).

    provider: 'local' fuerza el motor local; 'elevenlabs' fuerza ElevenLabs; sin indicar, el modo elegido."""
    async with core.voice_lock:
        voice = core.voice
        if voice.suspended:
            raise ValueError('La voz está suspendida')
        cfg = voice.settings()
        name = req.get('voice', cfg['voice'])
        if name not in VOICES:
            raise ValueError('Voz desconocida')
        cfg['voice'] = name
        provider = req.get('provider')
        if provider not in (None, 'local', 'elevenlabs'):
            raise ValueError('Proveedor desconocido')
        if provider == 'local':
            cfg['tts_mode'] = 'offline'
        elif provider == 'elevenlabs':
            cfg['tts_mode'] = 'online'
            voice.eleven.cooldown_until = 0.0      # probar a petición del usuario = reintento explícito
        if cfg['tts_mode'] == 'silent':
            raise ValueError('Modo silencioso: la síntesis de voz está desactivada')
        text = DEMO
        if cfg['tts_mode'] in ('auto', 'online') and voice.eleven.why_unavailable(cfg) is None:
            text = DEMO_CLOUD
        elif cfg['tts_mode'] == 'online':
            raise ValueError(voice.eleven.why_unavailable(cfg))
        await voice.cancel(interrupt=True)
        voice.start(voice.say, text, cfg)
        return voice.status()


async def el_status(core, req):
    """Estado de ElevenLabs sin tocar la red: clave (solo «configurada ••••»), catálogo guardado, consumo local."""
    cfg = core.settings['voice']
    st = core.voice.eleven.status(cfg)
    st['test_cost'] = elevenlabs.estimate(elevenlabs.prepare(DEMO_CLOUD, st['model'], cfg['el_tags'], cfg['el_tone']),
                                          st['model'], core.voice.eleven.catalog)
    return st


async def el_refresh(core, req):
    """Saldo, modelos y voces de la cuenta. Consultas gratuitas, solo al pulsar «Actualizar»."""
    what = req.get('what') or ['subscription', 'models', 'voices']
    if not isinstance(what, list) or any(w not in ('subscription', 'models', 'voices') for w in what):
        raise ValueError('Consulta desconocida')
    cfg = core.settings['voice']
    if cfg['tts_mode'] not in ('auto', 'online') or cfg['el_external_consent'] is not True:
        raise PermissionError('Activa y autoriza ElevenLabs en Ajustes → Voz')
    eng = core.voice.eleven
    if not eng.configured():
        raise ValueError('Primero guarda la clave de ElevenLabs')
    errors = await asyncio.to_thread(eng.refresh, tuple(what))
    st = await el_status(core, req)
    st['errors'] = errors
    return st


async def el_usage_reset(core, req):
    """Pone a cero el contador local (p. ej., si ElevenLabs renovó el saldo antes de lo previsto)."""
    eng = core.voice.eleven
    with eng.ledger.lock:
        eng.ledger.data = {}
        eng.ledger._roll(eng.reset_unix())
        eng.ledger._save()
    return await el_status(core, req)


async def cancel(core, req):
    async with core.voice_lock:
        if core.foreground:
            core.foreground.cancel.set()
        await core.voice.cancel(interrupt=True)
        return core.voice.status()


async def profile(core, req):
    mode = req.get('mode')
    if mode not in ('normal', 'reduced', 'suspended', 'release'):
        raise ValueError('Perfil desconocido')
    budget = req.get('threads')
    if budget is not None and (type(budget) is not int or budget not in (1, 2)):
        raise ValueError('El presupuesto de voz debe ser de uno o dos hilos')
    async with core.voice_lock:
        voice = core.voice
        await voice.cancel(interrupt=True, release=True)
        if mode != 'release':
            voice.suspended = mode == 'suspended'
            voice.thread_budget = budget or (1 if mode == 'reduced' else None)
        await voice.apply_wake()
        voice.set_state(voice.state, voice.error)
        return voice.status()


HANDLERS = {
    'voice.focus': focus, 'voice.status': status, 'voice.catalog': catalog, 'voice.devices': devices,
    'voice.listen': listen, 'voice.ptt.down': listen, 'voice.mic.test': listen,
    'voice.end': end, 'voice.ptt.up': end, 'voice.preview': preview,
    'voice.cancel': cancel, 'voice.profile': profile,
    'voice.el.status': el_status, 'voice.el.refresh': el_refresh, 'voice.el.usage_reset': el_usage_reset,
}
