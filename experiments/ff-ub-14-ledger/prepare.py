"""Generate an independent, family-split diagnostic FIT set and pin inputs."""
from collections import Counter, defaultdict
import copy
import time

from common import *


def jobs():
    return [{'regions': region, 'positive_status': 1, 'negative': False,
             'cell_index': 10000 + 2 * i, 'stratum': 'regular'}
            for region in (1, 2, 3) for i in range(80)]


def build_family(job):
    witness = frozen('generate', UB13).one_world(job)
    source_obs = witness['observation']
    _, wrong_holder, item = witness['query']
    actual = [r['args'][0] for r in source_obs['observed_relations']
              if r['predicate'] == 'HOLDS' and r['args'][1] == item]
    assert len(actual) == 1 and actual[0] != wrong_holder
    family_id = 'UB14LF:' + canonical_sha([NAMESPACE, job])[:32]
    root_id = 'UB14LW:' + canonical_sha([family_id, witness['attempt']])[:32]
    teacher = bank_modules()[1]
    english = frozen('english', BASE)
    compiler = frozen('compiler', UB07)
    selector = frozen('selector', UB09)
    observations = {}
    for contract in ('complete', 'partial'):
        obs = copy.deepcopy(source_obs)
        slots = set(map(tuple, obs['complete_slots']))
        slots.discard(('location', item))
        if contract == 'complete':
            slots.add(('location', item))
        obs['complete_slots'] = [list(slot) for slot in sorted(slots)]
        observations[contract] = obs
    assert observations['complete']['observed_relations'] == observations['partial']['observed_relations']
    assert (set(map(tuple, observations['complete']['complete_slots'])) ^
            set(map(tuple, observations['partial']['complete_slots']))) == {('location', item)}
    raw = []
    for style, variant in (('direct', 'base'), ('paraphrase', 'paraphrase')):
        for kind in ('unlisted_holder', 'positive_fact_control'):
            holder = wrong_holder if kind == 'unlisted_holder' else actual[0]
            query = ('HOLDS', holder, item)
            pair = []
            for contract in ('complete', 'partial'):
                obs = observations[contract]
                rendered = english.render(obs, query, False, root_id, variant)
                label = ('SATISFIED', 'VIOLATED', 'UNKNOWN').index(
                    teacher.observable_clause(query, False, obs))
                expected = (1 if contract == 'complete' else 2) if kind == 'unlisted_holder' else 0
                assert label == expected
                row = {**rendered, 'case_id': f'{root_id}:{style}:{kind}:{contract}',
                       'pair_id': f'{root_id}:{style}:{kind}', 'root_id': root_id,
                       'family_id': family_id, 'regions': job['regions'], 'style': style,
                       'kind': kind, 'contract': contract, 'label': label,
                       'query': list(query)}
                raw.append(row)
                pair.append(row)
            a, b = pair
            assert a['question'] == b['question']
            _, fa, _ = selector._layout(a['observation_text'])
            _, fb, _ = selector._layout(b['observation_text'])
            assert [x['text'] for x in fa] == [x['text'] for x in fb]
            _, _, ca = selector._layout(a['observation_text'])
            _, _, cb = selector._layout(b['observation_text'])
            assert [x['text'] for x in ca[1:]] == [x['text'] for x in cb[1:]]
            pa = public_clause().public_observation(a['observation_text'])
            pb = public_clause().public_observation(b['observation_text'])
            assert pa['positive_holds'] == pb['positive_holds']
            compiled = compiler.compile_question(a['question'])
            display_item = compiled['object_or_state']
            assert pa['complete_items'] - pb['complete_items'] == {display_item}
            assert not pb['complete_items'] - pa['complete_items']
            assert public_clause().hols_truth(pa, compiled['subject'], display_item) == a['label']
            assert public_clause().hols_truth(pb, compiled['subject'], display_item) == b['label']
    witness_record = {'family_id': family_id, 'root_id': root_id, 'job': job,
                      'attempt': witness['attempt'], 'components': witness['components'],
                      'wrong_holder': wrong_holder, 'observed_holder': actual[0],
                      'item': item, 'synthetic_only': True}
    return witness_record, raw


def normalize_row(row):
    normalizer = frozen('normalize', UB12)
    normalized = normalizer.normalize(row['observation_text'], row['question'])
    normalized['selection_trace'] = paired_control_trace(
        normalized['observation_text'], normalized['canonical_question'],
        normalized['selection_trace'])
    return {**normalized, **{k: row[k] for k in (
        'case_id', 'pair_id', 'root_id', 'family_id', 'regions', 'style',
        'kind', 'contract', 'label')},
        'completeness_bit': 1 if row['contract'] == 'complete' else 0}


def paired_control_trace(observation_text, canonical_question, selection_trace):
    """Choose a public noncandidate fact without consulting inventory or labels."""
    selector = frozen('selector', UB09)
    _style, facts, _closure = selector._layout(observation_text)
    candidate_ids = {int(span['fact_local_index'])
                     for span in selection_trace['candidate_fact_spans']}
    count = int(selection_trace['candidate_fact_count'])
    unrelated = [(i, fact) for i, fact in enumerate(facts) if i not in candidate_ids]
    assert len(candidate_ids) == count and len(unrelated) >= count
    query = canonical_question.encode('utf-8')
    ranked = sorted(unrelated, key=lambda entry: hashlib.sha256(
        query + b'\x00' + entry[1]['text'].encode('utf-8') + b'\x00' +
        str(entry[1]['sentence_index']).encode('ascii')).digest())
    control = [{**fact, 'fact_local_index': local_index}
               for local_index, fact in ranked[:count]]
    trace = dict(selection_trace)
    trace['paired_control_fact_spans'] = control
    trace['paired_control_selector'] = (
        'SHA256(canonical_question NUL exact_noncandidate_fact_sentence NUL sentence_index); '
        'one span per candidate fact; independent of completeness inventory and labels')
    return trace


def family_splits(worlds):
    result = {}
    for region in (1, 2, 3):
        selected = sorted((w for w in worlds if w['job']['regions'] == region),
                          key=lambda w: canonical_sha([SEED, w['family_id']]))
        assert len(selected) == 40
        for i, world in enumerate(selected):
            result[world['family_id']] = 'TRAIN' if i < 24 else ('DEV' if i < 32 else 'HOLDOUT')
    assert Counter(result.values()) == {'TRAIN': 72, 'DEV': 24, 'HOLDOUT': 24}
    return result


def prior_input_texts():
    values = defaultdict(set)
    for root, filename in ((UB11, 'CASES.jsonl'), (UB12, 'CASES.jsonl')):
        for row in rows(root / filename):
            text = row.get('text')
            if text:
                values[root.name].add(text)
    for row in rows(UB13 / 'CASE-INPUTS.jsonl'):
        if row.get('arm') == 'UB12':
            values[UB13.name].add(row['text'])
    normalizer = frozen('normalize', UB12)
    for row in rows(UB09 / 'CASES-v02.jsonl'):
        normalized = normalizer.normalize(row['observation_text'], row['question'])
        values[UB09.name].add(normalized['text'])
    return values


def prepare_external_panel():
    assert sha(PANEL / 'RUN-MANIFEST.json') == PANEL_RUN_SHA256
    manifest = read(PANEL / 'RUN-MANIFEST.json')
    assert manifest['status'] == 'COMPLETE_AND_REPLAYED'
    assert manifest['identity'] == 'FF-UB-14A-COMPLETENESS-SWITCH'
    freeze_path = PANEL / 'PANEL-FREEZE.json'
    freeze = read(freeze_path)
    assert freeze['status'] == 'PANEL_AND_PLAN_FROZEN_BEFORE_INFERENCE'
    for name, digest in freeze['panel_sha256'].items():
        assert sha(PANEL / name) == digest, ('frozen panel input', name)
        assert manifest['files'].get(name) == digest, ('panel input missing from seal', name)
    panel_rows = [r for r in rows(PANEL / 'CASE-INPUTS.jsonl') if r['arm'] == 'UB12']
    assert len(panel_rows) == 480
    assert Counter(r['kind'] for r in panel_rows) == {
        'unlisted_holder': 240, 'positive_fact_control': 240}
    assert Counter(r['contract'] for r in panel_rows) == {'complete': 240, 'partial': 240}
    assert {r['family_id'] for r in panel_rows} == {
        w['family_id'] for w in rows(PANEL / 'CONTRACT-FAMILIES.jsonl')}
    for row in panel_rows:
        row['selection_trace'] = paired_control_trace(
            row['observation_text'], row['canonical_question'], row['selection_trace'])
    panel_text_counts = Counter(r['text'] for r in panel_rows)
    panel_duplicates = [{'text_sha256': bytes_sha(text.encode('utf-8')),
                         'rows': count}
                        for text, count in panel_text_counts.items() if count > 1]
    return freeze, panel_rows, panel_duplicates


def main():
    started = time.perf_counter()
    check_plan()
    assert not (OUT / 'DATA-FREEZE.json').exists()
    verify_inputs()
    panel_freeze, panel_rows, panel_duplicates = prepare_external_panel()
    old = prior_input_texts()
    old_all = set().union(*old.values()) if old else set()
    panel_texts = {r['text'] for r in panel_rows}
    accepted_texts, worlds, raw, rejections = set(), [], [], []
    for region in (1, 2, 3):
        accepted = 0
        for job in (j for j in jobs() if j['regions'] == region):
            if accepted == 40:
                break
            world, cases = build_family(job)
            normalized = [normalize_row(row) for row in cases]
            texts = [row['text'] for row in normalized]
            collisions = []
            for text in texts:
                digest = bytes_sha(text.encode('utf-8'))
                if text in accepted_texts:
                    collisions.append({'source': 'earlier_fit_candidate', 'text_sha256': digest})
                if text in old_all:
                    collisions.extend({'source': source, 'text_sha256': digest}
                                      for source, prior in old.items() if text in prior)
                if text in panel_texts:
                    collisions.append({'source': 'parent_panel_ub12_input', 'text_sha256': digest})
            if len(set(texts)) != len(texts):
                collisions.append({'source': 'within_candidate_family_duplicate_text',
                                   'text_sha256': None})
            if collisions:
                rejections.append({'candidate_family_id': world['family_id'],
                                   'candidate_root_id': world['root_id'],
                                   'job': job, 'rejection_type': 'INPUT_TEXT_COLLISION_ONLY',
                                   'collisions': collisions})
                continue
            worlds.append(world)
            raw.extend(cases)
            accepted_texts.update(texts)
            accepted += 1
        assert accepted == 40, ('input-only candidate budget exhausted', region, accepted)
    split_by_family = family_splits(worlds)
    inputs = [normalize_row(row) for row in raw]
    for row in inputs:
        row['split'] = split_by_family[row['family_id']]
    assert len(worlds) == 120 and len(raw) == len(inputs) == 960
    assert Counter(w['job']['regions'] for w in worlds) == {1: 40, 2: 40, 3: 40}
    assert Counter(r['split'] for r in inputs) == {'TRAIN': 576, 'DEV': 192, 'HOLDOUT': 192}
    grouped = defaultdict(list)
    for row in inputs:
        grouped[(row['split'], row['pair_id'])].append(row)
    assert len(grouped) == 480 and all(len(v) == 2 for v in grouped.values())
    for pair in grouped.values():
        pair.sort(key=lambda x: x['contract'])
        assert pair[0]['text'] != pair[1]['text']
        assert pair[0]['canonical_question'] == pair[1]['canonical_question']
        assert pair[0]['mapping'] == pair[1]['mapping']
        for selector_key in ('candidate_fact_spans', 'paired_control_fact_spans'):
            left = [span['text'] for span in pair[0]['selection_trace'][selector_key]]
            right = [span['text'] for span in pair[1]['selection_trace'][selector_key]]
            assert left == right, (pair[0]['pair_id'], selector_key)

    text_to_splits = defaultdict(set)
    for row in inputs:
        text_to_splits[row['text']].add(row['split'])
    internal_overlaps = [{'text_sha256': bytes_sha(text.encode('utf-8')),
                          'splits': sorted(splits)}
                         for text, splits in text_to_splits.items() if len(splits) > 1]
    within_split_duplicates = [{'split': split, 'text_sha256': digest, 'rows': count}
                               for split in ('TRAIN', 'DEV', 'HOLDOUT')
                               for digest, count in Counter(
                                   bytes_sha(r['text'].encode('utf-8')) for r in inputs
                                   if r['split'] == split).items() if count > 1]
    prior_overlaps = [{'case_id': r['case_id'], 'prior_source': source,
                       'text_sha256': bytes_sha(r['text'].encode('utf-8'))}
                      for r in inputs for source, texts in old.items() if r['text'] in texts]
    panel_prior_overlaps = [{'case_id': r['case_id'], 'prior_source': source,
                             'text_sha256': bytes_sha(r['text'].encode('utf-8'))}
                            for r in panel_rows for source, texts in old.items()
                            if r['text'] in texts]
    panel_overlaps = [{'case_id': r['case_id'], 'text_sha256': bytes_sha(r['text'].encode('utf-8'))}
                      for r in inputs if r['text'] in panel_texts]
    assert not internal_overlaps and not within_split_duplicates
    assert not prior_overlaps and not panel_overlaps
    fit_ids = {w['family_id'] for w in worlds}
    eval_ids = {r['family_id'] for r in panel_rows}
    assert not fit_ids & eval_ids
    assert not {w['root_id'] for w in worlds} & {r['root_id'] for r in panel_rows}
    unique, unique_index = [], {}
    for row in inputs:
        text = row['text']
        if text not in unique_index:
            unique_index[text] = len(unique)
            unique.append({'unique_index': len(unique), 'text': text,
                           'observation_text': row['observation_text'],
                           'canonical_question': row['canonical_question'],
                           'selection_trace': row['selection_trace'],
                           'text_sha256': bytes_sha(text.encode('utf-8'))})
        row['unique_index'] = unique_index[text]
    for row in panel_rows:
        row['external_split'] = 'PARENT_PANEL'
        row['parent_cache_unique_index'] = row.get('unique_index')
        text = row['text']
        if text not in unique_index:
            unique_index[text] = len(unique)
            unique.append({'unique_index': len(unique), 'text': text,
                           'observation_text': row['observation_text'],
                           'canonical_question': row['canonical_question'],
                           'selection_trace': row['selection_trace'],
                           'text_sha256': bytes_sha(text.encode('utf-8'))})
        row['unique_index'] = unique_index[text]
    panel_path = OUT / 'PANEL-EVAL-INPUTS.jsonl'
    jsonl(OUT / 'FIT-FAMILIES.jsonl', worlds)
    jsonl(OUT / 'PUBLIC-CASES.jsonl', raw)
    jsonl(OUT / 'CASE-INPUTS.jsonl', inputs)
    jsonl(OUT / 'UNIQUE-TEXTS.jsonl', unique)
    jsonl(panel_path, panel_rows)
    jsonl(OUT / 'INPUT-REJECTIONS.jsonl', rejections)
    write(OUT / 'OVERLAP-AUDIT.json', {
        'fit_vs_prior_exact_normalized_text_overlaps': prior_overlaps,
        'fit_vs_parent_panel_exact_normalized_text_overlaps': panel_overlaps,
        'parent_panel_vs_prior_exact_normalized_text_overlaps': panel_prior_overlaps,
        'fit_exact_normalized_text_overlap_across_splits': internal_overlaps,
        'fit_duplicate_exact_text_rows_within_split': within_split_duplicates,
        'parent_panel_duplicate_exact_texts': panel_duplicates,
        'input_only_candidate_rejections': rejections,
        'fit_family_id_overlaps_with_parent_panel': sorted(fit_ids & eval_ids),
        'fit_root_id_overlaps_with_parent_panel': sorted(
            {w['root_id'] for w in worlds} & {r['root_id'] for r in panel_rows}),
        'fit_unique_texts': len(unique), 'parent_panel_ub12_rows': len(panel_rows),
        'parent_panel_family_count': len(eval_ids),
        'prior_sources_compared_input_only': list(old),
        'parent_panel_freeze_sha256': sha(PANEL / 'PANEL-FREEZE.json'),
        'parent_panel_run_manifest_sha256': sha(PANEL / 'RUN-MANIFEST.json'),
        'parent_panel_file_sha256': {k: v for k, v in panel_freeze['panel_sha256'].items()},
        'protected_evaluation_opened': False})
    write(OUT / 'PREPARATION.json', {
        'accepted_families': len(worlds), 'accepted_fit_rows': len(inputs),
        'unique_texts_including_panel': len(unique), 'candidate_rejections': len(rejections),
        'seconds': time.perf_counter() - started,
        'fit_panel_exact_text_overlaps': len(panel_overlaps),
        'fit_prior_exact_text_overlaps': len(prior_overlaps),
        'cross_split_exact_text_overlaps': len(internal_overlaps),
        'protected_evaluation_opened': False})
    input_names = ('FIT-FAMILIES.jsonl', 'PUBLIC-CASES.jsonl', 'CASE-INPUTS.jsonl',
                   'UNIQUE-TEXTS.jsonl', 'PANEL-EVAL-INPUTS.jsonl',
                   'INPUT-REJECTIONS.jsonl', 'OVERLAP-AUDIT.json', 'PREPARATION.json')
    write(OUT / 'DATA-FREEZE.json', {
        'identity': 'FF-UB-14-INFORMATION-LEDGER', 'status': 'FIT_AND_EVAL_INPUTS_FROZEN_BEFORE_FEATURES',
        'namespace': NAMESPACE, 'fit_families': 120, 'fit_rows': 960,
        'split_families': {'TRAIN': 72, 'DEV': 24, 'HOLDOUT': 24},
        'split_rows': {'TRAIN': 576, 'DEV': 192, 'HOLDOUT': 192},
        'family_grouped': True, 'styles_are_not_independent_trials': True,
        'external_panel': {'identity': 'parent FF-UB-14 60-family panel',
                           'ub12_rows': len(panel_rows),
                           'freeze_sha256': sha(PANEL / 'PANEL-FREEZE.json'),
                           'freeze_file_sha256': panel_freeze['panel_sha256']},
        'input_sha256': {name: sha(OUT / name) for name in input_names},
        'prior_exact_text_overlaps': len(prior_overlaps),
        'panel_exact_text_overlaps': len(panel_overlaps),
        'parent_panel_prior_exact_text_overlaps': len(panel_prior_overlaps),
        'cross_split_exact_text_overlaps': len(internal_overlaps),
        'within_split_duplicate_text_rows': len(within_split_duplicates),
        'input_only_rejected_candidate_families': len(rejections),
        'fit_eval_family_overlaps': 0,
        'protected_evaluation_opened': False, 'model_features_or_scores_contacted': False})
    print('INPUTS_FROZEN', len(worlds), 'families', len(unique), 'unique FIT texts',
          len(panel_rows), 'external rows', flush=True)


if __name__ == '__main__':
    main()
