"""Create-only qualification custody, one committed inference and one replay."""
from common import *
from evaluate import frozen,infer

def commit(inp,root):
    frozen();ins=list(lines(inp));outs=list(lines(root/'RESULTS.jsonl'))
    ids=[r['case_id'] for r in ins]
    assert len(ids)==224 and len(set(ids))==224
    assert [r['case_id'] for r in outs]==ids
    write(PACKAGE/'PREDICTION-COMMIT.json',dict(identity=PACKAGE.name,cases=224,
        selected_build_sha256=sha(PACKAGE/'SELECTED-BUILD.json'),inputs_path=str(inp),inputs_sha256=sha(inp),
        prediction_path=str(root/'RESULTS.jsonl'),predictions_sha256=sha(root/'RESULTS.jsonl'),
        baseline_prediction_path=str(PACKAGE/'chief-v05-v01/RESULTS.jsonl'),
        baseline_predictions_sha256=sha(PACKAGE/'chief-v05-v01/RESULTS.jsonl'),
        references_contact=False,exact_case_ids=ids,qualification_inferences=1,
        caveat='Procedural shared-user isolation; thread-history metadata exposure disclosed to Chief. No released reference contact at commitment.'))
    print(read(PACKAGE/'PREDICTION-COMMIT.json'),flush=True)

def replay(inp):
    frozen();commitment=read(PACKAGE/'PREDICTION-COMMIT.json')
    assert sha(inp)==commitment['inputs_sha256']
    root=PACKAGE/'chief-integrity-replay-v01';infer(inp,root)
    equal=sha(root/'RESULTS.jsonl')==commitment['predictions_sha256']
    write(PACKAGE/'INTEGRITY-REPLAY.json',dict(status='PASS' if equal else 'FAIL',fresh_process=True,
        integrity_only=True,replay_count=1,selected_build_sha256=sha(PACKAGE/'SELECTED-BUILD.json'),
        inputs_sha256=sha(inp),original_predictions_sha256=commitment['predictions_sha256'],
        replay_predictions_sha256=sha(root/'RESULTS.jsonl'),no_repairs_or_selection=True))
    assert equal,'PREDICTION_REPLAY_MISMATCH'
    print(read(PACKAGE/'INTEGRITY-REPLAY.json'),flush=True)

if __name__=='__main__':
    if sys.argv[1]=='commit':commit(Path(sys.argv[2]),PACKAGE/'chief-audit-v01')
    else:replay(Path(sys.argv[2]))
