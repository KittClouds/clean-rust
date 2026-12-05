"""Prospectively capped, matched frozen-backbone development experiment."""
import argparse
import hashlib
import os
import random
import time
import traceback
from collections import defaultdict
from pathlib import Path
from common import MODEL, PACKAGE, REVISION, SOURCE, jsonl, lines, read, sha, write


def run(corpus_name, destination, approval):
    approval = Path(approval)
    review = read(approval)
    if review.get('training_authorized') is not True:
        raise ValueError('CHIEF_SEMANTIC_CONTRACT_APPROVAL_REQUIRED')
    corpus = PACKAGE / corpus_name
    manifest = read(corpus / 'MANIFEST.json')
    for name, expected in manifest['files'].items():
        assert sha(corpus / name) == expected, name
    root = PACKAGE / destination; root.mkdir(parents=True, exist_ok=False)
    protocol = dict(arms=['R1', 'R2'], seeds=[101, 211], epochs=16, batch_size=1, device='cpu', threads=4,
        head_lr=.001, optimizer='AdamW', weight_decay=.01, gradient_clip=1., backbone_frozen=True,
        adapter_used=False, same_initialization=True, maximum_tokens=192, operator_slots=4,
        selection='fixed epoch16; joint graph fidelity, commitments, coverage on family-disjoint TRAIN-val',
        contrast_weight=.1, contrast_margin=.25, action_supervision=False,
        losses='individually mean-reduced task CE + controlled content invariance/operator sensitivity contrast',
        source_sha256={p.name: sha(p) for p in SOURCE.glob('*.py')},
        corpus_manifest_sha256=sha(corpus / 'MANIFEST.json'), chief_approval_sha256=sha(approval),
        model_revision=REVISION, model_path=str(MODEL), qualification_contact=False)
    write(root / 'PROSPECTIVE-PROTOCOL.json', protocol)
    os.environ.update(HF_HUB_OFFLINE='1', TRANSFORMERS_OFFLINE='1', TOKENIZERS_PARALLELISM='false')
    started = time.perf_counter(); receipt = dict(status='STARTED', arms=[])
    try:
        import torch
        import transformers
        from transformers import AutoModelForMaskedLM, AutoTokenizer
        from readout import Readout, token_record, loss, decode
        from score import case, aggregate
        torch.set_num_threads(4)
        torch.use_deterministic_algorithms(True)
        rows = list(lines(corpus / 'INPUTS.jsonl')); refs = list(lines(corpus / 'REFERENCES.jsonl')); split = read(corpus / 'SPLIT.json')
        assert len(rows) == len(refs) and all(r['id'] == g['input_id'] for r, g in zip(rows, refs))
        fit = [i for i, row in enumerate(rows) if split[row['id']] == 'TRAIN_FIT']
        val = [i for i, row in enumerate(rows) if split[row['id']] == 'TRAIN_VAL']
        assert {rows[i]['family'] for i in fit}.isdisjoint({rows[i]['family'] for i in val})
        tokenizer = AutoTokenizer.from_pretrained(MODEL, local_files_only=True, trust_remote_code=True)
        records = [token_record(tokenizer, row, ref) for row, ref in zip(rows, refs)]
        maximum_tokens = max(len(r['encoded']['input_ids']) for r in records)
        model_hash = sha(MODEL / 'model.safetensors')
        assert model_hash == 'e2365f4805d311697d46c9aa326e50862466dab0b62c94b67c22b61aa779e45d'
        wrapper, info = AutoModelForMaskedLM.from_pretrained(MODEL, local_files_only=True, trust_remote_code=True,
            attn_implementation='eager', dtype=torch.float32, output_loading_info=True)
        assert not info['missing_keys'] and not info['unexpected_keys'] and not info['mismatched_keys'], info
        backbone = wrapper.lfm2.eval().requires_grad_(False)
        features = []; cache_begin = time.perf_counter()
        with torch.no_grad():
            for i, record in enumerate(records):
                encoded = {k: torch.tensor([v]) for k, v in record['encoded'].items()}
                features.append(backbone(**encoded, use_cache=False).last_hidden_state[0].clone())
                if (i+1) % 100 == 0: print('CACHE', i+1, '/', len(records), flush=True)
        cache_seconds = time.perf_counter()-cache_begin
        del wrapper, backbone
        torch.save(features, root / 'FROZEN-FEATURES.pt')
        write(root / 'FEATURE-RECEIPT.json', dict(status='PASS', rows=len(rows), maximum_tokens=maximum_tokens,
            model_sha256=model_hash, model_revision=REVISION, load_info=info, device='cpu', GPU_used=False,
            cache_sha256=sha(root / 'FROZEN-FEATURES.pt'), seconds=cache_seconds,
            feature_bytes=sum(x.numel()*x.element_size() for x in features),
            model_input='text only; registry used by head pointers; no action/world/family metadata'))
        # Contrasts are teacher-side selection only. No family/label is encoded.
        # Same-content siblings differ in outer operators. Different-content
        # siblings are selected only within the authorized fit population.
        groups = defaultdict(list)
        for i in fit:
            if len(refs[i]['roots']) == 1:
                groups[rows[i]['family']].append(i)
        negatives = [i for i in fit if len(refs[i]['roots']) == 1]
        positive = {}; negative = {}
        for i in fit:
            siblings = [j for j in groups[rows[i]['family']] if j != i]
            if not siblings: continue
            positive[i] = siblings[0]
            relation = refs[i]['contents'][0]['relation']
            negative[i] = next(j for j in negatives if refs[j]['contents'][0]['relation'] != relation)
        for seed in protocol['seeds']:
            for arm in protocol['arms']:
                directory = root / f'{arm}-seed-{seed}'; directory.mkdir()
                torch.manual_seed(seed); head = Readout(arm)
                initial = hashlib.sha256(b''.join(p.detach().numpy().tobytes() for p in head.parameters())).hexdigest()
                optimizer = torch.optim.AdamW(head.parameters(), lr=protocol['head_lr'], weight_decay=protocol['weight_decay'])
                journal = []; begin = time.perf_counter(); steps = 0; tokens = 0
                for epoch in range(1, protocol['epochs']+1):
                    order = list(fit); random.Random(seed*100+epoch).shuffle(order); head.train()
                    numerators = defaultdict(float); denominators = defaultdict(int); total_loss = 0.
                    for i in order:
                        optimizer.zero_grad(set_to_none=True)
                        output = head(features[i], records[i]); total, terms, counts = loss(output, records[i])
                        tokens += len(records[i]['offsets'])
                        if i in positive:
                            j, k = positive[i], negative[i]
                            other = head(features[j], records[j]); wrong = head(features[k], records[k])
                            a = output['content_embedding']; b = other['content_embedding']; c = wrong['content_embedding']
                            positive_cos = torch.nn.functional.cosine_similarity(a, b).mean()
                            negative_cos = torch.nn.functional.cosine_similarity(a, c).mean()
                            # Joint operator distributions must change on a
                            # content-preserving assertion-operator contrast.
                            difference = (output['operators'].softmax(-1)-other['operators'].softmax(-1)).abs().mean()
                            contrast = 1-positive_cos + torch.relu(negative_cos-positive_cos+.25) + torch.relu(.05-difference)
                            terms['contrast'] = contrast; counts['contrast'] = 1
                            total = total + protocol['contrast_weight']*contrast
                            tokens += len(records[j]['offsets'])+len(records[k]['offsets'])
                        assert torch.isfinite(total), (arm, seed, epoch, i)
                        total.backward(); torch.nn.utils.clip_grad_norm_(head.parameters(), 1.); optimizer.step()
                        steps += 1; total_loss += float(total.detach())
                        for key, value in terms.items():
                            numerators[key] += float(value.detach())*counts[key]; denominators[key] += counts[key]
                    check = dict(epoch=epoch, steps=steps, tokens=tokens, mean_total_fit_loss=total_loss/len(fit),
                                 individual_losses={k: dict(numerator=numerators[k], denominator=denominators[k],
                                      mean=numerators[k]/denominators[k]) for k in denominators})
                    if epoch % 4 == 0:
                        head.eval()
                        with torch.no_grad():
                            predictions = [decode(head, hidden, record) for hidden, record in zip(features, records)]
                        check['fit'] = aggregate(case(rows[i], refs[i], predictions[i]) for i in fit)
                        check['validation'] = aggregate(case(rows[i], refs[i], predictions[i]) for i in val)
                        print(arm, seed, epoch, 'VAL graph', check['validation']['graph_exact_cases'], '/', len(val),
                              'meaning', check['validation']['meaning_exact_cases'], 'promotions', check['validation']['false_operative_promotions'], flush=True)
                    journal.append(check)
                jsonl(directory / 'JOURNAL.jsonl', journal); jsonl(directory / 'PREDICTIONS.jsonl', predictions)
                torch.save(head.state_dict(), directory / 'HEAD.pt')
                cost = dict(arm=arm, seed=seed, seconds=time.perf_counter()-begin, steps=steps, tokens=tokens,
                            initial_sha256=initial, head_parameters=sum(p.numel() for p in head.parameters()),
                            checkpoint_sha256=sha(directory / 'HEAD.pt'), final_fit=journal[-1]['fit'], final_validation=journal[-1]['validation'],
                            GPU_used=False, backbone_updated=False, action_supervision=False)
                write(directory / 'RECEIPT.json', cost); receipt['arms'].append(cost)
        for seed in protocol['seeds']:
            paired = [r for r in receipt['arms'] if r['seed'] == seed]
            assert len({r['initial_sha256'] for r in paired}) == 1
            assert len({(r['steps'], r['tokens'], r['head_parameters']) for r in paired}) == 1
        receipt.update(status='PASS', runtime=dict(torch=torch.__version__, transformers=transformers.__version__),
                       all_conditions_matched=True, qualification_contact=False, GPU_used=False, execution_authorized=False)
    except Exception as error:
        receipt.update(status='FAIL', error=repr(error), traceback=traceback.format_exc())
    receipt['seconds'] = time.perf_counter()-started
    write(root / 'RECEIPT.json', receipt)
    print('MATCHED', receipt['status'], flush=True)
    if receipt['status'] != 'PASS': raise RuntimeError(receipt['error'])


if __name__ == '__main__':
    parser = argparse.ArgumentParser(); parser.add_argument('corpus'); parser.add_argument('destination'); parser.add_argument('approval')
    args = parser.parse_args(); run(args.corpus, args.destination, args.approval)
