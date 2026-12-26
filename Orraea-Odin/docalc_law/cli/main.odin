package main
import "../cold"
import l "../src"
import "core:os"
import "core:fmt"
import "core:mem"
import "core:slice"
import "core:time"
import win "core:sys/windows"
foreign import kernel32 "system:Kernel32.lib"
@(default_calling_convention="system")
foreign kernel32 {
 GetSystemTimes :: proc(i,k,u:^win.FILETIME)->win.BOOL ---
}
cpu :: proc()->(u64,u64){
 i,k,u:win.FILETIME
 assert(GetSystemTimes(&i,&k,&u)!=false)
 ticks :: proc(t:win.FILETIME)->u64{return u64(t.dwHighDateTime)<<32|u64(t.dwLowDateTime)}
 return ticks(i),ticks(k)+ticks(u)
}
sink:u64
timing :: proc(){
 i,a:=cpu()
 time.sleep(time.Second)
 j,b:=cpu()
 if b<=a||(j-i)*100<(b-a)*85 {fmt.eprintln("QUIET_HOST_BLOCKED");return}
 fmt.eprintfln("preflight_busy_basis_points=%d",10000-(j-i)*10000/(b-a))
 names:=[6]string{"PROBE_7WORLDS","CANON_TRACE","PROVE_3BR_L1_HEU","PROVE_3BR_L2_HEU","SWEEP_DEEP4_XBAR","CERT_VERIFY_24P"}
 i0,a0:=cpu()
 for name,k in names{
  times:[41]int
  for &ns in times {
   start:=time.tick_now()
   for _ in 0..<16 {
    switch k {
    case 0:for w in 0..<7 {sink+=u64(l.probe_world_axioms(w))}
    case 1:tr:=Trace{{1,1},{3,3},{3,2}};l.canonicalize_trace(tr[:]);sink+=u64(tr[1].path)
    case 2,3:ok,_,ex:=l.prove_best_first(deep,goal,mask,voc[:k+1],true);assert(ok);sink+=u64(ex)
    case 4:q,_,_:=l.apply_sweep_normalize(four,ids[:],voc[:],masks[4]);sink+=u64(q)
    case 5:sink+=l.verify_certificate(four,target,4,masks[4],flat[:],voc[:]).origin_root
    }
   }
   ns=int(time.duration_nanoseconds(time.tick_since(start)))>>4
  }
  slice.sort(times[:])
  fmt.eprintfln("%s p50_ns=%d p95_ns=%d",name,times[20],times[38])
 }
 i1,a1:=cpu()
 if a1<=a0||(i1-i0)*100<(a1-a0)*85 {fmt.eprintln("QUIET_HOST_BLOCKED")}
}
main :: proc(){
 track,temp:mem.Tracking_Allocator
 mem.tracking_allocator_init(&track,context.allocator)
 mem.tracking_allocator_init(&temp,context.temp_allocator,context.allocator)
 context.allocator=mem.tracking_allocator(&track)
 context.temp_allocator=mem.tracking_allocator(&temp)
 gates(&track,&temp)
 buf:[8224]u8
 data:=cold.encode(rs[:],buf[:])
 root:=rs[len(rs)-1].origin_root
 mode:=os.args[1] if len(os.args)>1 else ""
 path:="docalc_law_snapshot.bin"
 if mode=="" {assert(os.write_entire_file(path,data)==nil)}
 saved,err:=os.read_entire_file(path,context.allocator)
 assert(err==nil&&slice.equal(saved,data)&&cold.reload(saved,root))
 code:=0
 switch mode {
 case "":
 case "--timing":timing()
 case "--byte-flip":saved[0]~=1;if !cold.reload(saved,root){code=4}
 case "--tamper-sweep":
  missed:=0
  for i in 0..<len(data){
   copy(saved,data)
   saved[i]~=1
   if cold.reload(saved,root){missed+=1}
   if i<len(data)-32 {cold.seal(saved);if cold.reload(saved,root){missed+=1}}
   if cold.reload(data[:i],root){missed+=1}
  }
  fmt.eprintfln("bytes=%d missed=%d",len(data),missed)
  assert(missed==0)
 case:code=2
 }
 delete(saved)
 free_all(context.temp_allocator)
 leaks:=len(track.allocation_map)+len(temp.allocation_map)
 bad:=len(track.bad_free_array)+len(temp.bad_free_array)
 fmt.eprintfln("leaks=%d bad=%d",leaks,bad)
 if leaks+bad!=0{code=3}
 mem.tracking_allocator_destroy(&temp)
 mem.tracking_allocator_destroy(&track)
 os.exit(code)
}



