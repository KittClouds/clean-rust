package main
import c "../src"
import "core:time"
import "core:fmt"
import "core:slice"
sink:u64
timing :: proc(){
 i,a:=cpu()
 time.sleep(time.Second)
 j,b:=cpu()
 if b>a {fmt.eprintfln("busy_basis_points=%d",10000-10000*(j-i)/(b-a))}
 if b<=a||(j-i)*100<(b-a)*85 {fmt.eprintln("QUIET_HOST_BLOCKED");return}
 names:=[4]string{"SHAPLEY","GRAPH","TARGET","MITM"}
 for name,k in names {
  times:[41]int
  for &ns in times {
   start:=time.tick_now()
   for _ in 0..<8 {
    g:=base
    q:=clean
    switch k {
    case 0:sink+=shap().origin_root
    case 1:sink+=c.localize_single_graph_step(&g,pts[:]).origin_root
    case 2:sink+=c.strict_reversible_target_prop(q[:],x[:40],y[:40]).origin_root
    case 3:sink+=c.meet_in_middle_2stage_repair(q[:],x[:40],y[:40]).origin_root
    }
   }
   ns=int(time.duration_nanoseconds(time.tick_since(start)))>>3
  }
  slice.sort(times[:])
  fmt.eprintfln("%s p50_ns=%d p95_ns=%d",name,times[20],times[38])
 }
 k2,c2:=cpu()
 if c2<=b||(k2-j)*100<(c2-b)*85 {fmt.eprintln("QUIET_HOST_BLOCKED")}
}

