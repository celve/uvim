"""Compare one hit per target, all coordinates in points from the window's top left."""
import json
from pathlib import Path
import sys

corpus = Path(__file__).resolve().parents[2] / 'Tests/ClickablesTests/Corpus'


def match(boxes, points):
    # Give a nested button first claim on its hits, ahead of the row around it.
    regions = [(w*h, i, a, b, a+w, b+h) for i, box in enumerate(boxes)
               for a, b, w, h in (box if isinstance(box[0], list) else [box])]
    hits = set()
    for x, y in points:
        inside = [(size, i) for size, i, l, t, r, b in regions if l <= x < r and t <= y < b]
        if inside:
            hits.add(min(inside)[1])
    return hits


def read_scans(lines):
    scans = []
    for line in lines:
        tag, *rest = line.split()
        if tag in ('warm', 'first', 'retry'):
            stats = dict(s.split('=') for s in rest if '=' in s)
            stats.update(phase=tag, points=[])
            scans.append(stats)
        else:
            scans[-1]['points'].append(tuple(map(float, rest[:2])))
    return scans


def percent(a, b):
    return f'{100*a/b:.1f}' if b else '—'


def report(folder):
    labels = json.loads((corpus / 'expected.json').read_text())
    remaining = set(labels)
    matched = targets = expected = 0
    print('Window Start First(ms/targets/stop) Retries Partial/20 Targets Matched Expected Recall% Precision% After-pause(ms) '
          'Total Window Covers Page Reads Extra Walk (warm p50/p95 ms)')
    for path in sorted(folder.glob('*.run')):
        scans = read_scans(path.read_text().splitlines())
        warm = [s for s in scans if s['phase'] == 'warm']
        if len(warm) != 20 or any(len(s['points']) != int(s['targets']) for s in scans):
            raise ValueError(f'incomplete run: {path.stem}')
        def times(key):
            values = sorted(float(s[key]) for s in warm)
            return f'{values[9]}/{values[18]}'
        first = scans[0]
        boxes, points = labels[path.stem], warm[-1]['points']
        n = len(match(boxes, points))
        window = json.loads((corpus / f'{path.stem}.json').read_text())['windows'][-1]
        same_size = window['frame'][1] == [float(warm[-1][k]) for k in ('width', 'height')]
        if same_size:
            remaining.remove(path.stem)
            matched += n
            targets += len(points)
            expected += len(boxes)
        scores = [n, len(boxes), percent(n, len(boxes)), percent(n, len(points))] if same_size else ['resized', '—', '—', '—']
        print(path.stem, path.with_suffix('.state').read_text().strip(),
              f"{first['total']}/{first['targets']}/{first['stop']}", len(scans)-21,
              sum(s['stop'] != 'complete' or s['lacksPage'] == 'true' for s in warm),
              len(points), *scores, warm[0]['total'],
              *(times(k) for k in 'total window covers page reads extra walk'.split()))
    if remaining:
        print('Overall unavailable, missing or resized:', ', '.join(sorted(remaining)))
    else:
        print(f'Overall recall {matched}/{expected} ({percent(matched, expected)}%), '
              f'precision {matched}/{targets} ({percent(matched, targets)}%)')


def test(path):
    windows = {}
    for line in path.read_text().splitlines():
        x, y = line.split()
        if x == 'window':
            points = windows[y] = []
        else:
            points.append((float(x), float(y)))
    expected = json.loads((corpus / 'expected.json').read_text())
    limits = json.loads((corpus.parent / 'AllowedMisses.json').read_text())
    if not windows or windows.keys() != expected.keys() or windows.keys() != limits.keys():
        raise ValueError('corpus, expected regions and limits must name the same windows')
    for name, points in windows.items():
        boxes = expected[name]
        allowed, extras = limits[name]
        hits = match(boxes, points)
        missed = set(range(len(boxes))) - hits - set(allowed)
        if missed or len(points) - len(hits) > extras:
            raise ValueError(f'{name}: new misses {sorted(missed)}, {len(points)-len(hits)} extras (maximum {extras})')
    print(f'Checked {len(windows)} recorded windows')


if __name__ == '__main__':
    if sys.argv[1] == '--test':
        test(Path(sys.argv[2]))
    else:
        report(Path(sys.argv[1]))
