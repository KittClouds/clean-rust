"""Post-hoc surface-only assertion-status control for SSA-D02 v04.

This reads only the already-opened development-v04 split and the sealed D02-v04
development outputs. It does not load a model, contact a fresh population, or
modify the original D02 run. The new result is explicitly exploratory.
"""
from __future__ import annotations

import hashlib
import json
import re
import sys
from pathlib import Path

import torch

from common import lines, sha, write
from diagnostic_d02 import (
    PACKAGE, encode_labels, hashed_surface, metric_classification, ridge_scores,
    status_label,
)

SOURCE = PACKAGE / 'development-v04'
PRIOR = Path('C:/phoenix-target-overgraph/ssa-d02-weighing-proposition-20261018-v04')
OUT = Path('C:/phoenix-target-overgraph/ssa-d02-weighing-proposition-review-20261018-v02')


def anonymized_full_text(row: dict) -> str:
    text = row['text']
    entities = sorted(row.get('entities', []), key=lambda e: -max(
        [len(e['name']), *(len(a) for a in e.get('aliases', []))]))
    for entity in entities:
        for surface in sorted((entity['name'], *entity.get('aliases', [])),
                              key=len, reverse=True):
            text = re.sub(r'(?<!\w)' + re.escape(surface) + r'(?!\w)',
                          '<' + entity['type'].upper() + '>', text, flags=re.I)
    return re.sub(r'\s+', ' ', text.lower())


def hash_check() -> dict:
    final = json.loads((PRIOR / 'FINAL-RECEIPT.json').read_text(encoding='utf-8'))
    for name, expected in final['output_hashes'].items():
        if sha(PRIOR / name) != expected:
            raise ValueError('PRIOR_OUTPUT_HASH_MISMATCH:' + name)
    source = json.loads((PRIOR / 'SOURCE-RECEIPTS.json').read_text(encoding='utf-8'))
    for name, expected in final['source_hashes']['corpus'].items():
        if sha(SOURCE / name) != expected:
            raise ValueError('CORPUS_SOURCE_HASH_MISMATCH:' + name)
    if sha(source['feature_cache']['path']) != source['feature_cache']['sha256']:
        raise ValueError('FEATURE_CACHE_HASH_MISMATCH')
    for arm, item in source['frozen_heads'].items():
        if sha(item['path']) != item['sha256']:
            raise ValueError('FROZEN_HEAD_HASH_MISMATCH:' + arm)
    ruling = json.loads((PRIOR / 'SOURCE-RECEIPTS.json').read_text(encoding='utf-8'))[
        'comparison_ruling']
    if sha(ruling['path']) != ruling['sha256']:
        raise ValueError('COMPARISON_RULING_HASH_MISMATCH')
    return dict(analysis_script_path=str(Path(__file__).resolve()),
                analysis_script_sha256=sha(__file__),
                comparison_ruling_sha256=ruling['sha256'],
                prior_final_receipt_sha256=sha(PRIOR / 'FINAL-RECEIPT.json'),
                prior_synthetic_sha256=sha(PRIOR / 'SYNTHETIC-COUNTERFACTUAL.json'),
                prior_probe_sha256=sha(PRIOR / 'PROBE-RESULTS.json'),
                corpus_manifest_sha256=source['corpus_manifest_sha256'],
                feature_cache_sha256=source['feature_cache']['sha256'],
                frozen_head_hashes={arm: item['sha256'] for arm, item in source['frozen_heads'].items()})


def score(train: list[dict], test: list[dict], labels: list[str]) -> dict:
    tx = torch.stack([hashed_surface(row['text']) for row in train])
    ty = encode_labels([row['status'] for row in train], labels)
    vx = torch.stack([hashed_surface(row['text']) for row in test])
    pred = [labels[i] for i in ridge_scores(tx, ty, vx).argmax(-1).tolist()]
    return metric_classification([row['status'] for row in test], pred, labels)


def main() -> None:
    if OUT.exists():
        raise FileExistsError('OUTPUT_ROOT_ALREADY_EXISTS:' + str(OUT))
    inputs = list(lines(SOURCE / 'INPUTS.jsonl'))
    refs = {row['input_id']: row for row in lines(SOURCE / 'REFERENCES.jsonl')}
    split = json.loads((SOURCE / 'SPLIT.json').read_text(encoding='utf-8-sig'))
    rows = [dict(id=row['id'], family=row['family'], part=split[row['id']],
                 status=status_label(refs[row['id']]), text=anonymized_full_text(row))
            for row in inputs]
    fit = [row for row in rows if row['part'] == 'TRAIN_FIT']
    val = [row for row in rows if row['part'] == 'TRAIN_VAL']
    labels = sorted({row['status'] for row in fit})
    family_val = score(fit, val, labels)

    # One exact anonymized text form per status, selected by hash, not accuracy.
    holdout = {label: min({row['text'] for row in rows if row['status'] == label},
                          key=lambda text: hashlib.sha256(
                              (label + '\0' + text).encode('utf-8')).hexdigest())
               for label in labels}
    template_fit = [row for row in fit if row['text'] != holdout[row['status']]]
    template_val = [row for row in val if row['text'] == holdout[row['status']]]
    template_score = score(template_fit, template_val, labels) if template_val else None

    synthetic = json.loads((PRIOR / 'SYNTHETIC-COUNTERFACTUAL.json').read_text(
        encoding='utf-8'))['panel']
    names = json.loads((PRIOR / 'SOURCE-RECEIPTS.json').read_text(
        encoding='utf-8'))['names']['synthetic_name_pairs']
    substitutions = [(re.compile(r'(?<!\w)' + re.escape(name) + r'(?!\w)', re.I), '<AGENT>')
                     for pair in names for name in pair]
    synthetic_rows = []
    for item in synthetic:
        text = item['text']
        for pattern, replacement in sorted(substitutions, key=lambda pair: -len(pair[0].pattern)):
            text = pattern.sub(replacement, text)
        text = re.sub(r'(?<!\w)him(?!\w)', '<AGENT>', text, flags=re.I)
        synthetic_rows.append(dict(id=item['id'], status=item['target_status'],
                                   text=re.sub(r'\s+', ' ', text.lower())))
    synthetic_score = score(fit, synthetic_rows, labels)

    prior_synthetic = json.loads((PRIOR / 'SYNTHETIC-COUNTERFACTUAL.json').read_text(
        encoding='utf-8'))['summary']
    source_hashes = hash_check()
    OUT.mkdir(parents=True, exist_ok=False)
    write(OUT / 'STARTED.json', dict(status='POSTHOC_DEVELOPMENT_SUPPLEMENT',
        purpose='Add a matched surface-only assertion-status control missing from D02-v04.',
        source='already-opened development-v04 plus the 64 existing synthetic rows; no new inference.'))
    result = dict(status='PASS_POSTHOC_DEVELOPMENT_ONLY',
        procedure=dict(feature='same signed hashed 1-3gram surface features as D02 relation control',
            width=4096, entity_names_anonymized=True, alpha=1.0,
            fit='existing TRAIN_FIT only',
            template_holdout='one exact anonymized text per status, SHA256-selected before scoring',
            no_metric_or_threshold_selection=True),
        metrics=dict(train_val_family_disjoint=family_val,
            train_val_template_heldout=template_score,
            novel_name_synthetic=synthetic_score,
            frozen_raw_status_probe_synthetic=prior_synthetic['raw_status_probe']),
        supports=dict(train_fit=len(fit), train_val=len(val),
            template_heldout=len(template_val), novel_name_synthetic=len(synthetic_rows)),
        source_hashes=source_hashes,
        limitations=['Post-hoc control, not in the frozen D02-v04 protocol.',
            'The synthetic panel has four designed constructions replicated over 16 name pairs.',
            'Synthetic alias him->Kavi remains explicitly supplied by its registry.',
            'Surface TRAIN_VAL score shares templates; template-heldout support is small.'])
    write(OUT / 'RESULTS.json', result)
    write(OUT / 'RECEIPT.json', dict(status='PASS_POSTHOC_DEVELOPMENT_ONLY',
        source_hashes=source_hashes,
        output_hashes={'STARTED.json': sha(OUT / 'STARTED.json'),
                       'RESULTS.json': sha(OUT / 'RESULTS.json')},
        runtime=dict(python=sys.version.split()[0], torch=torch.__version__),
        GPU_used=False, model_inference=False, SSA_heads_updated=False,
        protected_or_fresh_evaluation_contact=False))
    print(json.dumps(dict(path=str(OUT), metrics=result['metrics']),
                     ensure_ascii=False, sort_keys=True))


if __name__ == '__main__':
    main()
