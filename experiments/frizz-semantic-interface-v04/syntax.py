"""Scope and candidate boundary grammar, kept separate from discourse parsing."""
import re
def goal_body(s):
    m=re.fullmatch(r'(?:The goal is that|The objective is that|Desired outcome:|Our goal:|Our aim:|We need that) (.+)',s,re.I)
    return m[1] if m else None
def reach_goal(s):return re.fullmatch(r'(.+?) (?:needs to reach|must reach|needs to get to|wants to reach) (.+)',s,re.I)
def candidate_text(s):
    m=re.fullmatch(r'Possible actions: (.+)',s,re.I)
    if m:return 'menu',[x.strip() for x in m[1].split(',')]
    if re.match(r'^(?:Consider|Offer|Available option|Option) ',s,re.I):return 'description',re.sub(r'^Option ','Consider ',s,flags=re.I)
    return None,None
def policy_condition(s):
    m=re.fullmatch(r'(.+?) is permitted only if (.+)',s,re.I)
    if m:return dict(label=m[1],body=m[2],direction='NECESSARY')
    m=re.fullmatch(r'If (.+?), (.+?) is permitted',s,re.I)
    if m:return dict(label=m[2],body=m[1],direction='SUFFICIENT')
    return None
