"""Workbench adapter for the native Library submission contract."""
import json
import subprocess
import queue

REGISTRATION_NAME='orraenix_library_register'
SLUG={'type':'string','pattern':'^[a-zA-Z0-9_.-]{1,64}$','maxLength':64,'minLength':1}
ID={'type':'string','minLength':1,'maxLength':256}
def obj(properties):
    return dict(type='object',required=list(properties),properties=properties,additionalProperties=False)
SCHEMA=obj(dict(operation_id=SLUG,campaign=SLUG,attempt=SLUG,
    status=dict(type='string',enum=['completed','failed','partial','null','aborted','superseded']),
    sources=dict(type='array',minItems=1,maxItems=15,items=obj(dict(local_id=ID,revision_id=ID)))))
TOOL=dict(name=REGISTRATION_NAME,description=(
    'Register proposed scientific run metadata from 1–15 current shared Notebook revisions. '
    'Creates a shared Notebook request and a Library run with linked metadata only. '
    'No promotion or file upload. Keep request JSON within 4096 UTF-8 bytes. '
    'Use a unique operation_id for each batch. Retry identical inputs after uncertain delivery. '
    'Queued means pending automatic retry, never successful registration. Replay identical inputs for status. '
    'Check verified, commit_id, records and sha256. Private or stale inputs are rejected.'),
    inputSchema=SCHEMA,annotations=dict(readOnlyHint=False,destructiveHint=False,openWorldHint=False))
def submit(a):
    if not isinstance(a,dict) or set(a)!=set(SCHEMA['required']) or not isinstance(a.get('operation_id'),str):
        raise ValueError()
    op=a['operation_id']
    text=json.dumps({k:v for k,v in a.items() if k!='operation_id'},ensure_ascii=False,sort_keys=True,separators=(',',':'))
    return dict(name='orraenix_document_publish',arguments=dict(domain='notebook',
        title='Library registration',local_id='library-request-'+op,text=text,
        operation_id=op,shared=True,library_registration=True))

class Governed:
    def __init__(self,base):
        self.base=base
    @property
    def tools(self):
        return {**self.base.tools,REGISTRATION_NAME:TOOL} if 'orraenix_document_publish' in self.base.tools else self.base.tools
    def dispatch(self,method,params):
        if method=='tools/list':
            return {'result':{'tools':list(self.tools.values())}}
        if method!='tools/call':
            return self.base.dispatch(method,params)
        name=params.get('name')
        if name==REGISTRATION_NAME:
            try:
                params=submit(params.get('arguments'))
            except (ValueError,TypeError,RecursionError):
                return {'error':{'code':-32602,'message':'Invalid Library submission'}}
            name=params['name']
        a=params.get('arguments')
        if name not in ('orraenix_document_publish','orraenix_document_patch','orraenix_working_observation','orraenix_annotation_publish') or not isinstance(a,dict) or not a.get('operation_id'):
            return self.base.dispatch(method,params)
        # Only replay the identical native operation. Never infer success from the current head.
        for attempt in range(2):
            try:
                reply=self.base.dispatch(method,params)
            except (OSError,subprocess.SubprocessError,queue.Empty):
                continue
            if reply.get('error',{}).get('code')!=-32000:
                if a.get('library_registration') and not reply.get('error') and not reply.get('result',{}).get('isError'):
                    try:
                        receipt=json.loads(reply['result']['content'][0]['text'])
                        if (receipt.get('state')=='queued' and receipt.get('operation_id')==a['operation_id']
                            and receipt.get('automatic_retry') is True and receipt.get('verified') is False):
                            return reply
                        if receipt['verified'] is not True:
                            raise ValueError()
                    except (ValueError,TypeError,KeyError,IndexError,AttributeError):
                        return {'error':{'code':-32000,'message':'Library commit unconfirmed. Retry the same operation_id.'}}
                return reply
        return {'error':{'code':-32000,'message':'Commit outcome unknown. Retry identical arguments with the same operation_id.'}}
