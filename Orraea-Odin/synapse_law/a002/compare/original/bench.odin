package original
import s "../../../src"
import "core:fmt"

import "core:os"

rs:[dynamic;1024]s.Receipt
weights:[40]s.Dyadic2_BP
queries:[64][16]int
vectors:[1064]s.Vec
wide:[384][16]int
train:s.Samples
test:[64]s.Vec
targets:[138]s.Targets
layer:[16]s.Neuron
experts:[8]s.Bank
stack:[4]s.Block
base,patch:[2]s.Neuron
folded:s.Bank
lower:=[2]int{-16,-16}
upper:=[2]int{16,16}
dict:[5]s.Dyadic2_BP
values:[3]s.Dyadic2_BP

record :: proc(r:s.Receipt){
 a:=r
 if len(rs)>0 {fmt.print(",")}
 a.state_epoch=u64(len(rs)+1)
 a.origin_root=s.chain(rs[len(rs)-1].origin_root if len(rs)>0 else 0,a)
 append(&rs,a)
 fmt.printf("[%d,%d,%d,%d,%d,%d]",a.organ,a.status_u8,a.result_u64,a.aux_u64,a.metric_a_i64,a.metric_b_i64)
}
enc :: proc(xs:[]int)->s.Dyadic2_BP{
 p,st:=s.encode_dyadic2_checked(xs)
 assert(st==0)
 return p
}
axis :: proc(a,b:int,c:=0,d:=0)->s.Dyadic2_BP{
 v:=[4]int{a,b,c,d}
 return enc(v[:])
}
load :: proc(){
 raw,err:=os.read_entire_file("inputs.bin",context.allocator)
 assert(err==nil)
 defer delete(raw)
 src:=(cast([^]i32)raw_data(raw))[:len(raw)>>2]
 pos:=0
 for &w in weights {
  tmp:[16]int
  for &a in tmp {a=int(src[pos]);pos+=1}
  w=enc(tmp[:])
 }
 for &x in queries {for &a in x {a=int(src[pos]);pos+=1}}
 for &x in vectors {for &a in x {a=int(src[pos]);pos+=1}}
 for &x in wide {for &a in x {a=int(src[pos]);pos+=1}}
 for &x in train {for &a in x {a=int(src[pos]);pos+=1}}
 for &x in test {for &a in x {a=int(src[pos]);pos+=1}}
 for &x in targets {for &a in x {a=int(src[pos]);pos+=1}}
 assert(pos==len(src))
 dict={axis(2,1),axis(1,-1),axis(1,1),axis(1,0),axis(0,1)}
 values={dict[0],{},axis(0,0,1,-1)}
 for &t,i in layer {
  kind:=i%3
  t={weights[i],weights[16+i],kind,140 if kind==0 else -80 if kind==1 else -128,128,1,i-8}
  append(&experts[i>>1],t)
 }
 for &b,i in stack {
  b.f1[0]={axis(1,-1),axis(0,1),0,i,0,1,i-1}
  b.f1[1]={axis(1,1),axis(1,0),1,2,0,-1,1}
  b.f2[0]={axis(1,0),axis(0,1),2,-10,10,1,1}
  b.f2[1]={axis(1,1),axis(1,0),3,0,0,1,-1}
 }
 base[0]={axis(1,0),axis(0,1),0,1,0,1,2}
 base[1]={axis(0,1),axis(1,0),1,-1,0,2,0}
 patch[0]=base[0];patch[0].readout_w=2;patch[0].bias=3
 patch[1]={axis(1,-1),axis(1,1),2,-3,4,1,-2}
}
forward :: proc(bs:^[4]s.Block,x:s.Vec)->s.Vec {
 y:=x
 for b in bs^ {r:=s.feistel_block_fwd_16(b,y,&y);assert(r.status_u8==0)}
 return y
}
back :: proc(x:s.Vec)->s.Vec{
 y:=x
 for j in 0..<4 {r:=s.feistel_block_inv_16(stack[3-j],y,&y);assert(r.status_u8==0)}
 return y
}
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

prepare :: proc(){load();r:=s.fold_lora_into_base(base[:],patch[:],lower[:],upper[:],&folded);assert(r.status_u8==3)}

