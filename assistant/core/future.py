"""Interfaces de fases posteriores."""
from typing import Iterator, Protocol


class WakeWord(Protocol):
    def listen(self) -> Iterator[float]:
        """Produce marcas de tiempo cuando detecta la palabra clave."""


class Delegate(Protocol):
    """Delegación de tareas a Codex / Claude Code: siempre con confirmación explícita del usuario y en un
    directorio de trabajo acotado. Requiere el permiso 'delegar.*' (tools.py)."""
    def propose(self, task: str) -> dict: ...


class DesktopBridge(Protocol):
    """Integración con el reloj, el visualizador de audio y otros elementos (Crimson Noir / Rory Hyprland) mediante
    sus propias interfaces IPC, sin modificar sus archivos."""
    def events(self) -> Iterator[dict]: ...


STATUS = {
    'wake_word': {'planned': 'openWakeWord / whisper.cpp', 'enabled': False},
    'desktop': {'planned': 'reloj, visualizador, notificaciones', 'enabled': False},
    'delegation': {'planned': 'Codex, Claude Code (con confirmación)', 'enabled': False},
}
