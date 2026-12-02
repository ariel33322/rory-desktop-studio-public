"""Bounded detection of exact repetition, independent of model or tokenizer."""
import re

WORD = re.compile(r'\w+|[^\s\w]')


class RepetitionGuard:
    def __init__(self):
        self.tail = ''

    def feed(self, chunk):
        self.tail = (self.tail + chunk)[-4096:]
        text = self.tail.rstrip()
        if len(text) >= 96 and text[-96:] == text[-1] * 96:
            return True
        words = WORD.findall(text.casefold())[-160:]
        for width in range(1, len(words) // 6 + 1):
            unit = words[-width:]
            if (width >= 3 or sum(map(len, unit)) >= 8) and words[-6 * width:] == unit * 6:
                return True
        return False
