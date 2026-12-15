"""Local stdio entry point for the existing website-agent scope."""
import sys
from liber import DB, Liber, PREFIX
sys.path.insert(0,"D:/orraenix-hall-v01")
from workbench import NativeClient, serve

class Notebook:
    tools = {}
    def __init__(self,config):
        self.client=NativeClient(DB.parent/"orraenix-workspace.exe",config)

    def dispatch(self,method,params):
        if method=="tools/call":
            if params.get("name") not in {"orraenix_"+x for x in (
                    "record_inspect","record_current","record_history","source_read","document_publish")}:
                return {"error":{"code":-32601,"message":"Unavailable"}}
            params=dict(params,name=params["name"].removeprefix("orraenix_"))
        result=self.client.call(method,params)
        return {k:v for k,v in result.items() if k in ("result","error")}

class Desk(Liber):
    def dispatch(self,method,params):
        if method=="initialize":
            return {"result":{"protocolVersion":"2025-11-25","capabilities":{"tools":{}},
                              "serverInfo":{"name":"Liber Computationis","version":"0.1.0"}}}
        if method=="ping":
            return {"result":{}}
        if method=="tools/list" or (method=="tools/call" and str(params.get("name")).startswith(PREFIX)
                                   and str(params.get("name")) in self.extra):
            return super().dispatch(method,params)
        return {"error":{"code":-32601,"message":"Unavailable"}}

if __name__=="__main__":
    notebook=Notebook(DB.parent/"website-agent.json")
    try:
        serve(Desk(notebook))
    finally:
        notebook.client.close()
