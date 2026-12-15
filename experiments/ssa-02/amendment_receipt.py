"""Create-only amendment submission receipt, no model or challenge readers."""
import subprocess
import sys
from common import PACKAGE, SOURCE, read, sha, write


def run():
    test = subprocess.run([sys.executable, '-B', '-m', 'unittest', 'discover', '-s', str(SOURCE), '-p', 'test_*.py', '-v'],
                          capture_output=True, text=True)
    assert test.returncode == 0, test.stderr
    regression = read(PACKAGE / 'typed-regression-v01/REGRESSION.json')
    assert regression['status'] == 'PASS' and regression['views'] == 71680
    files = ('GRAPH-v0.2-AMENDMENT-2.md', 'graph_v03.py', 'graph_v02.py', 'graph.py',
             'registry_v02.py', 'score_v03.py', 'score_v02.py', 'score.py', 'pairs_v03.py',
             'test_canonical_v03.py', 'test_time_projection.py', 'dag_readout.py', 'test_dag_readout.py')
    write(PACKAGE / 'amendment-2-v01/RECEIPT.json', dict(status='SUBMITTED_FOR_REVIEW_NOT_FIT_AUTHORIZATION',
        files={name: dict(path=str(SOURCE / name), sha256=sha(SOURCE / name)) for name in files},
        tests_stdout=test.stdout, tests_stderr=test.stderr, tests_returncode=test.returncode,
        typed_regression_receipt_sha256=sha(PACKAGE / 'typed-regression-v01/REGRESSION.json'),
        development_v01_manifest_sha256=sha(PACKAGE / 'development-v01/MANIFEST.json'),
        model_fits=0, backbone_inference_calls=0, GPU_used=False, qualification_input_contact=False,
        qualification_reference_contact=False, SSA01_qualification_recontact=False, execution_authorized=False))
    print('AMENDMENT_2_SUBMITTED', flush=True)


if __name__ == '__main__': run()
