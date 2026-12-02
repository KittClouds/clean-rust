"""Deterministic whole-token name views for frozen TRAIN text only."""
import hashlib
import random
import re


NAME_SEED = 20261015
POOL_SIZE = 3072
LANE_SIZE = POOL_SIZE // 3
ONSETS = (
    'B', 'C', 'D', 'F', 'G', 'H', 'J', 'K', 'L', 'M', 'N', 'P', 'R', 'S',
    'T', 'V', 'W', 'Z', 'Br', 'Cl', 'Cr', 'Dr', 'Fl', 'Fr', 'Gl', 'Gr',
    'Kl', 'Kr', 'Pl', 'Pr', 'Sh', 'Sk', 'Sl', 'Sm', 'Sn', 'Sp', 'St', 'Tr',
    'Tw', 'Wh', 'Y',
)
VOWELS = ('a', 'e', 'i', 'o', 'u', 'ae', 'ai', 'ea', 'ei', 'ia', 'ie', 'io', 'oa', 'oi', 'oo', 'ou', 'ua', 'ue', 'ui')
CODAS = ('', 'n', 'r', 's', 't', 'm', 'l', 'd', 'k', 'v', 'x', 'z', 'th', 'sh', 'ck', 'rn', 'lm', 'nd', 'ft', 'ch', 'mp', 'll')
RESERVED = {
    'These', 'The', 'For', 'Other', 'Location', 'Activity', 'State', 'None',
    'Active', 'Inactive', 'Open', 'Closed', 'Question', 'Observation',
}


def _syllable(rng, final=False):
    onset = rng.choice(ONSETS)
    vowel = rng.choice(VOWELS)
    coda = rng.choice(CODAS if final else CODAS[:-1])
    return onset + vowel + coda


def make_name_pool(excluded_names, seed=NAME_SEED, pool_size=POOL_SIZE):
    """Create a fixed shuffled name pool disjoint from TRAIN and held renamed DEV names."""
    excluded = {str(x).casefold() for x in excluded_names}
    excluded.update(x.casefold() for x in RESERVED)
    rng = random.Random(seed)
    names, seen = [], set()
    attempts = 0
    while len(names) < pool_size and attempts < pool_size * 200:
        attempts += 1
        if rng.random() < 0.38:
            name = _syllable(rng, final=True)
        else:
            first = _syllable(rng)
            second = _syllable(rng, final=True)
            if first.casefold() == second.casefold():
                continue
            name = first + second[1:]
        name = name[0].upper() + name[1:].lower()
        folded = name.casefold()
        if folded in excluded or folded in seen:
            continue
        if not re.fullmatch(r'[A-Za-z][A-Za-z0-9]*', name):
            continue
        names.append(name)
        seen.add(folded)
    assert len(names) == pool_size, ('could not generate fixed name pool', len(names))
    rng.shuffle(names)
    return names


def mapping_seed(family_id, variant_index, seed=NAME_SEED):
    payload = f'{seed}\x00{family_id}\x00{variant_index}'.encode('utf-8')
    return int.from_bytes(hashlib.sha256(payload).digest()[:8], 'big')


def make_entity_mapping(entity_names, family_id, variant_index, name_pool):
    """Make one bijection for a family; IDs are shuffled independently of alias order."""
    assert variant_index in (1, 2, 3)
    lane_start = (variant_index - 1) * LANE_SIZE
    lane = name_pool[lane_start:lane_start + LANE_SIZE]
    entity_ids = sorted(entity_names, key=lambda x: (len(x), x))
    source_names = [entity_names[eid] for eid in entity_ids]
    assert len(source_names) == len(set(source_names)), (family_id, 'source names not bijective')
    assert len(entity_ids) <= len(lane), (family_id, len(entity_ids), len(lane))
    rng = random.Random(mapping_seed(family_id, variant_index))
    aliases = rng.sample(lane, len(entity_ids))
    rng.shuffle(entity_ids)
    mapping = {entity_id: alias for entity_id, alias in zip(entity_ids, aliases)}
    assert len(set(mapping.values())) == len(mapping)
    return mapping


def text_mapping(entity_names, id_mapping):
    assert set(id_mapping) == set(entity_names)
    out = {entity_names[entity_id]: id_mapping[entity_id] for entity_id in entity_names}
    assert len(out) == len(entity_names) and len(set(out.values())) == len(out)
    return out


def replace_names(text, mapping):
    """Simultaneously replace whole entity tokens, preserving all other bytes."""
    if not mapping:
        return text
    names = sorted(mapping, key=lambda x: (-len(x), x))
    pattern = re.compile(r'(?<![A-Za-z0-9])(?:' + '|'.join(re.escape(x) for x in names) + r')(?![A-Za-z0-9])')
    return pattern.sub(lambda match: mapping[match.group(0)], text)


def inverse_mapping(mapping):
    inv = {value: key for key, value in mapping.items()}
    assert len(inv) == len(mapping)
    return inv


def replace_view(text, mapping, inverse=False):
    return replace_names(text, inverse_mapping(mapping) if inverse else mapping)
