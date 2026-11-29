"""Join diagnostic PresentX and DXGI events to the runtime CSV by title frame ID."""

import argparse
import csv
import json
import re
from pathlib import Path


def unique(events, name):
    result = {}
    for event in events:
        if event.get('name') != name:
            continue
        frame = event['args']['title_frame']
        if frame in result:
            raise ValueError(f'{name}: ID de quadro repetido {frame}')
        result[frame] = event
    return result


def busy_us(start, end, intervals):
    cursor = start
    total = 0.0
    for lower, upper in intervals:
        if lower >= end:
            break
        lower, upper = max(lower, cursor), min(upper, end)
        if lower < upper:
            total += upper - lower
            cursor = upper
    return total


def summarize(events, measured):
    guest = unique(events, 'a frame ends')
    host = unique(events, 'DXGI Present returned')
    gpu = sorted((e['ts'], e['ts'] + e['dur']) for e in events if
                 e.get('tid') == 0 and e.get('ph') == 'X'
                 and re.fullmatch(r'submission \d+', e.get('name', '')))
    ordered = sorted(host.items(), key=lambda pair: pair[1]['ts'])
    rows = []
    for (previous_id, previous), (frame, current) in zip(ordered, ordered[1:]):
        current_us = current['ts']
        previous_us = previous['ts']
        status = current['args']['hresult']
        if (frame != previous_id + 1 or status != 0 or previous['args']['hresult'] != 0
                or frame not in measured or previous_id not in measured or current_us <= previous_us):
            continue
        duration = current_us - previous_us
        rendered = measured[frame]
        card_busy = busy_us(previous_us, current_us, gpu) if gpu else None
        title = guest.get(frame)
        rows.append({
            'frame': frame,
            'epochMs': rendered['EpochMs'],
            'csvIntervalUs': rendered['IntervalUs'],
            'traceIntervalUs': round(duration),
            'gpuBusyUs': round(card_busy) if card_busy is not None else None,
            'gpuWithoutRecordedSubmissionUs': round(duration - card_busy) if card_busy is not None else None,
            'guestToHostUs': round(current_us - title['ts']) if title else None,
            'draws': rendered['Draws'],
        })
    return {
        'guestEvents': len(guest), 'hostEvents': len(host),
        'pairedById': len(guest.keys() & host.keys()),
        'framesWithCsv': len(host.keys() & measured.keys()),
        'nonzeroHresults': [{'frame': frame, 'hresult': event['args']['hresult']}
                            for frame, event in ordered if event['args']['hresult'] != 0],
        'gpuSubmissionSpans': len(gpu),
        'intervals': rows,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('trace', type=Path)
    parser.add_argument('presents', type=Path)
    args = parser.parse_args()
    try:
        events = json.loads(args.trace.read_text(encoding='utf-8-sig'))['traceEvents']
        with args.presents.open(encoding='utf-8-sig', newline='') as data:
            rows = {}
            for row in csv.DictReader(data):
                frame = int(row['Frame'])
                if frame in rows:
                    raise ValueError(f'CSV de present: ID de quadro repetido {frame}')
                rows[frame] = {key: int(row[key]) for key in ('EpochMs', 'IntervalUs', 'Draws')}
        summary = summarize(events, rows)
        if not summary['hostEvents']:
            raise ValueError('timeline sem eventos DXGI Present returned com ID de quadro')
    except (OSError, ValueError, KeyError, TypeError) as error:
        parser.exit(2, f'{error}\n')
    print(json.dumps(summary, ensure_ascii=True, indent=2))
    return 0 if summary['intervals'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
