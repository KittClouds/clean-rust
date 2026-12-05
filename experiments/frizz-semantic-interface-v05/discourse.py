"""Request-local typed mention graph. Ambiguity is never filtered by action utility."""
from dataclasses import dataclass,field
import re
from schema import norm
from propositions import Boundary

PRONOUNS={'he','she','they','it','her','his','their','its','him','them','<elided>'}
@dataclass(slots=True)
class DiscourseState:
    schema:dict
    entities:dict=field(init=False)
    aliases:dict=field(init=False)
    mentions:list=field(default_factory=list)
    bindings:list=field(default_factory=list)
    active:dict=field(default_factory=dict)
    dependencies:list=field(default_factory=list)
    scopes:list=field(default_factory=list)
    links:list=field(default_factory=list)
    ambiguities:list=field(default_factory=list)
    last_subject:str|None=None
    current_span:dict|None=None
    current_kind:str='OBSERVATION'
    def __post_init__(self):
        self.entities={e['id']:e for e in self.schema['entities']};self.aliases={}
        for e in self.entities.values():
            for a in [e['name']]+e['aliases']:self.aliases.setdefault(norm(a),set()).add(e['id'])
    def resolve(self,surface,kind=None):
        name=norm(surface);pronoun=name in PRONOUNS
        if name=='<elided>':choices=[self.last_subject] if self.last_subject else []
        elif pronoun:
            choices=sorted(self.active.get(kind,set())) if kind else sorted(set().union(*self.active.values())) if self.active else []
        else:choices=sorted(self.aliases.get(name,set()))
        raw=list(choices)
        if kind:choices=[e for e in choices if self.entities[e]['type']==kind]
        # The policy ABI has no object/account-to-person reference rule. A
        # neuter pronoun cannot acquire a person binding from uniqueness alone.
        if name in ('it','its') and kind=='agent' and self.schema['world']['lane']=='policy_tools':choices=[]
        binding=dict(surface=surface,expected_type=kind,candidate_entities=raw,typed_candidates=choices,
            resolved_entity=choices[0] if len(choices)==1 else None,source_span=self.current_span,
            evidence='typed_discourse_antecedents' if pronoun else 'registered_alias',scope=self.current_kind)
        self.bindings.append(binding)
        if len(choices)!=1:
            self.ambiguities.append(binding)
            raise Boundary('NEEDS_INPUT_CLARIFICATION','AMBIGUOUS_OR_MISSING_REFERENCE:'+surface,
                dict(alternatives=choices,mention=binding,discourse=self.export()))
        eid=choices[0]
        if kind=='agent' and eid!=self.schema['primary_agent']:
            raise Boundary('UNSUPPORTED_INPUT','OTHER_ACTOR_NOT_REPRESENTABLE',dict(mention=binding,discourse=self.export()))
        return eid
    def introduce(self,ids,span,role='context'):
        for eid in dict.fromkeys(ids):
            kind=self.entities[eid]['type'];self.active.setdefault(kind,set()).add(eid)
            self.mentions.append(dict(id=len(self.mentions),entity_id=eid,entity_type=kind,role=role,source_span=span))
    def observe(self,p,span):
        ids=[p['subject']]+([p['object']] if p['object'] in self.entities else [])
        self.introduce(ids,span,'proposition_argument');self.last_subject=p['derivation']['discourse_subject']
        self.links.append(dict(proposition_index=len(self.links),entities=ids,source_span=span))
    def expand(self,s,span):
        if re.match(r'^(?:holding|carrying|possessing)\b',s,re.I):
            if span.get('attachment')!='PREVIOUS_CLAUSE_SUBJECT' or len(self.active.get('agent',()))>1:
                raise Boundary('NEEDS_INPUT_CLARIFICATION','PARTICIPIAL_ATTACHMENT_UNRESOLVED',dict(discourse=self.export()))
            eid=self.resolve('<elided>','agent');verb={'holding':'holds','carrying':'holds','possessing':'has'}
            head,tail=s.split(' ',1);return self.entities[eid]['name']+' '+verb[head.lower()]+' '+tail
        if re.match(r'^(?:is|has|does|lacks|holds|keeps)\b',s,re.I):
            if span.get('attachment')!='PREVIOUS_CLAUSE_SUBJECT':raise Boundary('NEEDS_INPUT_CLARIFICATION','ELISION_WITHOUT_ATTACHMENT')
            eid=self.resolve('<elided>');return self.entities[eid]['name']+' '+s
        return s
    def export(self):
        return dict(version='FRIZZ_DISCOURSE_V04',mention_history=self.mentions,reference_bindings=self.bindings,
            active_referents={k:sorted(v) for k,v in self.active.items()},clause_dependencies=self.dependencies,
            scope_frames=self.scopes,proposition_links=self.links,unresolved_ambiguities=self.ambiguities)
