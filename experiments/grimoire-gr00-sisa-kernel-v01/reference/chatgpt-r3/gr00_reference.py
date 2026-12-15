#!/usr/bin/env python3
"""GR-00 packet-derived reference; standard library only. Not H11 clean-room qualified."""
from __future__ import annotations
import hashlib
import re
import sys
from dataclasses import dataclass, field
from pathlib import Path

WS = ' \t\r\n\f'
IDENT = re.compile(r'[A-Za-z0-9_][A-Za-z0-9_.:-]*\Z', re.ASCII)
DEC = re.compile(r'(?:0|[1-9][0-9]*)\Z', re.ASCII)
TYPES = {'entity', 'bool', 'i64', 'u64', 'str'}
RESERVED = set('event at during before after believes knows knows_answer reports possible necessary hypothesize add remove replace sequence let if request implies count causes permitted resolve property'.split())
UNKNOWN, SUPPORTED, REFUTED, BOTH = (False, False), (True, False), (False, True), (True, True)
STATUS = {UNKNOWN:'UNKNOWN', SUPPORTED:'SUPPORTED', REFUTED:'REFUTED', BOTH:'BOTH'}

class OpError(Exception):
    def __init__(self, cls, code=''):
        self.cls, self.code = cls, code
        super().__init__(cls, code)
class FormatError(Exception): pass
class Exhausted(Exception): pass

def invalid(code): raise OpError('InvalidExpression', code)
def limit(code): raise OpError('ResourceLimit', code)
def mismatch(code): raise OpError('TypeMismatch', code)
def rejected(code): raise OpError('RegistryRejected', code)
def admission(code): raise OpError('AdmissionRejected', code)
def syntax(): invalid('SYNTAX')
def H(s): return hashlib.sha256(s.encode('utf-8')).hexdigest()
def check_id(s, error=invalid):
    if not isinstance(s, str) or not IDENT.fullmatch(s): error('BAD_IDENTIFIER')
    if len(s.encode('utf-8')) > 64: limit('IDENTIFIER')
    return s

def uint(s):
    # Decimal values in statement fields; no arbitrary integer conversion limits.
    if not isinstance(s,str) or not re.fullmatch(r'[0-9]+',s,re.ASCII): raise ValueError('unsigned decimal')
    n=0
    for ch in s: n=n*10+ord(ch)-48
    return n

def literal(kind, token):
    if not isinstance(token,str): invalid('BAD_LITERAL')
    if kind=='bool':
        if token not in ('true','false'): invalid('BAD_LITERAL')
        return (kind,token)
    if kind in ('i64','u64'):
        if not (DEC.fullmatch(token) or kind=='i64' and token.startswith('-') and DEC.fullmatch(token[1:]) and token[1:]!='0'): invalid('BAD_LITERAL')
        if len(token)>20: invalid('BAD_LITERAL')
        n=int(token)
        lo,hi=(-(2**63),2**63-1) if kind=='i64' else (0,2**64-1)
        if not lo<=n<=hi: invalid('BAD_LITERAL')
        return kind,token
    if kind=='str':
        if token=='empty': return kind,token
        if not re.fullmatch(r'(?:[0-9a-f]{2})+',token,re.ASCII): invalid('BAD_LITERAL')
        b=bytes.fromhex(token)
        if len(b)>256: limit('LITERAL')
        try: b.decode('utf-8',errors='strict')
        except UnicodeDecodeError: invalid('BAD_UTF8')
        return kind,token
    invalid('BAD_LITERAL')

def member_token(t): return t[1] if t[0]=='entity' else ':'.join(t)
def member_order(t):
    # Domains are homogeneous and members have already been validated.
    kind, value = t
    if kind in ('i64', 'u64'): return int(value)
    if kind == 'bool': return value == 'true'
    if kind == 'str': return b'' if value == 'empty' else bytes.fromhex(value)
    return value.encode('ascii')  # entity identifiers
def member(kind, token):
    if kind=='entity': return ('entity',check_id(token))
    k,sep,v=token.partition(':')
    if not sep or k!=kind: rejected('MEMBER_TYPE')
    return literal(k,v)

# Generic surface reader. Count each atom and each list, including structural tokens.
def read_expr(s):
    toks=re.findall(r'[^ \t\r\n\f()]+|[()]',s)
    stack=[]; root=[]; count=0
    for t in toks:
        if t=='(':
            if len(stack)>=128: limit('DEPTH')
            count+=1; a=[]
            (stack[-1] if stack else root).append(a); stack.append(a)
        elif t==')':
            if not stack: syntax()
            stack.pop()
        else:
            count+=1; (stack[-1] if stack else root).append(t)
        if count>4096: limit('NODES')
    if stack or len(root)!=1: syntax()
    return root[0]

def arity(x,n):
    if not isinstance(x,list) or len(x)!=n: syntax()
def head(x):
    if not isinstance(x,list) or not x or not isinstance(x[0],str): syntax()
    return x[0]

def predkey(s):
    if not isinstance(s,str): syntax()
    p,sep,v=s.partition('@')
    if not sep or not DEC.fullmatch(v): syntax()
    return check_id(p)+'@'+v

def varname(s):
    if not isinstance(s,str) or not s.startswith('$'): syntax()
    return check_id(s[1:])

# Walk only grammatical expression positions: a relation binding's head is a role.
def inspect_shape(x, pos='prop', reserved=None):
    if reserved is None: reserved=[]
    if isinstance(x,str):
        if pos=='term':
            if x.startswith('$'): varname(x)
            else: syntax()
        elif x not in ('true','false'): syntax()
        return reserved
    h=head(x)
    if h in RESERVED:
        reserved.append(h); return reserved
    if pos=='term':
        if h=='ref': arity(x,2); check_id(x[1])
        elif h=='value':
            arity(x,3)
            if not isinstance(x[1],str) or not isinstance(x[2],str): syntax()
        elif h in ('true','false','rel','type','equal','not','and','or','exists','forall'): mismatch('TYPE_TERM')
        else: syntax()
        return reserved
    if h=='rel':
        if len(x)<2: syntax()
        predkey(x[1])
        for pair in x[2:]:
            arity(pair,2); check_id(pair[0]); inspect_shape(pair[1],'term',reserved)
    elif h=='type':
        arity(x,3); inspect_shape(x[1],'term',reserved); check_id(x[2])
    elif h=='equal':
        arity(x,3); inspect_shape(x[1],'term',reserved); inspect_shape(x[2],'term',reserved)
    elif h=='not': arity(x,2); inspect_shape(x[1],'prop',reserved)
    elif h in ('and','or'):
        for p in x[1:]: inspect_shape(p,'prop',reserved)
    elif h in ('exists','forall','find'):
        arity(x,4); varname(x[1]); check_id(x[2]); inspect_shape(x[3],'prop',reserved)
        if h=='find' and pos!='query': syntax()
    elif h in ('ref','value'): mismatch('TYPE_TERM')
    else: syntax()
    return reserved

@dataclass(frozen=True)
class Domain:
    kind:str
    completeness:str
    members:tuple
@dataclass(frozen=True)
class Snapshot:
    entities:frozenset=field(default_factory=frozenset)
    concepts:frozenset=field(default_factory=frozenset)
    signatures:dict=field(default_factory=dict)
    domains:dict=field(default_factory=dict)

def sig_text(key, roles):
    p,v=key.split('@')
    return '(predicate '+p+' '+v+''.join(' (role '+r+' '+k+')' for r,k in roles)+')'

class Registry:
    def __init__(self): self.history=[Snapshot()]; self.pending=[]
    @property
    def generation(self): return len(self.history)-1
    def get(self,g):
        if not 0<=g<len(self.history): raise OpError('GenerationMismatch')
        return self.history[g]
    def discard_pending(self): self.pending.clear()
    def publish(self):
        old=self.history[-1]; e=set(old.entities); c=set(old.concepts); p=dict(old.signatures); d=dict(old.domains)
        # Validate against the new snapshot, not declaration order.
        for tag,args in self.pending:
            if tag=='ENTITY': e.add(args[0])
            elif tag=='CONCEPT': c.add(args[0])
        for tag,args in self.pending:
            if tag=='PREDICATE':
                key,roles=args
                if len({r for r,k in roles})!=len(roles): rejected('DUPLICATE_ROLE')
                val=tuple(sorted(roles))
                if key in p and p[key]!=val: rejected('CONFLICTING_DEFINITION')
                p[key]=val
            elif tag=='DOMAIN':
                ctx,name,kind,complete,raw=args
                vals=tuple(member(kind,t) for t in raw)
                if len(set(vals))!=len(vals): rejected('DUPLICATE_MEMBER')
                if kind=='entity' and any(t[1] not in e for t in vals): rejected('UNKNOWN_ENTITY')
                val=Domain(kind,complete,tuple(sorted(vals,key=member_order)))
                key=ctx,name
                if key in d and d[key]!=val: rejected('CONFLICTING_DEFINITION')
                d[key]=val
        self.history.append(Snapshot(frozenset(e),frozenset(c),p,d)); self.pending.clear()
    def digest(self):
        g=self.generation; s=self.get(g); text=f'generation {g}\n'
        text+=''.join(f'entity {x}\n' for x in sorted(s.entities))
        text+=''.join(f'concept {x}\n' for x in sorted(s.concepts))
        text+=''.join(f'predicate {k} {sig_text(k,s.signatures[k])}\n' for k in sorted(s.signatures))
        for (ctx,name),d in sorted(s.domains.items()):
            text+=f'domain {ctx} {name} {d.kind} {d.completeness} '+ ' '.join(map(member_token,d.members))+'\n'
        return H(text)

# Semantic AST represented as immutable tuples, with lexical coordinates resolved statically.
def encode(t):
    h=t[0]
    if h in ('true','false'): return h
    if h=='var': return f'(var {t[1]})'
    if h=='ref': return f'(ref {t[1]})'
    if h=='value': return f'(value {t[1]} {t[2]})'
    if h=='rel': return '(rel '+t[1]+''.join(' ('+r+' '+encode(v)+')' for r,v in t[2])+')'
    if h=='type': return f'(type {encode(t[1])} {t[2]})'
    if h in ('exists','forall','find'): return f'({h} {t[1]} {encode(t[2])})'
    return '('+h+' '+' '.join(encode(v) for v in t[1:])+')'

def normalize(t):
    h=t[0]
    if h in ('and','or'):
        children=[]
        for p in t[1:]:
            p=normalize(p); children.extend(p[1:] if p[0]==h else (p,))
        by={encode(p):p for p in children}; vals=tuple(by[k] for k in sorted(by))
        return vals[0] if len(vals)==1 else (h,*vals)
    if h=='not': return h,normalize(t[1])
    if h in ('exists','forall','find'): return h,t[1],normalize(t[2])
    return t

class Validator:
    def __init__(self,s,ctx): self.s=s; self.ctx=ctx; self.refs=set()
    def term(self,x,env):
        if isinstance(x,str):
            n=varname(x)
            for i,(name,k) in enumerate(reversed(env)):
                if n==name: return ('var',i),k
            raise OpError('ScopeViolation','UNBOUND_VARIABLE')
        h=head(x)
        if h=='ref':
            e=check_id(x[1]);
            if e not in self.s.entities: invalid('UNKNOWN_ENTITY')
            return ('ref',e),'entity'
        if h=='value':
            k,v=literal(x[1],x[2]); return ('value',k,v),k
        mismatch('TYPE_TERM')
    def prop(self,x,env=()):
        if isinstance(x,str): return (x,)
        h=head(x)
        if h=='rel':
            key=predkey(x[1]); sig=self.s.signatures.get(key)
            if sig is None: invalid('UNKNOWN_PREDICATE')
            self.refs.add(key)
            if len(x)-2>32: limit('ARITY')
            roles=dict(sig); bindings={}
            for r,v in x[2:]:
                if r in bindings: invalid('DUPLICATE_ROLE')
                if r not in roles: invalid('UNDECLARED_ROLE')
                t,k=self.term(v,env)
                if k!=roles[r]: mismatch('ROLE_TYPE')
                bindings[r]=t
            if set(bindings)!=set(roles): invalid('MISSING_ROLE')
            return h,key,tuple(sorted(bindings.items()))
        if h=='type':
            t,k=self.term(x[1],env)
            if x[2] not in self.s.concepts: invalid('UNKNOWN_CONCEPT')
            if k!='entity': mismatch('TYPE_TERM')
            return h,t,x[2]
        if h=='equal':
            a,k=self.term(x[1],env); b,j=self.term(x[2],env)
            if k!=j: mismatch('EQUAL_TYPES')
            return h,a,b
        if h=='not': return h,self.prop(x[1],env)
        if h in ('and','or'):
            if len(x)<3: invalid('ARITY')
            return h,*(self.prop(p,env) for p in x[1:])
        if h in ('exists','forall','find'):
            if len(env)>=32: limit('BINDER_DEPTH')
            d=self.s.domains.get((self.ctx,x[2]))
            if d is None: invalid('UNKNOWN_DOMAIN')
            return h,x[2],self.prop(x[3],(*env,(varname(x[1]),d.kind)))
        syntax()
    def close(self,source,query=False):
        x=read_expr(source)
        if query and (not isinstance(x,list) or not x or x[0]!='find'): syntax()
        reserved=inspect_shape(x,'query' if query else 'prop')
        if reserved: raise OpError('UnsupportedInstruction',reserved[0])
        ast=normalize(self.prop(x)); c=encode(ast)
        if len(c.encode('ascii'))>65536: limit('CANONICAL')
        return ast,c,self.refs

@dataclass
class Context:
    assertions:list=field(default_factory=list)
    evidence:list=field(default_factory=list)
    receipts:dict=field(default_factory=dict)

class Machine:
    def __init__(self): self.registry=Registry(); self.contexts={}
    def ctx(self,name): return self.contexts.get(name,Context())
    def mutable_ctx(self,name): return self.contexts.setdefault(name,Context())
    def identities(self,source,c,refs,s,ctx,g,fixture,n,query=False):
        a,b,d=('grimoire.query.source.v3','grimoire.query.semantic.v3','grimoire.query.instance.v3') if query else ('grimoire.source.v2','grimoire.semantic.v2','grimoire.instance.v2')
        lines='\n'.join('sig '+k+' '+H('grimoire.signature.v2\n'+sig_text(k,s.signatures[k])) for k in sorted(refs))
        sh=H(a+'\n'+source.strip(WS)); sem=H(b+'\n'+c+'\n'+lines)
        E=len(self.ctx(ctx).evidence)
        inst=H(d+f'\n{sem}\ncontext {ctx}\nregistry {g}\nevidence {E}\ndomain {g}\nprovenance fixture:{fixture}:line:{n}')
        return sh,sem,inst
    def close(self,source,ctx,g,query=False):
        check_id(ctx); s=self.registry.get(g); return s,Validator(s,ctx).close(source,query)
    def declare(self,tag,args):
        if tag in ('ENTITY','CONCEPT'): val=(check_id(args[0]),)
        elif tag=='PREDICATE':
            p,ver,*raw=args; check_id(p)
            if not DEC.fullmatch(ver): invalid('BAD_IDENTIFIER')
            if len(raw)>32: limit('ARITY')
            roles=[]
            for role in raw:
                r,k=role.rsplit(':',1); roles.append((check_id(r),k))
            val=(p+'@'+ver,tuple(roles))
        else:
            ctx,name,k,comp,*members=args; check_id(ctx); check_id(name)
            if len(members)>4096: limit('DOMAIN')
            val=(ctx,name,k,comp,tuple(members))
        self.registry.pending.append((tag,val))
    def assert_(self,ctx,src,fixture,n):
        g=self.registry.generation; s,(a,c,r)=self.close(src,ctx,g)
        ids=self.identities(src,c,r,s,ctx,g,fixture,n)
        store=self.mutable_ctx(ctx); k=len(store.assertions)+1
        store.assertions.append((f'A{k}',g,c,ids)); return ['ASSERT','RECORDED',f'A{k}']
    def admit(self,ctx,rid,polarity,src,origin):
        try: check_id(rid)
        except OpError: admission('BAD_RECEIPT')
        g=self.registry.generation; s,(a,c,r)=self.close(src,ctx,g)
        if a[0] not in ('rel','type'): admission('NOT_GROUND_ATOMIC')
        # A syntactically composite proposition may normalize to an atom: require original ground atom.
        raw=read_expr(src)
        if not isinstance(raw,list) or raw[0] not in ('rel','type'): admission('NOT_GROUND_ATOMIC')
        tag,sep,label=origin.partition(':')
        if not sep or tag not in ('owner','assertion'): admission('BAD_SOURCE')
        try: check_id(label)
        except OpError: admission('BAD_SOURCE')
        store=self.ctx(ctx)
        if tag=='assertion' and not any(i==label and G==g and C==c for i,G,C,_ in store.assertions): admission('SOURCE_MISMATCH')
        digest=H('grimoire.receipt.v2\n'+'\n'.join((ctx,rid,polarity,c,origin,str(g))))
        if rid in store.receipts:
            old,seq=store.receipts[rid]
            if old!=digest: admission('RECEIPT_CONFLICT')
            return ['ADMIT','REPLAYED',str(seq)]
        store=self.mutable_ctx(ctx); seq=len(store.evidence)+1
        store.evidence.append((c,polarity)); store.receipts[rid]=(digest,seq)
        return ['ADMIT','ACCEPTED',str(seq)]
    def state(self,ctx):
        check_id(ctx); s=self.ctx(ctx); E=len(s.evidence)
        return ['STATE',ctx,'registry:'+str(self.registry.generation),'registry_digest='+self.registry.digest(),'assertions='+','.join(a[0] for a in s.assertions),f'admitted={E}',f'evidence={E}','receipts='+','.join(k+'='+s.receipts[k][0] for k in sorted(s.receipts))]
    def query(self,tag,qid,ctx,g,budget,src,fixture,n):
        check_id(qid)
        if budget>1000000: limit('STEPS')
        s,(a,c,r)=self.close(src,ctx,g,tag=='FIND')
        sh,sem,inst=self.identities(src,c,r,s,ctx,g,fixture,n,tag=='FIND')
        evidence=tuple(self.ctx(ctx).evidence)
        meta=[f'snapshot=ctx:{ctx};registry:{g};evidence:{len(evidence)};domain:{g}',f'source={sh}',f'semantic={sem}',f'instance={inst}']
        ev=Evaluator(s,ctx,evidence,budget)
        if tag=='ASK':
            try: status=ev.prop(a,())
            except Exhausted: return ['ASK','INCOMPLETE','BUDGET_EXHAUSTED',f'steps={ev.steps}']
            return ['ASK','COMPLETE',STATUS[status],f'steps={ev.steps}',*meta]
        d=s.domains[ctx,a[1]]; classified=[]; next_member=None
        for m in d.members:
            try:
                ev.step(); status=ev.prop(a[2],(m,))
            except Exhausted:
                next_member=member_token(m); break
            classified.append(member_token(m)+'='+STATUS[status])
        outcome=['FIND','COMPLETE'] if next_member is None else ['FIND','INCOMPLETE','BUDGET_EXHAUSTED']
        return outcome+[f'domain={d.completeness}',f'steps={ev.steps}',*meta,'classes='+','.join(classified)]+([] if next_member is None else ['next='+next_member])

class Evaluator:
    def __init__(self,s,ctx,evidence,budget):
        self.s=s; self.ctx=ctx; self.budget=budget; self.steps=0
        self.atoms={}
        for key,pol in evidence:
            p,n=self.atoms.get(key,UNKNOWN); self.atoms[key]=(p or pol=='positive',n or pol=='negative')
    def step(self):
        if self.steps==self.budget: raise Exhausted()
        self.steps+=1
    def term(self,t,env):
        # Item 67: term resolution is not a logical evaluation step.
        h=t[0]
        if h=='var': return env[-1-t[1]]
        if h=='ref': return ('entity',t[1])
        return t[1:]
    @staticmethod
    def ground(t): return ('ref',t[1]) if t[0]=='entity' else ('value',*t)
    def prop(self,p,env):
        self.step(); h=p[0]
        if h=='true': return SUPPORTED
        if h=='false': return REFUTED
        if h=='rel':
            a=(h,p[1],tuple((r,self.ground(self.term(t,env))) for r,t in p[2])); return self.atoms.get(encode(a),UNKNOWN)
        if h=='type': return self.atoms.get(encode((h,self.ground(self.term(p[1],env)),p[2])),UNKNOWN)
        if h=='equal': return SUPPORTED if self.term(p[1],env)==self.term(p[2],env) else REFUTED
        if h=='not': a,b=self.prop(p[1],env); return b,a
        if h in ('and','or'):
            a,b=SUPPORTED if h=='and' else REFUTED
            for child in p[1:]:
                c,d=self.prop(child,env); a,b=(a and c,b or d) if h=='and' else (a or c,b and d)
            return a,b
        if h in ('exists','forall'):
            dom=self.s.domains[self.ctx,p[1]]; a,b=REFUTED if h=='exists' else SUPPORTED
            for m in dom.members:
                self.step(); c,d=self.prop(p[2],(*env,m))
                a,b=(a or c,b and d) if h=='exists' else (a and c,b or d)
            if dom.completeness=='incomplete': return (a,False) if h=='exists' else (False,b)
            return a,b
        raise AssertionError('invalid validated AST')

@dataclass(frozen=True)
class Statement:
    fixture:str
    line:int
    tag:str
    args:tuple
    op:str

def split(s): return re.findall(r'[^ \t\r\n\f]+',s)
def first(s,n): return re.split(r'[ \t\r\n\f]+',s.strip(WS),maxsplit=n)

def preflight(text):
    statements=[]; fixture=None; seen=set()
    for n,line in enumerate(text.split('\n'),1):
        s=line.strip(WS)
        if not s or s.startswith('#'): continue
        tok=split(s); tag=tok[0]
        def bad(reason): raise FormatError(f'FORMAT_ERROR line {n}: {reason}')
        if tag=='FIXTURE':
            if len(tok)!=2: bad('malformed FIXTURE')
            try: check_id(tok[1])
            except OpError: bad('invalid fixture identifier')
            fixture=tok[1]
            if fixture in seen: bad('duplicate FIXTURE identifier')
            seen.add(fixture); statements.append(Statement(fixture,n,tag,(),f'line:{n}')); continue
        if fixture is None: bad('statement before first FIXTURE')
        op=f'line:{n}'; args=tuple(tok[1:])
        if tag in ('ENTITY','CONCEPT','STATE'):
            if len(args)!=1: bad('malformed '+tag)
        elif tag=='PUBLISH':
            if args: bad('malformed PUBLISH')
        elif tag=='PREDICATE':
            if len(args)<2 or not re.fullmatch(r'[0-9]+',args[1]): bad('malformed PREDICATE')
            for role in args[2:]:
                r,sep,k=role.rpartition(':')
                if not sep or not r or k not in TYPES: bad('invalid role declaration or type')
        elif tag=='DOMAIN':
            if len(args)<4 or args[2] not in TYPES or args[3] not in ('complete','incomplete'): bad('malformed DOMAIN')
        elif tag=='ASSERT':
            a=first(s,2)
            if len(a)!=3 or not a[2]: bad('malformed ASSERT')
            args=tuple(a[1:])
        elif tag=='ADMIT':
            a=first(s,4)
            if len(a)!=5 or a[3] not in ('positive','negative'): bad('malformed ADMIT')
            tail=re.match(r'^(.*?)[ \t\r\n\f]+([^ \t\r\n\f]+)$',a[4])
            if not tail or not tail[1]: bad('malformed ADMIT source')
            args=(*a[1:4],tail[1].strip(WS),tail[2]); op=a[2]
        elif tag in ('ASK','FIND'):
            a=first(s,4)
            if len(a)!=5 or not re.fullmatch(r'@[0-9]+',a[3]): bad('malformed '+tag)
            qid,ctx,g,body=a[1:]; budget=1000000
            if body.startswith('budget='):
                b=first(body,1)
                if len(b)!=2 or not re.fullmatch(r'budget=[0-9]+',b[0]): bad('malformed budget')
                budget=uint(b[0][7:]); body=b[1]
            args=(qid,ctx,uint(g[1:]),budget,body); op=qid
        else: bad('unknown statement '+tag)
        statements.append(Statement(fixture,n,tag,args,op))
    if not seen: raise FormatError('FORMAT_ERROR: no FIXTURE block')
    return statements

def run(text):
    out=[]; m=None
    for st in preflight(text):
        tag,args=st.tag,st.args
        if tag=='FIXTURE': m=Machine(); continue
        body=None
        try:
            if tag in ('ENTITY','CONCEPT','PREDICATE','DOMAIN'): m.declare(tag,args)
            elif tag=='PUBLISH': m.registry.publish()
            elif tag=='ASSERT': body=m.assert_(*args,st.fixture,st.line)
            elif tag=='ADMIT': body=m.admit(*args)
            elif tag in ('ASK','FIND'): body=m.query(tag,*args,st.fixture,st.line)
            elif tag=='STATE': body=m.state(*args)
        except OpError as err: body=['OP_ERROR',err.cls,err.code]
        if body is not None: out.append('\t'.join((st.fixture,st.op,*body))+'\n')
    return ''.join(out).encode('utf-8')

def main(argv):
    if len(argv)!=2:
        sys.stderr.write('usage: gr00_reference.py FIXTURE_FILE\n'); return 2
    try: result=run(Path(argv[1]).read_bytes().decode('utf-8'))
    except (FormatError,UnicodeDecodeError,OSError) as e:
        sys.stderr.write(str(e)+'\n'); return 2
    sys.stdout.buffer.write(result); return 0
if __name__=='__main__': raise SystemExit(main(sys.argv))
