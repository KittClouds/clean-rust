"""Typed lexical extensions compose with the pinned v03 predicate leaves."""
import re
from grammar import atom,normalize
from propositions import Boundary

def lexical(s,lane,schema):
    s=normalize(s);prefix='';negation=''
    if re.fullmatch(r'.+? has permission|The key is with .+',s,re.I):
        raise Boundary('NEEDS_INPUT_CLARIFICATION','PERMISSION_SCOPE_OR_POSSESSION_MEANING_UNRESOLVED')
    unknown=re.match(r'^(?:Unknown:|It is unknown whether|No observation establishes whether|We do not know whether|Nobody has established whether) (.+)',s,re.I)
    if unknown:prefix=s[:s.index(unknown[1])];s=unknown[1]
    while s.lower().startswith('it is not true that '):negation+='It is not true that ';s=s[20:]
    # Possessive pronouns retain the unresolved owner as a typed argument.
    m=re.match(r'^(her|his|their|its) (.+)',s,re.I)
    if m:s=m[1]+"'s "+m[2]
    s=re.sub(r"^(.+?)'s (consent|login|session) (?:remains|stays) ",r"\1's \2 is ",s,flags=re.I)
    s=re.sub(r"^(.+?)'s (?:login|session) is (?:inactive|not active)$",r"\1 is logged out",s,flags=re.I)
    s=re.sub(r"^(.+?)'s consent has not been granted$",r"\1's consent is denied",s,flags=re.I)
    s=re.sub(r"^(.+?)'s consent (?:is withdrawn|is not granted|is withheld)$",r"\1's consent is denied",s,flags=re.I)
    s=re.sub(r"^(.+?)'s consent has been granted$",r"\1's consent is granted",s,flags=re.I)
    s=re.sub(r"^(.+?)'s consent has been withdrawn$",r"\1's consent is denied",s,flags=re.I)
    # Aspect markers qualify the asserted current state, not a new event.
    s=re.sub(r'\bis (?:still|already)\b','is',s,flags=re.I)
    s=re.sub(r'\bhas already\b','has',s,flags=re.I)
    s=re.sub(r"^(.+?)'s in (.+)$",r"\1 is in \2",s,flags=re.I)
    s=re.sub(r"^(.+?)'s location is (.+)$",r"\1 is in \2",s,flags=re.I)
    m=re.fullmatch(r'(.+?) is where (.+?) is',s,re.I)
    if m and lane=='planning':s=m[2]+' is in '+m[1]
    s=re.sub(r'^(.+?) is (?:standing|currently standing) (?:in|at) (.+)$',r'\1 is in \2',s,flags=re.I)
    m=re.fullmatch(r'(.+?) is (?:standing )?(?:in|at) (.+?) with (?:the )?(?:access )?key',s,re.I)
    if m:
        # "with" does not uniquely establish possession; never silently discard it.
        raise Boundary('NEEDS_INPUT_CLARIFICATION','WITH_KEY_POSSESSION_UNRESOLVED')
    m=re.fullmatch(r'(.+?) (?:picked up|is carrying|is holding) the (key|parcel)',s,re.I)
    if m:
        if m[0].lower().find('picked up')!=-1:
            raise Boundary('UNSUPPORTED_INPUT','PAST_PICKUP_NOT_CURRENT_HOLDING')
        s=m[1]+(' has the key' if m[2].lower()=='key' else ' holds the parcel')
    m=re.fullmatch(r'(.+?) is no longer (undelivered|closed|logged in|logged out|eligible|verified)',s,re.I)
    if m:
        opposites={'undelivered':('delivered','has been delivered'),'closed':('door_open','is open'),
            'logged in':('authenticated','is not logged in'),'logged out':('authenticated','is logged in'),
            'eligible':('eligible','is not eligible'),'verified':('verified','is not verified')}
        slot,phrase=opposites[m[2].lower()]
        if slot not in schema['world']['slots'] or set(schema['world']['domains'][schema['world']['slots'].index(slot)])!={0,1}:
            raise Boundary('UNSUPPORTED_INPUT','COMPLEMENT_REQUIRES_EXHAUSTIVE_BOOLEAN_DOMAIN')
        s=m[1]+' '+phrase
    return atom(prefix+negation+s,lane)
