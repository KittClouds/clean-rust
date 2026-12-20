"""Drop two real fixture acknowledgments, never touch the live database."""
from uuid import uuid4
from governed import Governed, REGISTRATION_NAME
from verify import root, invoke, decoded, json

host = root/'fixture-a001/scientist-host.json'
worker = root/'release/orraenix-workspace.exe'
prefix = 'check-' + uuid4().hex

class Lost:
    def __init__(self):
        self.replies = []

    def dispatch(self, method, params):
        assert method == 'tools/call'
        reply = invoke(worker, host, [(params['name'].removeprefix('orraenix_'), params['arguments'])])[0]
        self.replies.append(decoded(reply))
        return reply if len(self.replies)>1 else {'error':{'code':-32000,'message':'lost acknowledgment'}}

def exercise(name, args):
    target = Lost()
    result = decoded(Governed(target).dispatch('tools/call', dict(name=name, arguments=args)))
    original, replay = [item.get('receipt',item) for item in target.replies]
    assert not original['replayed'] and replay['replayed']
    assert original['commit_id'] == replay['commit_id']
    assert target.replies[0]['reference'] == result['reference']
    return result

note = dict(domain='notebook',title='synthetic',local_id=prefix,operation_id=prefix,text='abc',shared=True)
first = exercise('orraenix_document_publish', note)
args = dict(campaign='fixture',attempt=prefix,status='failed',operation_id=prefix+'-lib',
            sources=[dict(local_id=prefix,revision_id=first['reference']['revision_id'])])
second = exercise(REGISTRATION_NAME, args)
assert second['verified'] and len(second['records']) == 2
updated = dict(note, expected_revision=first['reference']['revision_id'],operation_id=prefix+'-2',text='changed')
decoded(invoke(worker,host,[('document_publish',updated)])[0])
from governed import submit
stale = submit(dict(args, operation_id=prefix+'-3'))['arguments']
assert invoke(worker,host,[('document_publish',stale)])[0]['result']['isError']
report = dict(notebook_reconciled=first['receipt'],library_reconciled=second['commit_id'],
              verified=second['verified'],stale_rejected=True,fixture_only=True)
(root/(prefix+'.json')).write_text(json.dumps(report,indent=2))
print(report)
