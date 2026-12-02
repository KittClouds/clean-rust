"""V03 final typed wrapper regression, per-lane receipts and immutable ancestry."""
from common import *
from engine_io import run,validate

def run_all(destination):
    root=PACKAGE/destination;root.mkdir();before=verify_seals();items=[]
    for split in ('TRAIN','DEV','TRANSFER'):
        for lane in ('planning','policy_tools','household','graph','api_binding','sokoban','sudoku'):
            d=root/split/lane;d.mkdir(parents=True);inp=BANK/'corpus'/split/lane/'inputs.jsonl';out=d/'outputs.jsonl'
            receipt=run([sys.executable,SOURCE/'wrapper.py','typed-batch',inp,out],d/'RUN.json')
            original=V01/'evaluation-v01'/split/lane/'outputs.jsonl';assert sha(out)==sha(original)
            items.append(dict(split=split,lane=lane,views=sum(1 for _ in lines(out)),sha256=sha(out),seconds=receipt['seconds']))
            print('Typed byte-exact',split,lane,flush=True)
    invalid=list(lines(V02/'challenges-final-v01/invalid-typed/validation-inputs.jsonl'));d=root/'invalid-worlds';d.mkdir();got=validate(invalid,d)
    assert got==list(lines(V02/'challenges-final-v01/invalid-typed/validation-outputs.jsonl'))
    after=verify_seals();assert before==after
    write(root/'REGRESSION.json',dict(status='PASS',views=sum(r['views'] for r in items),roots=sum(r['views'] for r in items)//2,
        typed=items,malformed_worlds=len(invalid),preservation=after,transfer_disclosure='Construction-exposed engineering qualification, not pristine confirmation'))

if __name__=='__main__':run_all(sys.argv[1])
