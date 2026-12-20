"""Freeze all executable code, head, pretrained tensors/tokenizer and scorer."""
from common import *
from ancestor import MODULES,preserve
if __name__=='__main__':
    paths=[NLI/'onnx/model.onnx',NLI/'onnx/model.onnx_data',NLI/'tokenizer.json',NLI/'config.json',NLI/'export_metadata.json']
    write(PACKAGE/'SELECTED-BUILD.json',dict(identity=PACKAGE.name,sources={p.name:sha(p) for p in sorted(SOURCE.glob('*.py')) if p.name!='closeout.py'},
        role_head_file='ROLE-HEAD-v02.json',role_head_sha256=sha(PACKAGE/'ROLE-HEAD-v02.json'),models={str(p):sha(p) for p in paths},runtime_sha256=sha(PACKAGE/'RUNTIME.json'),
        binaries={str(p):sha(p) for p in (MODULES['common'].ENGINE,MODULES['common'].VALIDATOR,MODULES['common'].EXTENSION)},
        ancestry=preserve(),backbone_updates=False,training='Two bounded caption readouts; selected v02 has 81 captions, 800 softmax updates, frozen 60 probability features + bias, CPU only',
        model='cross-encoder/nli-deberta-v3-small local ONNX export; exact hashes bind local bytes, upstream revision not attested',
        preprocessing='declared aliases only; token cap256 without truncation; pair batch16; 4 ORT intra-op threads/1 inter-op',
        admission='source role .60/margin .20; proposition entailment .96/margin .35; explicit typed bindings; retained complete source spans; world UNKNOWN scopes require typed unknown claims',
        inference_limit=1,integrity_replay_limit=1,no_post_contact_repairs=True,protected_evaluation_contact=False,
        qualification='Chief independent agent-authored 224-case challenge, procedural isolation and thread-history metadata caveat',
        release_abi=dict(path='C:/phoenix-data/handoffs/frizz-v06-chief-20261009-v01/release-abi-v01/RELEASE-ABI.json',sha256='33fe866b6070321f3b5205f39f8a8fec0570eea79c630c1577221d6465247d18'),
        caveat=dict(path='C:/phoenix-data/handoffs/frizz-v06-chief-20261009-v01/exposure-caveat-v01/PROCEDURAL-EXPOSURE-CAVEAT.json',sha256='86adfcad967b25a84cc8302df5e6ff7b3b82f5bfd1a0cae27f9f1a3ae6e863dd'),
        baseline_amendment_sha256='2b9ea0d95eb6cf0e9916bc09ba925258244c7495bdb6424e4311b8952008b161',
        packaging_only_post_freeze=['README.md','REPORT.md','closeout.py']))
    print(dict(selected_build_sha256=sha(PACKAGE/'SELECTED-BUILD.json')),flush=True)
