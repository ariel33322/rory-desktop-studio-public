"""Elección de proveedor según el modo: auto | local | cloud (+ simulado para pruebas).

auto  → nube si hay clave y conexión; si no, o si la nube falla antes del primer token, local.
local → solo el modelo local (funciona sin Internet).
cloud → solo la nube (si no está disponible, se informa del error; no hay respaldo).
"""
from . import engine as engine_mod
from . import providers as P


class Router:
    def __init__(self, settings, log):
        self.settings = settings
        self.log = log
        self.llama = engine_mod.LlamaEngine(settings, log)
        self.ollama = engine_mod.OllamaEngine(settings, log)
        self.mock = P.Mock(settings)

    # proveedores concretos según la configuración vigente
    def local(self):
        eng = self.settings['ai']['local']['engine']
        if eng == 'ollama':
            return P.Ollama(self.settings, managed=self.ollama), self.settings['ai']['local']['ollama_model']
        if eng == 'openai-compatible':
            return P.CompatibleURL(self.settings), self.settings['ai']['local'].get('compatible_model', 'local')
        return P.LlamaCpp(self.settings, self.llama), self.settings['ai']['local']['model']

    def cloud(self):
        c = self.settings['ai']['cloud']
        name = c['provider']
        if name == 'ollama-remote':
            return P.Ollama(self.settings, url=c['urls'].get('ollama-remote', '')), c['models'].get(name, '')
        return P.CLOUD[name](self.settings), c['models'].get(name, '')

    def external_allowed(self):
        ai = self.settings['ai']
        cloud = ai['cloud']
        return ai['mode'] != 'local' and cloud['external_consent'] == cloud['provider']

    def plan(self):
        """Lista ordenada de candidatos: [(proveedor, modelo, vía)]. Puede hacer una comprobación de red (≤1,5 s)."""
        ai = self.settings['ai']
        if ai['simulate']:
            return [(self.mock, 'rory-simulada', 'simulado')], None
        mode = ai['mode']
        if mode == 'local':
            p, m = self.local()
            return [(p, m, 'local')], None
        if not self.external_allowed():
            why = 'Falta autorizar el proveedor externo en Ajustes → IA'
            if mode == 'cloud':
                raise P.ProviderError('permission', why)
            p, m = self.local()
            return [(p, m, 'local')], why
        cp, cm = self.cloud()
        if mode == 'cloud':
            return [(cp, cm, 'nube')], None
        ok, why = cp.check()
        lp, lm = self.local()
        if ok:
            return [(cp, cm, 'nube'), (lp, lm, 'local')], None
        # sin clave no es un respaldo: es el funcionamiento normal en modo automático
        return [(lp, lm, 'local')], (why if cp.key() else None)

    def status(self):
        ai = self.settings['ai']
        cp, cm = self.cloud()
        lp, lm = self.local()
        c_ok, c_why = cp.check() if self.external_allowed() else (False, 'red desactivada o proveedor sin autorizar')
        l_ok, l_why = lp.check()
        if ai['simulate']:
            active = {'via': 'simulado', 'provider': 'Simulado', 'model': 'rory-simulada'}
        elif ai['mode'] == 'local' or (ai['mode'] == 'auto' and not c_ok):
            active = {'via': 'local', 'provider': lp.label, 'model': lm}
        else:
            active = {'via': 'nube', 'provider': cp.label, 'model': cm}
        return {'mode': ai['mode'], 'simulate': ai['simulate'], 'active': active,
                'cloud': {'provider': cp.id, 'label': cp.label, 'model': cm, 'ok': c_ok, 'reason': c_why},
                'local': {'engine': lp.id, 'label': lp.label, 'model': lm, 'ok': l_ok, 'reason': l_why,
                          'engine_state': self.llama.status() if lp.id == 'llamacpp' else None}}

    def catalog(self):
        out = {'cloud': {}, 'local': {}}
        for name, cls in P.CLOUD.items():
            out['cloud'][name] = {'label': cls.label, 'models': cls(self.settings).models()}
        out['cloud']['ollama-remote'] = {'label': 'Ollama remoto', 'models': []}
        out['local']['llamacpp'] = {'label': 'llama.cpp (integrado)', 'models': self.llama.available_models(),
                                    'devices': ['cpu', 'vulkan:1', 'vulkan:0']}
        out['local']['ollama'] = {'label': 'Ollama', 'models': []}
        out['local']['openai-compatible'] = {'label': 'Servidor compatible OpenAI', 'models': []}
        return out

    def shutdown(self):
        self.llama.shutdown()
        self.ollama.shutdown()
