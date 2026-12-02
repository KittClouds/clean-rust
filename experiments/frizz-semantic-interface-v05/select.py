"""Prospective build freeze: code and tests, not results-driven audit repairs."""
from common import *
from engine_io import verify_binary

if __name__=='__main__':
    for path in (ENGINE,VALIDATOR,EXTENSION):verify_binary(path)
    ancestry=verify_seals()
    sources={p.name:sha(p) for p in sorted(SOURCE.glob('*.py'))}
    write(PACKAGE/'SELECTED-BUILD.json',dict(identity=PACKAGE.name,sources=sources,engine_sha256=sha(ENGINE),validator_sha256=sha(VALIDATOR),extension_sha256=sha(EXTENSION),
        ancestry=ancestry,qualification_repair_allowed=False,opened_v04_audit='DEVELOPMENT_ONLY',new_model_or_training=False,
        document_contract='orthogonal source status, explicit correction identity, no implicit last wins',packaging_only_after_freeze=['REPORT.md','README.md','closeout.py']))
    print(dict(selected_build_sha256=sha(PACKAGE/'SELECTED-BUILD.json'),sources=len(sources)),flush=True)
