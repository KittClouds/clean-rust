"""Agent-authored wording notebook, independent of v02 rendering rules.

These are templated/composed agent descriptions, not human-authored validation.
The interpreter must not import this notebook or its meaning ledger.
"""
WORDS={
 'key':[
  ['{a} has got the key','{a} does not have the key'],
  ['The key is held by {a}','The key is not held by {a}'],
  ['{a} is in possession of the key','{a} is without the key'],
  ['{a} still has the key','{a} has no key']],
 'door_open':[
  ['{d} is unobstructed','{d} stays shut'],
  ['{d} is open right now','{d} is still closed'],
  ["{d} isn't closed",'{d} is obstructed'],
  ['It is not true that {d} is blocked','It is not true that {d} is open']],
 'parcel_held':[
  ['The parcel is being carried by {a}','The parcel is not being carried by {a}'],
  ['{a} has the parcel with them',"{a} doesn't have the parcel"],
  ['{a} keeps hold of the parcel','{a} is without the parcel'],
  ['{a} has got the parcel','{a} is not holding the parcel']],
 'delivered':[
  ['{p} has been handed over to its recipient',"{p} hasn't been handed over to its recipient"],
  ['Delivery of {p} is complete','Delivery of {p} is not complete'],
  ['{p} is already delivered','{p} is still undelivered'],
  ['{p} has been successfully delivered','No delivery of {p} has taken place']],
 'permit':[
  ['{a} has approval to move',"{a}'s movement permission is denied"],
  ['Movement is permitted for {a}','Movement is forbidden for {a}'],
  ['{a} has been granted a movement permit','{a} has no approval to move'],
  ['Permission to move is granted to {a}','Permission to move is not granted to {a}']],
 'authenticated':[
  ['{a} is logged in',"{a} isn't logged in"],
  ["{a}'s session is authenticated","{a}'s session is not authenticated"],
  ['{a} is currently logged in','Authentication for {a} is absent'],
  ["{a}'s login is active",'{a} is logged out']],
 'eligible':[
  ['{a} is eligible for a refund',"{a} isn't eligible for a refund"],
  ['Refund eligibility for {a} is confirmed','Refund eligibility for {a} is denied'],
  ['{a} meets refund requirements','{a} fails the refund requirements'],
  ['{a} qualifies','{a} does not qualify']],
 'consent':[
  ['{a} has granted consent','{a} has withheld consent'],
  ['Consent has been given by {a}','Consent has not been given by {a}'],
  ['{a} has agreed to the requested operation','{a} has declined the requested operation'],
  ["{a}'s consent is granted","{a}'s consent is denied"]],
 'refunded':[
  ['A refund has been issued to {a}','No refund has been issued to {a}'],
  ['{a} has received the refund','Refund for {a} is incomplete'],
  ['Refund for {a} is complete','{a} has not received the refund'],
  ['{a} has already been refunded','{a} has never been refunded']],
 'verified':[
  ["{a}'s identity check passed","{a}'s identity check did not pass"],
  ['Verification for {a} is complete','Verification for {a} is incomplete'],
  ['{a} has passed verification','{a} has not passed verification'],
  ['{a} is identity-verified','{a} is not identity-verified']],
}

def wording(slot,value,names,form):
    if slot=='location':
        return [f'{names["a"]} is now at {names["loc"][value]}',
                f'{names["a"]} is currently inside {names["loc"][value]}',
                f'Right now {names["a"]} is in {names["loc"][value]}',
                f'Location of {names["a"]}: {names["loc"][value]}'][form]
    return WORDS[slot][form][0 if value else 1].format(**names)
