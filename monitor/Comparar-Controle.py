"""Compare two VI-BR-PORT control runs using their recorded manifests and presents."""

import argparse
import csv
import hashlib
import json
import math
import statistics
from datetime import datetime
from pathlib import Path

FRAME_BUDGET_MS = 1000 / 30
SETTINGS = ('wave', 'profile', 'output', 'barMB', 'workers', 'thin', 'wideWake', 'upscaler')
SHOT_NAMES = ('varanda-antes.png', 'varanda-depois.png')


def record(path, name):
    return json.loads((path / name).read_text(encoding='utf-8-sig'))


def epoch_ms(value):
    return round(datetime.fromisoformat(value).timestamp() * 1000)


def digest(path):
    with path.open('rb') as file:
        return hashlib.file_digest(file, 'sha256').hexdigest()


def percentile(values, fraction):
    return values[math.ceil(fraction * len(values)) - 1]


def metrics(rows):
    times = sorted(row['IntervalUs'] / 1000 for row in rows)
    count = len(times)
    total = sum(times)
    slow = times[-math.ceil(count * 0.01):]
    return {
        'frames': count, 'seconds': total / 1000, 'fps': 1000 * count / total,
        'meanMs': total / count, 'p50Ms': statistics.median(times),
        'p95Ms': percentile(times, .95), 'p99Ms': percentile(times, .99),
        'low1Fps': 1000 / statistics.mean(slow),
        'budgetTimeFraction': sum(t for t in times if t > FRAME_BUDGET_MS) / total,
        'over100Ms': sum(t > 100 for t in times),
        'drawsMedian': statistics.median(row['Draws'] for row in rows),
        'worst': sorted(rows, key=lambda row: row['IntervalUs'], reverse=True)[:10],
    }

def mapping_samples(path):
    if not path.is_file():
        return []
    samples = []
    with path.open(encoding='utf-8') as file:
        for line in file:
            if not line.startswith('M\t'):
                continue
            fields = line.rstrip('\r\n').split('\t')[1:]
            if len(fields) != 16:
                raise ValueError('registro de mapeamento incompleto')
            samples.append([int(value) for value in fields])
    return samples



def mapping_metrics(samples):
    return {
        'secondsWithActivity': len(samples),
        'xmemMaxCallMs': max((sample[4] for sample in samples), default=None),
        'xmemCalls': sum(sample[1] for sample in samples),
        'xmemPages': sum(sample[2] for sample in samples),
        'xmemReportedMs': sum(sample[3] for sample in samples),
        'xmemLockWaitMs': sum(sample[5] for sample in samples),
        'win32MapCalls': sum(sample[12] for sample in samples),
    }


def load_run(path, segments, route, expect_seconds):
    run = record(path, 'rodada.json')
    result = record(path, 'resultado.json')
    window = record(path, 'janela.json')
    end = record(path, 'fim.json')
    settings = record(path, 'configuracao-efetiva.json')
    start = epoch_ms(window['start'])
    anchor = epoch_ms(window['sceneAnchor']) if window.get('sceneAnchor') else None
    preparation = window.get('preparation', [])
    errors = []
    if end['exitCode'] != 0 or result.get('foregroundMisses') != 0 or not window.get('focusedAtScene'):
        errors.append('encerramento ou foco inválido')
    if window['seconds'] != expect_seconds or result.get('focusSamples', 0) < expect_seconds * 1.65:
        errors.append('duração ou cobertura de foco insuficiente')
    if preparation and (anchor is None or any(
            not anchor <= epoch_ms(pulse['sent']) < start for pulse in preparation)):
        errors.append('preparação fora do intervalo entre o marco e a janela')
    if any(settings.get(key) in (None, '') for key in SETTINGS):
        errors.append('manifesto efetivo incompleto')
    if settings.get('launcherHash') != run.get('launcherHash') or settings.get('cache') != run.get('cache'):
        errors.append('launcher ou cache divergiu do manifesto')
    if not run.get('binaryHash') or run['binaryHash'] != result.get('binaryHash'):
        errors.append('build divergiu do resultado')
    save_identity = (run.get('manualSlot') or {}).get('hashes') or result.get('autosaveHashes')
    if not isinstance(save_identity, dict) or not {'0', '1', 'manifest'} <= save_identity.keys():
        errors.append('identidade do checkpoint ausente')
    if route:
        expected = [(i, 'L') for i in range(20, 40, 2)] + [(i, 'W') for i in range(40, 60)]
        pulses = record(path, 'trajeto.json')
        if [(pulse['offset'], pulse['key']) for pulse in pulses] != expected or any(
            not 0 <= epoch_ms(pulse['sent']) - start - pulse['offset'] * 1000 <= 1000
            for pulse in pulses
        ):
            errors.append('ordem, tipo ou horário de entrada divergente')
    shots = {name: digest(path / name) for name in SHOT_NAMES if (path / name).is_file()}
    if len(shots) != len(SHOT_NAMES):
        errors.append('capturas da cena ausentes')
    host_windows = result.get('hostWindows', [])
    if (len(host_windows) < max(1, math.floor(expect_seconds / 5) - 2)
            or any(int(window['compiling']) for window in host_windows)):
        errors.append('cache quente sem confirmação por telemetria')
    present_file = path / 'presents-runtime.csv'
    with present_file.open(encoding='utf-8-sig', newline='') as file:
        rows = [{key: int(row[key]) for key in ('EpochMs', 'Frame', 'IntervalUs', 'Draws')}
                for row in csv.DictReader(file)
                if start <= int(row['EpochMs']) < start + expect_seconds * 1000]
    if any(row['IntervalUs'] <= 0 for row in rows) or any(
        right['Frame'] <= left['Frame'] or right['EpochMs'] < left['EpochMs']
        for left, right in zip(rows, rows[1:])
    ):
        errors.append('presents fora de ordem, repetidos ou não positivos')
    streaming_file = path / 'streaming.tsv'
    streaming = mapping_samples(streaming_file)
    groups = {}
    for label, offset, duration in segments:
        selected = [row for row in rows if start + offset * 1000 <= row['EpochMs']
                    < start + (offset + duration) * 1000]
        # The first interval may start outside this segment.
        valid = [row for row in selected[1:] if row['IntervalUs'] > 0]
        if not valid:
            errors.append(f'trecho {label} sem intervalos')
            continue
        groups[label] = metrics(valid)
        if streaming_file.is_file():
            # A sample covers the second preceding its timestamp.
            groups[label]['mapping'] = mapping_metrics([
                sample for sample in streaming if start + (offset + 1) * 1000 <= sample[0]
                < start + (offset + duration) * 1000
            ])
        if groups[label]['seconds'] < duration * .9:
            errors.append(f'trecho {label} com menos de 90% de cobertura')
    return {
        'path': str(path.resolve()), 'startEpochMs': start, 'identity': {
            'binaryHash': run.get('binaryHash'), 'launcherHash': run.get('launcherHash'),
            'cache': run.get('cache'), 'checkpointHashes': save_identity,
            'settleMs': start - anchor if anchor is not None else None,
            'preparation': [pulse['key'] for pulse in preparation],
            'mapThreads': run.get('mapThreads'),
            'streamingLog': streaming_file.is_file(),
            'manualOnly': run.get('manualOnly'), **{key: settings.get(key) for key in SETTINGS},
        }, 'errors': errors, 'segments': groups, 'shotsSha256': shots,
        'presentsSha256': digest(present_file),
    }


def compare(left, right, draw_drift, scene_verified, vary_map_threads=False):
    different = sorted(key for key, value in left['identity'].items() if right['identity'].get(key) != value)
    errors = [f'braço {index + 1} · {error}' for index, run in enumerate((left, right)) for error in run['errors']]
    if vary_map_threads:
        settings = [run['identity']['mapThreads'] for run in (left, right)]
        if any(not isinstance(value, int) or not 1 <= value <= 32 for value in settings) or 'mapThreads' not in different:
            errors.append('A/B precisa de MapThreads explícito e diferente nos dois braços')
        else:
            different.remove('mapThreads')
    if different:
        errors.append('identidade divergente em ' + ', '.join(different))
    if (left['path'] == right['path'] or left['startEpochMs'] == right['startEpochMs']
            or left['presentsSha256'] == right['presentsSha256']):
        errors.append('as duas entradas representam a mesma rodada')
    pairs = {}
    for name, a in left['segments'].items():
        b = right['segments'].get(name)
        if b is None:
            continue
        denominator = (a['drawsMedian'] + b['drawsMedian']) / 2
        delta = abs(a['drawsMedian'] - b['drawsMedian']) / denominator if denominator else 0
        pairs[name] = {
            'drawDrift': delta, 'withinDrawTolerance': delta <= draw_drift,
            'deltaFps': b['fps'] - a['fps'], 'deltaMeanMs': b['meanMs'] - a['meanMs'],
            'deltaP95Ms': b['p95Ms'] - a['p95Ms'], 'deltaP99Ms': b['p99Ms'] - a['p99Ms'],
        }
    return {
        'qualified': not errors and bool(pairs) and scene_verified and
        all(pair['withinDrawTolerance'] for pair in pairs.values()),
        'sceneVerified': scene_verified, 'drawDriftTolerance': draw_drift,
        'errors': errors, 'comparison': pairs, 'runs': [left, right],
        'source': 'intervalos de Present no runtime com IDs do título',
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('reference', type=Path)
    parser.add_argument('repeat', type=Path)
    parser.add_argument('--stationary-seconds', type=int, help='usar janela estacionária inteira')
    parser.add_argument('--draw-drift', type=float, default=.05, help='limite provisório de deriva de draws')
    parser.add_argument('--scene-verified', action='store_true',
                        help='registrar confirmação independente de cena, posição, câmera e marcos')
    parser.add_argument('--vary-map-threads', action='store_true',
                        help='qualificar um A/B em que apenas MapThreads pode variar')
    args = parser.parse_args()
    if not 0 <= args.draw_drift <= 1 or (args.stationary_seconds is not None and args.stationary_seconds < 5):
        parser.error('limite de deriva deve estar entre 0 e 1 e janela deve ter pelo menos 5 s')
    route = args.stationary_seconds is None
    seconds = 60 if route else args.stationary_seconds
    segments = [('parado', 0, 20), ('giro', 20, 20), ('avanço', 40, 20)] if route else [('parado', 0, seconds)]
    try:
        data = [load_run(path, segments, route, seconds) for path in (args.reference, args.repeat)]
    except (ValueError, OSError, KeyError, TypeError) as error:
        parser.exit(2, f'Rodada ilegível: {error}\n')
    report = compare(*data, args.draw_drift, args.scene_verified, args.vary_map_threads)
    print(json.dumps(report, ensure_ascii=True, indent=2))
    return 0 if report['qualified'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
