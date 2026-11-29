"""Regression tests for control qualification using synthetic manifests and frames."""

import csv
import importlib.util
import json
import tempfile
import unittest
from pathlib import Path

spec = importlib.util.spec_from_file_location('control', Path(__file__).with_name('Comparar-Controle.py'))
control = importlib.util.module_from_spec(spec)
spec.loader.exec_module(control)


class ControlTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.directory = Path(temporary.name)

    def run_fixture(self, name, at, *, draws=5000, misses=0, duplicate=False, hash_value='a', preparation=None):
        path = self.directory / name
        path.mkdir()
        settings = dict.fromkeys(control.SETTINGS, 'fixed')
        settings.update(cache='cache', launcherHash='launcher')
        window = {'start': at, 'seconds': 10, 'focusedAtScene': True}
        if preparation:
            window.update(preparation)
        run = dict(cache='cache', launcherHash='launcher', binaryHash='build', manualOnly=True)
        run['manualSlot'] = {'hashes': {'0': hash_value, '1': 'b', 'manifest': 'm'}}
        result = dict(binaryHash='build', foregroundMisses=misses, focusSamples=19,
                      hostWindows=[{'compiling': 0}])
        for label, value in {'rodada': run, 'resultado': result, 'janela': window,
                             'fim': {'exitCode': 0}, 'configuracao-efetiva': settings}.items():
            (path / f'{label}.json').write_text(json.dumps(value), encoding='utf-8')
        for shot in control.SHOT_NAMES:
            (path / shot).write_bytes(b'fixture')
        start = control.epoch_ms(at)
        with (path / 'presents-runtime.csv').open('w', newline='', encoding='utf-8') as file:
            writer = csv.writer(file)
            writer.writerow(['EpochMs', 'Frame', 'IntervalUs', 'Draws'])
            for index in range(240):
                frame = 7 if duplicate and index == 8 else index
                writer.writerow([start + 41 * index, frame, 41000, draws])
        return control.load_run(path, [('parado', 0, 10)], False, 10)

    def pair(self, **changed):
        first = self.run_fixture('a', '2026-11-29T13:00:00-03:00')
        second = self.run_fixture('b', '2026-11-29T13:01:00-03:00', **changed)
        return first, second

    def test_valid_pair_requires_scene_confirmation(self):
        runs = self.pair()
        self.assertTrue(control.compare(*runs, .05, True)['qualified'])
        self.assertFalse(control.compare(*runs, .05, False)['qualified'])

    def test_save_change_rejects_pair(self):
        result = control.compare(*self.pair(hash_value='other'), .05, True)
        self.assertFalse(result['qualified'])
        self.assertIn('checkpointHashes', result['errors'][-1])

    def test_focus_and_repeated_frame_reject_pair(self):
        result = control.compare(*self.pair(misses=1, duplicate=True), .05, True)
        self.assertFalse(result['qualified'])
        self.assertEqual(len(result['errors']), 2)

    def test_draw_drift_rejects_pair(self):
        result = control.compare(*self.pair(draws=5800), .05, True)
        self.assertFalse(result['qualified'])
        self.assertFalse(result['comparison']['parado']['withinDrawTolerance'])

    def test_same_attempt_rejected(self):
        first, _ = self.pair()
        self.assertFalse(control.compare(first, first, .05, True)['qualified'])

    def test_preparation_must_precede_the_measured_window(self):
        _, second = self.pair(preparation={
            'sceneAnchor': '2026-11-29T13:00:30-03:00',
            'preparation': [{'key': 'W', 'sent': '2026-11-29T13:01:01-03:00'}],
        })
        self.assertIn('preparação fora do intervalo entre o marco e a janela', second['errors'])

    def test_map_thread_experiment_only_allows_the_explicit_setting(self):
        first, second = self.pair()
        first['identity']['mapThreads'] = 1
        second['identity']['mapThreads'] = 8
        self.assertFalse(control.compare(first, second, .05, True)['qualified'])
        self.assertTrue(control.compare(first, second, .05, True, True)['qualified'])
        second['identity']['output'] = 'different'
        self.assertFalse(control.compare(first, second, .05, True, True)['qualified'])


if __name__ == '__main__':
    unittest.main()
