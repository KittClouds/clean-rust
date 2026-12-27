package main
import s "../src"
import "core:time"
import "core:slice"
import "core:fmt"

sink:u64
exercise :: proc(k,i:int){
 x:=queries[i&63]
 switch k {
 case 0:sink+=s.eval_layer_certified_checked(layer[:],x[:],8).origin_root
 case 1:sink+=s.moe_route_topk_certified(weights[32:],2,x[:],8).origin_root
 case 2:sink+=u64(back(forward(&stack,vectors[i&511]))[0])
 case 3:sink+=s.eval_layer_interval_checked(folded[:],lower[:],upper[:]).origin_root
 case 4:
  tmp:s.Bank
  sink+=s.fold_lora_into_base(base[:],patch[:],lower[:],upper[:],&tmp).origin_root
 case 5:
  t:s.Neuron
  sink+=s.fit_law_mlp_holdout_certified(&train,&targets[0],dict[:],values[:],false,true,&t).origin_root
 }
}
timing :: proc(){
 i,a:=cpu()
 time.sleep(time.Second)
 j,b:=cpu()
 if b<=a||(j-i)*100<(b-a)*85 {fmt.eprintln("QUIET_HOST_BLOCKED");return}
 names:=[6]string{"SWIGLU_16x16_BP","MOE_8E_TOP2","FEISTEL_4BLK_FWD_INV","INTERVAL_PROP_3N","LORA_FOLD","PURSUIT_FIT_128"}
 results:[6][41]int
 for &times,k in results {
  for &ns,t in times {
   start:=time.tick_now()
   for m in 0..<16 {exercise(k,t*16+m)}
   ns=int(time.duration_nanoseconds(time.tick_since(start)))>>4
  }
  slice.sort(times[:])
 }
 time.sleep(time.Second)
 l,d:=cpu()
 if d<=b||(l-j)*100<(d-b)*85 {fmt.eprintln("QUIET_HOST_BLOCKED");return}
 fmt.eprintfln("busy_bp=%d,%d",10000-10000*(j-i)/(b-a),10000-10000*(l-j)/(d-b))
 for t,k in results {fmt.eprintfln("%s p50_ns=%d p95_ns=%d",names[k],t[20],t[38])}
}

