import importlib.util
from pathlib import Path
import unittest


SPEC = importlib.util.spec_from_file_location('timeline', Path(__file__).with_name('Cruzar-Timeline.py'))
timeline = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(timeline)


class TimelineTest(unittest.TestCase):
    def test_intersection_counts_overlapping_submissions_once(self):
        self.assertEqual(timeline.busy_us(10, 50, [(1, 25), (20, 40), (37, 44), (45, 60)]), 39)

    def test_missing_ids_and_unsuccessful_presents_break_intervals(self):
        events = [
            {'name': 'DXGI Present returned', 'ts': frame * 1000,
             'args': {'title_frame': frame, 'hresult': status}}
            for frame, status in ((5, 0), (6, 1), (7, 0), (8, 0), (10, 0))
        ]
        measured = {event['args']['title_frame']: {'EpochMs': 1, 'IntervalUs': 1000, 'Draws': 20}
                    for event in events}
        result = timeline.summarize(events, measured)
        self.assertEqual([row['frame'] for row in result['intervals']], [8])
        self.assertEqual(result['nonzeroHresults'], [{'frame': 6, 'hresult': 1}])


if __name__ == '__main__':
    unittest.main()
