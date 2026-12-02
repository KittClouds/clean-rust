"""Static inspection only; no remote imports, tensors or model execution."""
import ast
import hashlib
import json
from pathlib import Path

OUT = Path('C:/phoenix-target-overgraph/ultrabert-inspection-20261014-v01')

def parameter_counts(c):
    h, v, n, i = (c[k] for k in ['hidden_size', 'vocab_size',
                               'num_hidden_layers', 'intermediate_size'])
    q, kv = c['num_attention_heads'] * c['head_dim'], c['num_key_value_heads'] * c['head_dim']
    assert not c['attention_bias'] and not c['mlp_bias'] and not c['tie_word_embeddings']
    encoder = v*h + n*(2*h*q + 2*h*kv + 3*h*i + 2*h) + h
    head = 2*h*c['prediction_head_size'] + v*h
    return encoder, head

def main():
    inspection = json.loads((OUT / 'RELEASE-INSPECTION.json').read_text())
    records = []
    forbidden = {'eval', 'exec', 'open', 'compile', '__import__', 'subprocess',
                 'requests', 'urllib', 'socket', 'os.system', 'os.popen'}
    for release in inspection['repos']:
        folder = OUT / release['repo_id'].split('/')[1]
        imports, flagged = [], []
        for name, expected in release['files'].items():
            raw = (folder / name).read_bytes()
            assert hashlib.sha256(raw).hexdigest() == expected
            if not name.endswith('.py'):
                continue
            tree = ast.parse(raw, filename=name)
            for node in ast.walk(tree):
                if isinstance(node, ast.Import):
                    imports.extend(x.name for x in node.names)
                elif isinstance(node, ast.ImportFrom):
                    imports.append(node.module)
                elif isinstance(node, ast.Call):
                    function = ast.unparse(node.func)
                    if function in forbidden or any(function.startswith(x + '.') for x in forbidden):
                        flagged.append({'file': name, 'line': node.lineno, 'call': function})
        assert not flagged, flagged
        encoder, head = parameter_counts(release['config'])
        is_mlm = release['config']['architectures'] == ['UltrabertForMaskedLM']
        checkpoint = encoder + head if is_mlm else encoder
        assert checkpoint == release['hub_tensor_counts']['total']
        records.append({'repo_id': release['repo_id'], 'revision': release['revision'],
                        'encoder_parameters_from_config_and_reviewed_source': encoder,
                        'MLM_head_parameters': head if is_mlm else 0,
                        'checkpoint_parameters': checkpoint, 'imports': sorted(set(imports)),
                        'direct_suspicious_calls': flagged})
    receipt = {'status': 'STATIC_SOURCE_AND_COUNTS_REVIEWED_NOT_RUNTIME_QUALIFIED',
               'models': records, 'weights_downloaded': False, 'remote_code_executed': False,
               'attention_findings': {
                   'bidirectional': 'UltrabertAttention.is_causal=False',
                   'windows': 'two 128-per-side local layers followed by one global layer',
                   'sdpa_masks': 'two dense B x 1 x N x N mask values retained; quadratic allocation',
                   'long_context': '32768 supported by card, not a tested local memory/runtime result',
                   'kernel_decorators': 'Transformers Hub-kernel decorators present; keep use_kernels=False and audit enabled backend dependency closure before contact'},
               'load_checks_required': ['zero missing encoder weights', 'zero mismatched encoder weights',
                   'right-padding batch/unbatched parity', 'padding-excluded pooling',
                   'final output norm and captured hidden-state semantics', 'no auxiliary Hub kernel fetch']}
    with (OUT / 'STATIC-REVIEW.json').open('x', encoding='utf-8') as f:
        json.dump(receipt, f, indent=2)
    print(json.dumps({'status': receipt['status'], 'counts': records}, indent=2))

if __name__ == '__main__':
    main()
