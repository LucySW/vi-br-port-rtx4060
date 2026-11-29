"""Compare the position of two fixed landmarks in the Key Lento control captures."""
import itertools
import json
from pathlib import Path
import sys

import numpy as np
from PIL import Image


LANDMARKS = {
    'molduraDaPorta': (129, 180, 460, 300),
    'quinaDaParede': (710, 152, 781, 372),
}
PIXEL_TOLERANCE = 3


def gradients(path):
    with Image.open(path) as source:
        gray = np.asarray(source.convert('L'), dtype=np.float32)
    return gray[:, 2:] - gray[:, :-2]


def locate(reference, other, box, radius=28):
    x0, y0, x1, y1 = box
    template = reference[y0:y1:2, x0:x1:2]
    template = template - template.mean()
    spread = np.linalg.norm(template)
    best = (-1.0, 0, 0)
    for dx, dy in itertools.product(range(-radius, radius + 1), repeat=2):
        sample = other[y0 + dy:y1 + dy:2, x0 + dx:x1 + dx:2]
        sample = sample - sample.mean()
        norm = np.linalg.norm(sample) * spread
        if norm:
            quality = float(np.einsum('ij,ij->', template, sample) / norm)
            if quality > best[0]:
                best = (quality, dx, dy)
    score, dx, dy = best
    return {'dx': dx, 'dy': dy, 'correlation': round(score, 4),
            'aligned': max(abs(dx), abs(dy)) <= PIXEL_TOLERANCE and score >= .65}


def main(first, second):
    attempts = [Path(first), Path(second)]
    captures = [attempt / f'varanda-{moment}.png' for attempt in attempts
                for moment in ('antes', 'depois')]
    reference = gradients(captures[0])
    reports = []
    for capture in captures[1:]:
        other = gradients(capture)
        if other.shape != reference.shape:
            raise ValueError('as capturas têm dimensões diferentes')
        reports.append({'capture': str(capture), 'landmarks': {
            name: locate(reference, other, box) for name, box in LANDMARKS.items()
        }})
    print(json.dumps({'reference': str(captures[0]), 'reports': reports,
                      'aligned': all(result['aligned'] for report in reports
                                     for result in report['landmarks'].values())}, indent=2))


if __name__ == '__main__':
    main(*sys.argv[1:])
