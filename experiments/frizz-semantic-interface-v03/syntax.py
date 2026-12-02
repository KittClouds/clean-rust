"""Surface segmentation and supported scope operators with exact source offsets."""
import re

def segments(text):
    for sentence in re.finditer(r'[^.!?;\n]+',text):
        raw=sentence.group();start=sentence.start()
        clean=raw.strip();offset=start+len(raw)-len(raw.lstrip())
        # Commas/and inside a menu, explicit plural introduction or subordinate scope
        # are not ordinary assertion conjunctions.
        # Do not silently export a second conjunct out of an unknown, goal,
        # negated or conditional scope. Unsupported compounds remain unresolved.
        protected=re.match(r'^(?:Possible actions:|If |Unknown:|It is unknown whether |No observation establishes whether |We do not know whether |Nobody has established whether |It is not true that |The goal is that |The objective is that |Desired outcome:|Our goal:|Our aim:|We need that )',clean,re.I) or re.fullmatch(r'.+? and .+? are present',clean,re.I) or ' is permitted only if ' in clean.lower()
        pieces=[(offset,clean)] if protected else [(start+m.start(),m.group()) for m in re.finditer(r'[^,]+',raw)]
        for pstart,piece in pieces:
            if protected:subpieces=[(pstart,piece)]
            else:
                subpieces=[];begin=0
                # Bare "yet" is temporal in "has not yet received", not a split.
                for m in re.finditer(r'\s+\b(?:and|but|however)\b\s+',piece,re.I):
                    subpieces.append((pstart+begin,piece[begin:m.start()]));begin=m.end()
                subpieces.append((pstart+begin,piece[begin:]))
            for qstart,q in subpieces:
                s=q.strip();qstart+=len(q)-len(q.lstrip())
                m=re.match(r'^(?:and|but|yet|however)\s+',s,re.I)
                if m:qstart+=m.end();s=s[m.end():]
                if s:yield dict(start=qstart,end=qstart+len(s),quote=s)

def goal_body(s):
    m=re.fullmatch(r'(?:The goal is that|The objective is that|Desired outcome:|Our goal:|Our aim:|We need that) (.+)',s,re.I)
    if m:return m[1]
    return None

def reach_goal(s):return re.fullmatch(r'(.+?) (?:needs to reach|must reach) (.+)',s,re.I)

def candidate_text(s):
    menu=re.fullmatch(r'Possible actions: (.+)',s,re.I)
    if menu:return 'menu',[x.strip() for x in menu[1].split(',')]
    if re.match(r'^(?:Consider|Offer|Available option|Option) ',s,re.I):
        return 'description',re.sub(r'^Option ','Consider ',s,flags=re.I)
    return None,None

def policy_condition(s):
    m=re.fullmatch(r'(.+?) is permitted only if (.+)',s,re.I)
    if m:return dict(label=m[1],body=m[2],direction='NECESSARY')
    m=re.fullmatch(r'If (.+?), (.+?) is permitted',s,re.I)
    if m:return dict(label=m[2],body=m[1],direction='SUFFICIENT')
    return None
