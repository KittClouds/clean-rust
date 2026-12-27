package forage
Monitor :: struct {mu,fast,slow:int}
step :: proc(m:^Monitor,r:int)->int{
 d:=(abs(clamp(r,-4096,4096))<<8)-m.mu
 m.fast=max(0,m.fast+clamp(d,-3072,3072)-1280)
 m.slow=max(0,m.slow+clamp(d,-1536,1536)-512)
 if m.fast==0&&m.slow==0 {m.mu+=d>>5}
 if m.fast>=9216||m.slow>=6144 {
  st:=ST_CUSUM_WAKE_FAST if m.fast>=9216 else ST_CUSUM_WAKE_DRIFT
  m.fast,m.slow=0,0
  return st
 }
 return ST_CUSUM_CALM
}
cusum_monitor_hardened :: proc(xs:[]int,prev:=Receipt{})->Receipt{
 m:Monitor
 alarms,first,status:=0,-1,ST_CUSUM_CALM
 for x,i in xs {
  s:=step(&m,x)
  if s!=ST_CUSUM_CALM {alarms+=1;status=s;if first<0 {first=i}}
 }
 return seal(prev,CUSUM_WAKE,status,alarms,first,len(xs),m.mu,0,0,0,len(xs))
}
