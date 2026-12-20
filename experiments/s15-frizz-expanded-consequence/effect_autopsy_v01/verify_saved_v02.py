"""Exact canonical-payload replay, including fact-key tuples stored as JSON arrays."""
import time
from core import *
from collect import guard
from analyze import compute


def main():
    start=time.perf_counter();guard()
    samples=list(rows());calibration=read(OUT/'CALIBRATION.json')
    actual=compute(samples,calibration,read(OUT/'SELECTION.json'))
    expected=read(OUT/'RESULTS.json')
    if digest(actual)!=digest(expected):raise ValueError('exact canonical saved-metric replay mismatch')
    receipt(OUT/'ANALYSIS-REPLAY.json',{'status':'PASS','fresh_process':True,
            'all_saved_roots':len(samples),'results_sha256':sha(OUT/'RESULTS.json'),
            'contract_sha256':sha(OUT/'CONTRACT.json'),
            'canonical_payload_sha256':digest(actual),'verifier_sha256':sha(__file__),
            'reason_for_v02':'Fact-key tuples serialize as JSON arrays; normalize serialization only, with no numeric tolerance',
            'seconds':time.perf_counter()-start})
    print('EXACT CANONICAL ANALYSIS REPLAY PASS',flush=True)


if __name__=='__main__':main()
