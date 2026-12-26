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
 names:=[6]string{"SCHUR_2D_GOV","JURY_3D_GOV","CONSOLIDATE_12","ADAPT_SCHMITT_300","SPOOF_AUDIT_128","WATCHDOG_128"}
 for name,k in names {
  times:[41]int
  for &ns in times {
   start:=time.tick_now()
   for _ in 0..<8 {
    switch k {
    case 0:m:=c.M2{512,1024,1024,512};sink+=c.schur_govern_gains_v2_q10(&m).origin_root
    case 1:m:=stress;sink+=c.jury_govern_3x3_q10(&m).origin_root
    case 2:q:=bank12;sink+=c.consolidate_transitive_exact(&q).origin_root
    case 3:sink+=c.run_adaptive_schmitt_stream(burst[:],truth[:],64).origin_root
    case 4:q,l:=spoof,spoof_l;sink+=c.verified_holdout_utility_evict(&q,&l).origin_root
    case 5:sink+=c.verify_conservation_watchdog(&spoof,&spoof_l).origin_root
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


