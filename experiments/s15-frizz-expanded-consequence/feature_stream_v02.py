"""Original chunk/family order with interchangeable byte-qualified preparation."""
import random
from common import CACHE, load
from observable_features_v02 import observable_features


def raw_roots(split, epoch=0):
    if split not in ('TRAIN', 'DEV'):
        raise ValueError('TRAIN/DEV only; protected evaluation unavailable')
    paths = sorted((CACHE / split).glob('*.pt'))
    if split == 'TRAIN':
        random.Random(epoch).shuffle(paths)
    count = 0
    for path in paths:
        cached = load(path)
        targets = load(CACHE / (split + '-targets') / path.name)
        groups = [list(range(i, min(i + 2, len(cached)))) for i in range(0, len(cached), 2)]
        if split == 'TRAIN':
            random.Random(epoch + int(path.stem)).shuffle(groups)
        for group in groups:
            if len(group) != 2 or cached[group[0]]['family_id'] != cached[group[1]]['family_id']:
                raise ValueError('family grouping violated')
            available = sum(bool(targets[i]['teachers']['legal_successor_mask'].any()) for i in group)
            for i in group:
                row, target = cached[i], targets[i]
                target['family_available_roots'] = available
                if row['root_id'] != target['root_id']:
                    raise ValueError('training join mismatch')
                yield row, target
                count += 1
    if count != {'TRAIN': 42000, 'DEV': 6900}[split]:
        raise ValueError('population incomplete')


def root_stream(split, vocab, epoch=0):
    for cached, target in raw_roots(split, epoch):
        views = [observable_features(view, saved, vocab)
                 for view, saved in zip(target['public_views'], cached['views'], strict=True)]
        yield views, target
