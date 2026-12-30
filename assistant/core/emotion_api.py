"""Interfaces de las subfases 6.2-B…E sobre el sistema emocional (fase 6.2-A). SOLO contratos: nada las usa todavía.

Cómo se conectarán (sin tocar emotion.py por dentro):
  · B · personalidad → Emotions(params=PersonalityModel.params()): equilibrio, sensibilidad y vidas medias (rasgos).
  · C · iniciativa → AutonomyPolicy.decide(snapshot) desde el motor de vida del avatar (host/life), con la fase
        («no_molestar», «ocupado») como veto.
  · D · expresión → ExpressionMap: estado predominante → hueco de Rory Animation Studio (los huecos reservados
        anger, impatience, boredom, joy… ya existen en avatars/rory-mercury/slots.json).
  · Diálogo → DialogueInfluence.hints(snapshot) → texto breve para el sistema del modelo (sin llamadas extra).
  · E · memoria → Emotions.listeners.append(EmotionalMemory.on_change): recibe cada cambio de estado con su causa.
"""
from typing import Protocol


class PersonalityModel(Protocol):
    def params(self) -> dict:
        """Parcial de emotion.PARAMS (baseline, sensitivity, half_life…) derivado del temperamento."""


class DialogueInfluence(Protocol):
    def hints(self, snapshot: dict) -> str:
        """Indicaciones de tono para el diálogo a partir del estado (vacío = sin cambios)."""


class AutonomyPolicy(Protocol):
    def decide(self, snapshot: dict) -> dict | None:
        """Una iniciativa propia ({'behavior': …, 'reason': …}) o None. Nunca en «no_molestar» ni «ocupado»."""


class ExpressionMap(Protocol):
    def slot_for(self, state: str, intensity: float) -> str | None:
        """Hueco de animación (slots.json) para expresar el estado, o None."""


class EmotionalMemory(Protocol):
    def on_change(self, entry: dict, emotions) -> None:
        """Recibe cada cambio de estado (entry con causa); decide si es un recuerdo relevante."""


# referencia para la subfase D (no se usa): estado → hueco reservado del editor
EXPRESSION_SLOTS_DRAFT = {'enfadada': 'anger', 'irritada': 'anger', 'impaciente': 'impatience', 'aburrida': 'boredom',
                          'alegre': 'joy', 'juguetona': 'joy'}
