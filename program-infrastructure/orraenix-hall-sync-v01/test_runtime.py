from hall_runtime import *
p=ROOT/'test'
db=p/DB.name
save(p/'legacy.json',dict(load(DB.parent/'website-agent.json'),database=str(db)))
runtime=Runtime(Builder(p,p/WING.name,db),p/'legacy.json',None)
try:
 print(runtime.health())
 runtime.verify(runtime.adapter,runtime.active)
finally:runtime.close()
