import itertools
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
import hashlib
import gr00_reference as r

BASE='''FIXTURE A
ENTITY Alice
ENTITY Key
ENTITY property
CONCEPT Person
PREDICATE OWNS 1 owner:entity property:entity
PREDICATE property 1
DOMAIN ctx D entity complete Alice Key
DOMAIN ctx Empty entity complete
DOMAIN ctx U entity incomplete Alice Key
PUBLISH
'''
ATOM='(rel OWNS@1 (owner (ref Alice)) (property (ref Key)))'

def rows(s): return [x.split('\t') for x in r.run(s).decode().splitlines()]
def by_op(s): return {x[1]:x[2:] for x in rows(s)}
def ask(q,p,ctx='ctx',g=1,budget=None): return f'ASK {q} {ctx} @{g} '+('' if budget is None else f'budget={budget} ')+p+'\n'
def admit(id,p,pol='positive',ctx='ctx',source='owner:test'): return f'ADMIT {ctx} {id} {pol} {p} {source}\n'
def sha(t): return hashlib.sha256(t.encode()).hexdigest()

class Contract(unittest.TestCase):
    def test_reserved_roles_and_heads(self):
        d=by_op(BASE+admit('r',ATOM)+ask('q',ATOM)+ask('e','(equal (ref property) (ref property))')+ask('p','(rel property@1)')+ask('unsupported','(property (ref Key))')+ask('role','(rel property@1 (property (ref Key)))')+ask('nested','(and true (event blah))')+ask('data','(equal (value str 70726f7065727479) (value str 70726f7065727479))'))
        self.assertEqual(d['q'][:4],['ASK','COMPLETE','SUPPORTED','steps=1']); self.assertEqual(d['e'][2],'SUPPORTED'); self.assertEqual(d['p'][2],'UNKNOWN')
        self.assertEqual(d['unsupported'],['OP_ERROR','UnsupportedInstruction','property']); self.assertEqual(d['role'],['OP_ERROR','InvalidExpression','UNDECLARED_ROLE']);self.assertEqual(d['nested'],['OP_ERROR','UnsupportedInstruction','event']); self.assertEqual(d['data'][2],'SUPPORTED')
    def test_blocks(self):
        second=BASE.replace('FIXTURE A','FIXTURE B')
        d=rows(BASE+admit('r',ATOM)+ask('q',ATOM)+'ENTITY pending\nPUBLISH\nENTITY pending2\n'+second+ask('q',ATOM)+ask('absent','(equal (ref pending2) (ref pending2))')+admit('r',ATOM)+ask('q2',ATOM))
        self.assertEqual([x[4] for x in d if x[1]=='q'],['SUPPORTED','UNKNOWN']);self.assertEqual([x[-1] for x in d if x[1]=='r'],['1','1']);self.assertEqual(next(x[-1] for x in d if x[1]=='absent'),'UNKNOWN_ENTITY')
    def test_format_errors_no_stdout(self):
        for s in ('ENTITY e\n','FIXTURE A\nFIXTURE A\n',BASE+ask('q','true')+'FIXTURE B\nBOGUS\n','FIXTURE A\nPREDICATE P 1 x:event\n','', 'FIXTURE A\nDOMAIN c d event complete\n'):
            with self.subTest(s=s):
                with tempfile.TemporaryDirectory() as td:
                    p=Path(td)/'x';p.write_text(s,encoding='utf8'); proc=subprocess.run([sys.executable,r.__file__,str(p)],capture_output=True)
                    self.assertEqual((proc.returncode,proc.stdout),(2,b'')); self.assertTrue(proc.stderr)
    def test_all_64_algebra_triples(self):
        sts=['UNKNOWN','SUPPORTED','REFUTED','BOTH']; bits=[(0,0),(1,0),(0,1),(1,1)]
        text='FIXTURE Logic\nPREDICATE P 1\nPREDICATE Q 1\nPREDICATE R 1\nPUBLISH\n'; exp={}
        for i,abc in enumerate(itertools.product(range(4),repeat=3)):
            ctx=f'c{i}'; vv=[bits[a] for a in abc]
            for j,(pos,neg) in enumerate(vv):
                atom=f'(rel {"PQR"[j]}@1)'
                if pos:text+=admit(f'p{j}',atom,'positive',ctx)
                if neg:text+=admit(f'n{j}',atom,'negative',ctx)
            a,b,c=vv
            tests=[('not','(not (rel P@1))',(a[1],a[0])),('and','(and (rel P@1) (rel Q@1) (rel R@1))',(all(x[0] for x in vv),any(x[1] for x in vv))),('or','(or (rel P@1) (rel Q@1) (rel R@1))',(any(x[0] for x in vv),all(x[1] for x in vv)))]
            for n,p,v in tests:
                q=f'{n}{i}';text+=ask(q,p,ctx);exp[q]=sts[bits.index(v)]
        d=by_op(text)
        for q,v in exp.items(): self.assertEqual(d[q][2],v,q)
    def test_evidence_context_and_replay(self):
        text=BASE+admit('r',ATOM)+admit('r',ATOM)+admit('r',ATOM,'negative')+admit('n',ATOM,'negative')+ask('both',ATOM)+ask('other',ATOM,'other')+f'ASSERT ctx (or {ATOM} false)\n'+ask('not','(not '+ATOM+')')
        rr=rows(text); self.assertEqual([x[3] for x in rr if x[1]=='r'],['ACCEPTED','REPLAYED','AdmissionRejected']); d=by_op(text); self.assertEqual(d['both'][2],'BOTH'); self.assertEqual(d['other'][2],'UNKNOWN');self.assertEqual(d['not'][2],'BOTH')
    def test_assertion_not_admission(self):
        d=by_op(BASE+f'ASSERT ctx {ATOM}\n'+ask('before',ATOM)+admit('bad',ATOM,ctx='other',source='assertion:A1')+admit('ok',ATOM,source='assertion:A1')+ask('after',ATOM))
        self.assertEqual(d['before'][2],'UNKNOWN'); self.assertEqual(d['bad'][-1],'SOURCE_MISMATCH'); self.assertEqual(d['after'][2],'SUPPORTED')
    def test_quantifiers_and_static_scope(self):
        t=BASE+ask('e','(exists $x Empty true)')+ask('a','(forall $x Empty false)')+ask('bad','(forall $x Empty (equal $x $y))')+ask('u','(forall $x U true)')+ask('w','(exists $x U true)')+ask('counter','(forall $x U false)')+ask('no','(exists $x U false)')
        d=by_op(t);self.assertEqual([d[x][2] for x in ('e','a','u','w','counter','no')],['REFUTED','SUPPORTED','UNKNOWN','SUPPORTED','REFUTED','UNKNOWN']); self.assertEqual(d['bad'],['OP_ERROR','ScopeViolation','UNBOUND_VARIABLE'])
    def test_nested_find_and_binder_identity(self):
        src='(find $x D (exists $y D (equal $x $y)))'
        d=by_op(BASE+'FIND q ctx @1 '+src+'\n'+'FIND q2 ctx @1 (find $a D (exists $b D (equal $a $b)))\n')
        self.assertEqual(d['q'][-1],'classes=Alice=SUPPORTED,Key=SUPPORTED');self.assertEqual(d['q'][3],'steps=12') # 2 candidates: 1 + quantifier 1 + 2*(1 iteration + 1 proposition) = 6 each
        sem=sha('grimoire.query.semantic.v3\n(find D (exists D (equal (var 1) (var 0))))\n')
        self.assertIn('semantic='+sem,d['q']);self.assertIn('semantic='+sem,d['q2'])
    def test_canonical_identity_and_cost(self):
        a='(and true false true)';b='(and false true)';d=by_op(BASE+ask('a',a,budget=3)+ask('b',b,budget=3)+ask('c',a,budget=2))
        self.assertEqual(d['a'][:4],['ASK','COMPLETE','REFUTED','steps=3']); self.assertEqual(d['b'][:4],d['a'][:4]);self.assertEqual(d['a'][6],d['b'][6]);self.assertNotEqual(d['a'][5],d['b'][5]);self.assertNotEqual(d['a'][7],d['b'][7]);self.assertEqual(d['c'],['ASK','INCOMPLETE','BUDGET_EXHAUSTED','steps=2'])
    def test_exact_digest(self):
        text=BASE+ask('q',ATOM); row=by_op(text)['q'];n=len(BASE.splitlines())+1
        s=sha('grimoire.signature.v2\n(predicate OWNS 1 (role owner entity) (role property entity))'); sem=sha('grimoire.semantic.v2\n'+ATOM+'\nsig OWNS@1 '+s)
        inst=sha('grimoire.instance.v2\n'+sem+f'\ncontext ctx\nregistry 1\nevidence 0\ndomain 1\nprovenance fixture:A:line:{n}')
        self.assertEqual(row[-3:],['source='+sha('grimoire.source.v2\n'+ATOM),'semantic='+sem,'instance='+inst])
    def test_literals_and_types(self):
        t=BASE+ask('empty','(equal (value str empty) (value str empty))')+ask('utf','(equal (value str c3a9) (value str 65cc81))')+ask('bad','(equal (value str ff) (value str ff))')+ask('cross','(equal (value i64 1) (value u64 1))')+ask('too','(equal (value str '+('61'*257)+') (value str empty))')+ask('nul','(equal (value str 00) (value str 00))')
        d=by_op(t);self.assertEqual(d['empty'][2],'SUPPORTED');self.assertEqual(d['utf'][2],'REFUTED');self.assertEqual(d['bad'][-1],'BAD_UTF8');self.assertEqual(d['cross'][-1],'EQUAL_TYPES');self.assertEqual(d['too'][-1],'LITERAL');self.assertEqual(d['nul'][2],'SUPPORTED')
    def test_registry_recovery(self):
        reg=r.Registry();reg.pending=[('ENTITY',('e',))];reg.publish(); old=reg.digest();reg.pending=[('DOMAIN',('c','d','entity','complete',('missing',)))];before=list(reg.pending)
        with self.assertRaises(r.OpError):reg.publish()
        self.assertEqual((reg.digest(),reg.pending),(old,before));reg.discard_pending();reg.discard_pending();self.assertEqual(reg.digest(),old);reg.pending=[('ENTITY',('f',))];reg.publish();self.assertEqual(reg.get(1).entities,frozenset({'e'}));self.assertEqual(reg.get(2).entities,frozenset({'e','f'}))
    def test_domain_sort_and_zero_budget(self):
        s='FIXTURE B\nDOMAIN c D u64 complete u64:2 u64:10 u64:1\nDOMAIN c E entity complete\nPUBLISH\nFIND q c @1 (find $x D true)\nFIND z c @1 budget=0 (find $x E true)\n'+ask('z2','true','c',budget=0)
        d=by_op(s);self.assertEqual(d['q'][-1],'classes=u64:1=SUPPORTED,u64:2=SUPPORTED,u64:10=SUPPORTED');self.assertEqual(d['z'][1],'COMPLETE');self.assertEqual(d['z2'],['ASK','INCOMPLETE','BUDGET_EXHAUSTED','steps=0'])
    def test_r3_typed_domain_order_storage_digest_and_find(self):
        declarations = {
            'B': ('bool', 'bool:true bool:false', 'bool:false bool:true'),
            'E': ('entity', 'a Z a10 a2', 'Z a a10 a2'),
            'I': ('i64', 'i64:10 i64:-2 i64:9 i64:-10 i64:0 i64:2', 'i64:-10 i64:-2 i64:0 i64:2 i64:9 i64:10'),
            'S': ('str', 'str:empty str:c3a9 str:61 str:00 str:6161 str:7a', 'str:empty str:00 str:61 str:6161 str:7a str:c3a9'),
            'U': ('u64', 'u64:10 u64:9 u64:2 u64:18446744073709551615', 'u64:2 u64:9 u64:10 u64:18446744073709551615'),
        }
        entities = 'ENTITY a\nENTITY Z\nENTITY a10\nENTITY a2\n'
        text = 'FIXTURE F\n' + entities
        reg = r.Registry()
        reg.pending.extend(('ENTITY',(e,)) for e in ('a','Z','a10','a2'))
        digest_body = 'generation 1\nentity Z\nentity a\nentity a10\nentity a2\n'
        for name, (kind, raw, expected) in declarations.items():
            text += f'DOMAIN c {name} {kind} complete {raw}\n'
            reg.pending.append(('DOMAIN',('c',name,kind,'complete',tuple(raw.split()))))
            digest_body += f'domain c {name} {kind} complete {expected}\n'
        reg.publish()
        text += 'PUBLISH\nSTATE c\n'
        for name, (kind, raw, expected) in declarations.items():
            self.assertEqual(tuple(map(r.member_token,reg.get(1).domains['c',name].members)),tuple(expected.split()))
            text += f'FIND {name} c @1 (find $x {name} true)\n'
        self.assertEqual(reg.digest(),sha(digest_body))
        data = by_op(text)
        self.assertIn('registry_digest='+sha(digest_body),next(v for v in data.values() if v[0]=='STATE'))
        for name, (_, _, expected) in declarations.items():
            self.assertEqual(data[name][-1],'classes='+','.join(x+'=SUPPORTED' for x in expected.split()))

    def test_r3_partial_find_uses_typed_order(self):
        text = 'FIXTURE F\nDOMAIN c D u64 complete u64:10 u64:2 u64:9\nPUBLISH\nFIND q c @1 budget=4 (find $x D true)\n'
        self.assertEqual(by_op(text)['q'][-2:],['classes=u64:2=SUPPORTED,u64:9=SUPPORTED','next=u64:10'])
        text = 'FIXTURE F\nDOMAIN c D str complete str:61 str:empty str:00\nPUBLISH\nFIND q c @1 budget=2 (find $x D true)\n'
        self.assertEqual(by_op(text)['q'][-2:],['classes=str:empty=SUPPORTED','next=str:00'])

    def test_snapshot_immutable(self):
        d=by_op(BASE+'PUBLISH\nENTITY new\nPUBLISH\n'+ask('old','(equal (ref new) (ref new))',g=1)+ask('new','(equal (ref new) (ref new))',g=3)+ask('missing','true',g=4))
        self.assertEqual(d['old'][-1],'UNKNOWN_ENTITY');self.assertEqual(d['new'][2],'SUPPORTED');self.assertEqual(d['missing'],['OP_ERROR','GenerationMismatch',''])
    def test_limits(self):
        d=by_op(BASE+ask('depth','(not '*129+'true'+')'*129)+ask('nodes','(and '+'true '*4096+')')+ask('steps','true',budget=1000001)+ask('binder','(exists $x D '*33+'true'+')'*33))
        for q,k in [('depth','DEPTH'),('nodes','NODES'),('steps','STEPS'),('binder','BINDER_DEPTH')]: self.assertEqual(d[q],['OP_ERROR','ResourceLimit',k])
    def test_type_membership_and_nullary_distinction(self):
        p='(type (ref Alice) Person)'
        q='(rel property@1)'
        d=by_op(BASE+ask('initial',p)+admit('r',p)+ask('member',p)+admit('n',p,'negative')+ask('both',p)+ask('unknown',q)+ask('constant','true'))
        self.assertEqual([d[k][2] for k in ('initial','member','both','unknown','constant')],['UNKNOWN','SUPPORTED','BOTH','UNKNOWN','SUPPORTED'])
    def test_role_validation(self):
        d=by_op(BASE+ask('missing','(rel OWNS@1 (owner (ref Alice)))')+ask('duplicate','(rel OWNS@1 (owner (ref Alice)) (owner (ref Alice)))')+ask('wrong','(rel OWNS@1 (owner (value bool true)) (property (ref Key)))')+ask('unknown','(rel OWNS@2 (owner (ref Alice)) (property (ref Key)))'))
        self.assertEqual([d[k][-1] for k in ('missing','duplicate','wrong','unknown')],['MISSING_ROLE','DUPLICATE_ROLE','ROLE_TYPE','UNKNOWN_PREDICATE'])
    def test_find_four_classes_and_partial(self):
        s='FIXTURE F\nPREDICATE P 1 x:u64\nDOMAIN c D u64 complete u64:1 u64:2 u64:3 u64:4\nPUBLISH\n'
        atom=lambda i:f'(rel P@1 (x (value u64 {i})))'
        s+=admit('p1',atom(1),ctx='c')+admit('n2',atom(2),'negative','c')+admit('p3',atom(3),ctx='c')+admit('n3',atom(3),'negative','c')
        q='(find $x D (rel P@1 (x $x)))'
        d=by_op(s+'FIND a c @1 '+q+'\nFIND b c @1 budget=7 '+q+'\n')
        self.assertEqual(d['a'][-1],'classes=u64:1=SUPPORTED,u64:2=REFUTED,u64:3=BOTH,u64:4=UNKNOWN')
        self.assertEqual(d['b'][-2: ],['classes=u64:1=SUPPORTED,u64:2=REFUTED,u64:3=BOTH','next=u64:4'])
    def test_item67_logical_step_budget(self):
        # Derive exact costs without consulting candidate implementation or outputs.
        p='(equal (ref Alice) (ref Key))'
        m='(type (ref Alice) Person)'
        text=BASE+ask('rel',ATOM,budget=1)+ask('eq',p,budget=1)+ask('type',m,budget=1)+ask('zero',ATOM,budget=0)+ask('quant','(exists $x D (equal $x (ref Alice)))',budget=5)
        text+='FIND f ctx @1 budget=4 (find $x D (equal $x (ref Alice)))\n'
        text+='FIND short ctx @1 budget=3 (find $x D (equal $x (ref Alice)))\n'
        d=by_op(text)
        self.assertEqual(d['rel'][:4],['ASK','COMPLETE','UNKNOWN','steps=1'])
        self.assertEqual(d['eq'][:4],['ASK','COMPLETE','REFUTED','steps=1'])
        self.assertEqual(d['type'][:4],['ASK','COMPLETE','UNKNOWN','steps=1'])
        self.assertEqual(d['zero'],['ASK','INCOMPLETE','BUDGET_EXHAUSTED','steps=0'])
        self.assertEqual(d['quant'][:4],['ASK','COMPLETE','SUPPORTED','steps=5'])
        self.assertEqual(d['f'][3],'steps=4')
        self.assertEqual(d['f'][-1],'classes=Alice=SUPPORTED,Key=REFUTED')
        self.assertEqual(d['short'][-2:],['classes=Alice=SUPPORTED','next=Key'])
    def test_declared_boundaries(self):
        # Independently count the reader's surface atoms and lists, excluding closing delimiters.
        for size in (255,256):
            d=by_op(BASE+ask('q',f'(equal (value str {"61"*size}) (value str {"61"*size}))'))
            self.assertEqual(d['q'][2],'SUPPORTED')
        for depth in (127,128):
            self.assertIsNotNone(r.read_expr('(not '*depth+'true'+')'*depth))
        for n in (4095,4096):
            self.assertIsNotNone(r.read_expr('('+'true '*(n-1)+')'))
        for n in (63,64):
            self.assertEqual(r.check_id('a'*n),'a'*n)
        with self.assertRaises(r.OpError): r.check_id('a'*65)
        for n in (31,32):
            d=by_op(BASE+ask('q','(exists $x D '*n+'true'+')'*n,budget=0))
            self.assertEqual(d['q'][1],'INCOMPLETE')
        for n in (4095,4096):
            members=' '.join('u64:'+str(i) for i in range(n))
            s=f'FIXTURE F\nDOMAIN c D u64 complete {members}\nPUBLISH\nFIND q c @1 (find $x D true)\n'
            d=by_op(s);self.assertEqual(len(d['q'][-1].split(',')),n)
        s='FIXTURE F\nDOMAIN c D u64 complete '+' '.join('u64:'+str(i) for i in range(4097))+'\n'
        self.assertEqual(rows(s)[0][-2:],['ResourceLimit','DOMAIN'])
        for n in (31,32,33):
            s='FIXTURE F\nPREDICATE P 1 '+' '.join('r'+str(i)+':entity' for i in range(n))+'\nPUBLISH\n'
            if n<33:self.assertEqual(rows(s),[])
            else:self.assertEqual(rows(s)[0][-2:],['ResourceLimit','ARITY'])
    def test_state_digest_empty_domain(self):
        s='FIXTURE F\nDOMAIN c D entity complete\nPUBLISH\nSTATE c\n'
        line=rows(s)[0]
        self.assertIn('registry_digest='+sha('generation 1\ndomain c D entity complete \n'),line)
    def test_replay_byte_identical(self):
        text=BASE+admit('r',ATOM)+ask('q',ATOM)+'FIND f ctx @1 (find $x D (equal $x (ref Alice)))\n'
        self.assertEqual(r.run(text),r.run(text))
    def test_state_atomic(self):
        rr=rows(BASE+'STATE ctx\n'+admit('bad',ATOM,source='assertion:A9')+'STATE ctx\n'+f'ASSERT ctx (equal $free (ref Alice))\nSTATE ctx\n')
        st=[x[2:] for x in rr if x[2]=='STATE'];self.assertEqual(st[0],st[1]);self.assertEqual(st[1],st[2])

if __name__=='__main__': unittest.main(verbosity=2)
