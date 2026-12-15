"""Declared relation registry, frozen before independent case construction."""
VERSION = 'SSA02_RELATION_REGISTRY_1'
RELATIONS = {
    'CONSENT': ('agent',), 'IDENTITY_VERIFIED': ('agent',), 'AUTHENTICATED': ('agent',),
    'ELIGIBLE': ('agent',), 'REFUND_COMPLETED': ('agent',), 'HOLDS': ('agent', 'object'),
    'OWNS': ('agent', 'object'), 'AT': ('agent', 'location'), 'OPEN': ('object',),
    'DELIVERED': ('object',), 'PERMITTED': ('agent',), 'REQUESTED': ('agent',),
    'TRANSFERRED': ('agent', 'object', 'recipient'), 'TRUSTS': ('agent', 'recipient'),
    'ADVISES': ('agent', 'recipient'), 'BORROWS': ('agent', 'object', 'lender'),
}
ROLE_TYPES = {
    'agent': ('agent',), 'recipient': ('agent',), 'lender': ('agent',),
    'object': ('object', 'key', 'parcel', 'door'), 'location': ('location',),
}
NON_BANK = ('OWNS', 'TRUSTS', 'ADVISES', 'BORROWS', 'REQUESTED', 'TRANSFERRED')
DEFINITIONS = {
    'OWNS': 'agent has ownership of object; does not assert current possession',
    'TRUSTS': 'agent trusts recipient; does not grant permission or source authority',
    'ADVISES': 'agent gives advice to recipient; does not imply recipient acts on it',
    'BORROWS': 'agent borrows object from lender; acquisition event, not current holding',
    'TRANSFERRED': 'agent transferred object to recipient; not timeless current possession',
    'REQUESTED': 'agent requests the specified topic; does not establish permission or completion',
}
