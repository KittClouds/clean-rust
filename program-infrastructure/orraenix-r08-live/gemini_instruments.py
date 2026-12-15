import sys,hashlib,json,atexit,importlib.util
from pathlib import Path
D=Path(__file__).parent
W=Path('D:/orraenix-workbench-r02')
S=Path('D:/orraenix-r08-live/foundry')
def load(name):
    spec=importlib.util.spec_from_file_location(name,D/(name+'.py'))
    m=importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m
class Instruments:
    def __init__(self,base,channel):
        self.base=base
        f=load('workbench_fdr11_rc')
        l=load('composed_workbench_loom')
        cfg=json.loads((Path('D:/orraenix-gemini-r01/gemini-agent.json')).read_bytes())
        if channel!='gemini' or cfg['principal']!='orraenix-gemini-agent' or set(cfg['writable'])!={'notebook'}: raise RuntimeError('Unexpected agent')
        self.fc=f.SharedFoundryV11Client(S/'foundry-endpoint.json','remote_scientific_agent')
        self.combo=f.CombinedWorkbenchFdr11(base,self.fc)
        self.tools={t['name']:t for t in self.combo.tools}
        self.loom=l.LoomChildBridge(D/'loom_mcp_server.exe',dict(principal_id=cfg['principal'],channel=channel,domains=cfg['domains'],writable=[],oauth_scopes=['memory:read'],allow_disposable_foundry=False,database_path=cfg['database'].removeprefix('\\\\?\\'),workspace_exe=str(W/'orraenix-workspace.exe'),matrix_descriptors_path=str(D/'raw-tool-descriptors.json')))
        atexit.register(self.loom.kill)
        self.lookup={'orraenix_tools_search','orraenix_tools_describe'}
        for name in self.lookup:
            tool=dict(self.loom.tools_cache[name])
            tool['description']='Loom frozen SDK catalog only. Check tools/list for live availability. '+tool['description']
            self.tools[name]=tool
        self.programs={domain+"_sample":"const rows=await orraenix.recordsList({domain:'"+domain+"',limit:5}); return rows.map(x=>({key:x.key,revision_id:x.revision_id,title:x.title}));" for domain in ('notebook','library') if domain in cfg['domains']}
        self.tools['orraenix_program_run']=dict(name='orraenix_program_run',description='Run a fixed read-only Loom program returning up to five record references and evidence. No arbitrary code. No pagination.',inputSchema={'type':'object','additionalProperties':False,'properties':{'program':{'type':'string','enum':list(self.programs)}},'required':['program']},annotations={'readOnlyHint':True,'openWorldHint':False})
    def dispatch(self,method,params):
        if method=='tools/list':return {'result':{'tools':list(self.tools.values())}}
        if method!='tools/call':return self.base.dispatch(method,params)
        n=params.get('name')
        args=params.get('arguments',{})
        bad={'error':{'code':-32602,'message':'Invalid instrument request'}}
        if not isinstance(n,str) or not isinstance(args,dict):return bad
        try:
            if n in self.combo.foundry_names:
                ep=json.loads((S/'foundry-endpoint.json').read_bytes())
                if ep.get('host')!='127.0.0.1' or Path(ep['tokens_dir']).resolve()!=(S/'tokens').resolve():raise ValueError()
                r=self.combo.handle(dict(method=method,params=params))
                if str(r['result']['structuredContent'].get('error','')).startswith('foundry_host_unreachable'):raise ValueError()
                return {'result':r['result']}
            if n in self.lookup or n=='orraenix_program_run':
                if n=='orraenix_program_run':
                    if set(args)!={'program'} or not isinstance(args['program'],str) or args['program'] not in self.programs:return bad
                    args={'code':self.programs[args['program']]}
                r=self.loom.dispatch(method,dict(name=n,arguments=args))
                return {k:r[k] for k in ('result','error') if k in r}
        except Exception:return {'error':{'code':-32000,'message':'Instrument unavailable'}}
        return self.base.dispatch(method,params)

