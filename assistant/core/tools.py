"""Interfaz para herramientas futuras con permisos explícitos. EN ESTA FASE NO HAY NINGUNA HABILITADA.
(Las de solo lectura del modelo local son otra cosa, con su propia lista cerrada: core/agent.py.)

Diseño:
  - Cada herramienta declara un nivel de riesgo y un permiso (`permission`).
  - Una herramienta solo es invocable si: está registrada, su permiso está concedido en `grants` (que en esta fase
    está vacío y no se puede modificar por IPC) y, para riesgo ≥ 'escritura', el usuario confirma cada uso.
  - El modelo nunca recibe herramientas en esta fase: los proveedores solo intercambian texto. La única "acción"
    del modelo es la etiqueta de comportamiento del avatar, validada contra una lista blanca (behavior.py).
"""
from dataclasses import dataclass, field

RISK = ('lectura', 'escritura', 'sistema')


@dataclass
class Tool:
    name: str
    description: str
    risk: str                      # lectura | escritura | sistema
    permission: str                # p. ej. 'reloj.leer', 'archivos.escribir', 'delegar.codex'
    params: dict = field(default_factory=dict)
    planned_phase: str = ''
    enabled: bool = False


# Catálogo previsto (documentación viva de la interfaz; ninguna se ejecuta)
PLANNED = [
    Tool('hora_y_fecha', 'Consultar la hora y la fecha', 'lectura', 'reloj.leer', planned_phase='reloj y escritorio'),
    Tool('estado_audio', 'Leer la música que suena y el nivel del visualizador', 'lectura', 'audio.leer',
         planned_phase='reloj y visualizador'),
    Tool('recordatorio', 'Crear un recordatorio local', 'escritura', 'recordatorios.escribir', planned_phase='automatización'),
    Tool('delegar_codex', 'Encargar una tarea de programación a Codex', 'sistema', 'delegar.codex', planned_phase='delegación'),
    Tool('delegar_claude_code', 'Encargar una tarea a Claude Code', 'sistema', 'delegar.claude_code', planned_phase='delegación'),
    Tool('abrir_aplicacion', 'Abrir una aplicación del escritorio', 'sistema', 'escritorio.aplicaciones',
         planned_phase='automatización'),
]


class ToolRegistry:
    def __init__(self):
        self.tools = {t.name: t for t in PLANNED}
        self.grants = frozenset()      # sin permisos concedidos en esta fase

    def describe(self):
        return [{'name': t.name, 'description': t.description, 'risk': t.risk, 'permission': t.permission,
                 'phase': t.planned_phase, 'enabled': False} for t in self.tools.values()]

    def for_model(self):
        """Herramientas que se ofrecerían al modelo: ninguna en esta fase."""
        return []

    def invoke(self, name, args, confirm=None):
        raise PermissionError(f'herramienta no habilitada en esta fase: {name}')
