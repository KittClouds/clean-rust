"""Typed lexical leaves and compositional scope, not substring substitution.

Shared lexical semantics are declared rules, not independent verification evidence.
The corpus notebook is deliberately not imported by this module.
"""
import re
from schema import legacy_compiler

LEGACY=legacy_compiler()
RULES=[]

def add(slot,value,kind,expression,object_kind=None):
    RULES.append((f'lexical-{len(RULES)}',slot,value,kind,re.compile(expression,re.I),object_kind))

for slot,value,kind,pattern in LEGACY.PATTERNS:
    # Preserve exact historical leaves without importing their world-construction path.
    RULES.append((f'v02-leaf-{len(RULES)}',slot,value,kind,pattern,'key' if slot=='key' else 'parcel' if slot=='parcel_held' else None))

for slot,positive,negative in [
 ('authenticated',r'is logged in|is currently logged in|is presently logged in|has an active login',r'is logged out|is not logged in|is currently logged out'),
 ('eligible',r'is eligible for a refund|meets (?:the )?refund requirements|qualifies(?: for a refund)?|is entitled to a refund',r'is not eligible for a refund|fails (?:the )?refund requirements|does not qualify(?: for a refund)?'),
 ('consent',r'has granted consent|has agreed to the requested operation|has approved the requested operation',r'has withheld consent|has not granted consent|has not agreed to the requested operation|has not approved the requested operation|has declined the requested operation|has denied consent'),
 ('refunded',r'has received the refund|has already been refunded',r'has not received the refund|has never been refunded'),
 ('verified',r'has passed verification|is identity-verified',r'has not passed verification|is not identity-verified'),
 ('permit',r'has approval to move|has been granted a movement permit',r'has no approval to move'),
 ('key',r'has got the key|is in possession of the key|still has the key',r'is without the key|has no key'),
 ('parcel_held',r'has the parcel with them|keeps hold of the parcel|has got the parcel',r'is without the parcel|is not holding the parcel'),
]:
    add(slot,1,'agent',r'(?P<s>.+?) (?:'+positive+r')')
    add(slot,0,'agent',r'(?P<s>.+?) (?:'+negative+r')')

for slot,value,expression in [
 ('authenticated',1,r"(?P<s>.+?)'s (?:session is authenticated|login is active)"),
 ('authenticated',0,r"(?P<s>.+?)'s session is not authenticated|Authentication for (?P<t>.+?) is absent"),
 ('eligible',1,r'Refund eligibility for (?P<s>.+?) is confirmed'),
 ('eligible',0,r'Refund eligibility for (?P<s>.+?) is denied'),
 ('consent',1,r'Consent has been given by (?P<s>.+?)'),
 ('consent',0,r'Consent has not been given by (?P<s>.+?)'),
 ('consent',1,r"(?P<s>.+?)'s consent is granted"),
 ('consent',0,r"(?P<s>.+?)'s consent is denied"),
 ('refunded',1,r'A refund has been issued to (?P<s>.+?)|Refund for (?P<t>.+?) is complete'),
 ('refunded',0,r'No refund has been issued to (?P<s>.+?)|Refund for (?P<t>.+?) is incomplete'),
 ('verified',1,r"(?P<s>.+?)'s identity check passed|Verification for (?P<t>.+?) is complete"),
 ('verified',0,r"(?P<s>.+?)'s identity check did not pass|Verification for (?P<t>.+?) is incomplete"),
 ('permit',1,r'Movement is permitted for (?P<s>.+?)|Permission to move is granted to (?P<t>.+?)'),
 ('permit',0,r"(?P<s>.+?)'s movement permission is denied|Movement is forbidden for (?P<t>.+?)|Permission to move is not granted to (?P<u>.+?)"),
]:add(slot,value,'agent',expression)

for slot,value,kind,expression in [
 ('key',1,'agent',r'The key is held by (?P<s>.+?)'),('key',0,'agent',r'The key is not held by (?P<s>.+?)'),
 ('parcel_held',1,'agent',r'The parcel is being carried by (?P<s>.+?)'),('parcel_held',0,'agent',r'The parcel is not being carried by (?P<s>.+?)'),
 ('door_open',1,'door',r'(?P<s>.+?) (?:is unobstructed|is open right now|is not closed)'),
 ('door_open',0,'door',r'(?P<s>.+?) (?:stays shut|is still closed|is obstructed)'),
 ('delivered',1,'parcel',r'(?P<s>.+?) (?:has been handed over to its recipient|is already delivered|has been successfully delivered)'),
 ('delivered',0,'parcel',r'(?P<s>.+?) (?:has not been handed over to its recipient|is still undelivered)'),
 ('delivered',1,'parcel',r'Delivery of (?P<s>.+?) is complete'),
 ('delivered',0,'parcel',r'Delivery of (?P<s>.+?) is not complete|No delivery of (?P<t>.+?) has taken place'),
]:add(slot,value,kind,expression)

CONTRACTIONS={"hasn't":'has not',"isn't":'is not',"doesn't":'does not',"aren't":'are not',"haven't":'have not',"didn't":'did not'}
CONTRACTION_RE=re.compile(r"\b(?:hasn't|isn't|doesn't|aren't|haven't|didn't)\b",re.I)
PLURALS={'are':'is','have':'has','hold':'holds','do':'does','stand':'stands','qualify':'qualifies','meet':'meets','fail':'fails','possess':'possesses','lack':'lacks'}
PLURAL_RE=re.compile(r'^(They) (are|have|hold|do|stand|qualify|meet|fail|possess|lack)\b',re.I)
RIGHT_NOW=re.compile(r'^Right now\s+',re.I)
# More specific v03 leaves precede broad historical subject captures.
RULES.sort(key=lambda r:r[0].startswith('v02-leaf'))

def normalize(text):
    text=text.replace('’',"'")
    text=CONTRACTION_RE.sub(lambda m:CONTRACTIONS[m[0].lower()],text)
    text=RIGHT_NOW.sub('',text)
    text=PLURAL_RE.sub(lambda m:m[1]+' '+PLURALS[m[2].lower()],text)
    return text

def atom(raw,lane):
    s=normalize(raw);negation=0;knowledge='KNOWN'
    while s.lower().startswith('it is not true that '):
        negation+=1;s=s[len('it is not true that '):]
        if negation>8:raise ValueError('NEGATION_DEPTH_CAP')
    unknown=re.fullmatch(r'(?:Unknown:|It is unknown whether|No observation establishes whether|We do not know whether|Nobody has established whether) (.+)',s,re.I)
    if unknown:
        if negation:raise ValueError('NEGATED_KNOWLEDGE_UNRESOLVED')
        knowledge='UNKNOWN';s=normalize(unknown[1])
        while s.lower().startswith('it is not true that '):
            negation+=1;s=s[len('it is not true that '):]
            if negation>8:raise ValueError('NEGATION_DEPTH_CAP')
    if re.search(r'\b(?:yesterday|formerly|previously|believes|claims|alleges|reported|may|might|probably|maybe|perhaps|apparently)\b|\brequested\b(?! operation)',s,re.I):return None
    literal=re.fullmatch(r'The ([a-z_]+) value for (.+?) is (true|false|0|1)',s,re.I)
    if literal:
        if literal[1].lower()=='location':raise ValueError('CATEGORICAL_LOCATION_REQUIRES_ENTITY')
        return dict(slot=literal[1].lower(),value=int(literal[3].lower() in ('true','1'))^(negation%2),kind=None,subject=literal[2],object=None,knowledge=knowledge,rule='literal',negation=negation)
    for rule,slot,value,kind,pattern,object_kind in RULES:
        if lane=='planning' and slot in ('authenticated','eligible','consent','refunded','verified'):continue
        if lane=='policy_tools' and slot in ('key','door_open','parcel_held','delivered','permit'):continue
        m=pattern.fullmatch(s)
        if m:
            groups=m.groupdict();subject=next(groups[k] for k in ('s','t','u') if groups.get(k))
            return dict(slot=slot,value=value^(negation%2),kind=kind,subject=subject,object=groups.get('o'),object_kind=object_kind,
                        knowledge=knowledge,rule=rule,negation=negation)
    loc=re.fullmatch(r'(.+?) (?:is now at|is currently inside|is in|is at|is located in|stands in) (.+)',s,re.I)
    if not loc:loc=re.fullmatch(r'Location of (.+?): (.+)',s,re.I)
    if loc and lane=='planning':
        if negation:raise ValueError('NEGATED_CATEGORICAL_LOCATION_NOT_SINGLE_VALUE')
        return dict(slot='location',value=None,kind='agent',subject=loc[1],object=loc[2],knowledge=knowledge,rule='location',negation=negation)
    return None
