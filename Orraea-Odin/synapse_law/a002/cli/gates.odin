package main
import s "../src"
import "core:fmt"
import "core:mem"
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
bombs :: proc(){
 t:=[1]s.Neuron{{{},axis(1,0),0,0,0,1,0}}
 x:=[1]int{130}
 y:=[1]int{2}
 r:=s.eval_layer_certified_checked(t[:],x[:],8)
 assert(r.status_u8==6);record(r)
 r=s.eval_layer_certified_checked(t[:],x[:],16)
 assert(r.result_u64==130);record(r)
 bad:=[3]int{4,-5,1}
 _,st:=s.encode_dyadic2_checked(bad[:]);assert(st==5);record(s.seal(0,st))
 x[0]=10
 r=s.eval_layer_interval_checked(t[:],x[:],y[:])
 assert(r.status_u8==5&&r.belnap_u8==2);record(r)
 t[0].readout_w=0;t[0].gate=axis(1,0);t[0].lo=5
 r=s.eval_layer_interval_checked(t[:],y[:],x[:])
 assert(r.belnap_u8==1&&r.aux_u64==0);record(r)
 ties:[8]s.Dyadic2_BP
 assert(s.moe_route_topk_certified(ties[:],2,x[:]).result_u64==3)
 x[0]=32768;assert(s.eval_layer_certified_checked(t[:],x[:]).status_u8==6)
}
projections :: proc(){
 for &x in queries {
  bp,st:=s.encode_int_bitplanes_checked(x[:],8);assert(st==0)
  h:u64
  for t in layer {
   v,_:=s.eval_swiglu_neuron_certified(t,&bp)
   h=s.mix(h,u64(v))
  }
  r:=s.eval_layer_certified_checked(layer[:],x[:],8)
  assert(r.status_u8==0)
  r.aux_u64=h;record(r)
  record(s.moe_eval_certified(weights[32:],experts[:],2,x[:],8))
 }
 a,b:[16]int
 a[0]=100
 for i in 0..<16 {a[i]=i*5-32}
 record(s.moe_route_interval_audit(weights[32:],2,a[:],a[:]))
 for i in 0..<16 {a[i]= -127;b[i]=127}
 record(s.moe_route_interval_audit(weights[32:],2,a[:],b[:]))
 for seed in 0..<6 {
  h:u64
  for &x in wide[seed*64:][:64] {
   l,u:=x,x
   for i in 0..<16 {l[i]-=3;u[i]+=3}
   r:=s.eval_layer_certified_checked(layer[:],x[:])
   z:=s.eval_layer_interval_checked(layer[:],l[:],u[:])
   assert(r.status_u8==0&&z.status_u8<=2&&z.metric_a_i64<=i64(r.result_u64)&&i64(r.result_u64)<=z.metric_b_i64)
   h=s.mix(s.mix(s.mix(s.mix(h,r.result_u64),u64(z.metric_a_i64)),u64(z.metric_b_i64)),z.aux_u64)
  }
  record(s.seal(1,0,int(h)))
 }
}
compact :: proc(){
 before:=base
 bloated:[10]s.Neuron
 for i in 0..<4 {bloated[i]=base[0];bloated[i].lo=100+i}
 bloated[4],bloated[5],bloated[6],bloated[7]=base[0],base[1],patch[0],patch[1]
 bloated[8]=base[1];bloated[8].lo=5
 bloated[9]=bloated[8];bloated[9].readout_w= -2
 small:s.Bank
 record(s.compact_law_mlp(bloated[:],lower[:],upper[:],&small))
 record(s.fold_lora_into_base(base[:],patch[:],lower[:],upper[:],&folded))
 assert(len(small)==3&&len(folded)==3)
 for i in 0..<256 {
  x:=[2]int{i%16-8,i/16-8}
  hot:=s.eval_base_plus_lora(base[:],patch[:],x[:])
  f:=s.eval_layer_certified_checked(folded[:],x[:])
  assert(hot.result_u64==f.result_u64&&hot.status_u8==0&&f.status_u8==0)
  if i<200 {
   a:=s.eval_layer_certified_checked(bloated[:],x[:])
   b:=s.eval_layer_certified_checked(small[:],x[:])
   assert(a.result_u64==b.result_u64&&a.result_u64==f.result_u64)
  }
  record(hot)
 }
 assert(base==before)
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
reversible :: proc(){
 h:u64
 ys:[64]s.Vec
 for x,i in vectors[:1000] {
  y:=forward(&stack,x)
  if i<64 {ys[i]=y}
  for a in y {h=s.mix(h,u64(a))}
  assert(back(y)==x)
 }
 record(s.seal(4,0,int(h)))
 broken:=stack
 broken[1].f1[0].bias+=7
 r:=s.feistel_credit_localize_and_repair_f1(&broken,vectors[:64],ys[:])
 assert(r.status_u8==1&&r.result_u64==256&&broken==stack)
 record(r)
 for x in vectors[1000:] {assert(forward(&broken,x)==forward(&stack,x))}
 overflow:=stack[0]
 overflow.f1[0].bias=100
 dest:s.Vec
 refused:=s.feistel_block_fwd_16(overflow,{32767,0,1,0},&dest)
 assert(refused.status_u8==6);record(refused)
}

learning :: proc(){
 for &y,k in targets {
  r:s.Receipt
  first:[2]s.Neuron
  last:[1]s.Neuron
  xor_case:=k>=3&&k<=5
  if xor_case {r=s.fit_2layer_xor_data_driven(&train,&y,dict[:],&first,&last[0])}
  else {r=s.fit_law_mlp_holdout_certified(&train,&y,dict[:],values[:],k==1,k<8,&last[0])}
  h:u64
  if r.status_u8==1 {
   for &x in test {
    z:s.Receipt
    if xor_case {z=s.eval_2layer_mlp_exact(first[:],last[:],x[:])}
    else {z=s.eval_layer_certified_checked(last[:],x[:])}
    assert(z.status_u8==0)
    h=s.mix(h,z.result_u64)
   }
  }
  r.result_u64=h;record(r)
  if k==4 {
   for j in 0..<2 {
    l:=[4]int{4,0,-5,-5}
    u:=[4]int{7,3,5,5}
    if j==1 {l={-6,-6,-5,-5}}
    z:=s.eval_2layer_mlp_interval(first[:],last[:],l[:],u[:])
    assert(z.status_u8==u8(j*2))
    for i in 0..<500 {
     x:=l
     for &a,d in x {a+=int(u64(wide[i%384][d])%u64(u[d]-l[d]+1))}
     v:=s.eval_2layer_mlp_exact(first[:],last[:],x[:])
     assert(i64(v.result_u64)>=z.metric_a_i64&&i64(v.result_u64)<=z.metric_b_i64)
    }
    record(z)
   }
  }
 }
}
gates :: proc(track,temp:^mem.Tracking_Allocator){
 load()
 differential()
 fmt.print("[")
 bombs();projections();compact();reversible();learning();residual_test()
 fmt.println("]")
 start:=track.total_allocation_count+temp.total_allocation_count
 for i in 0..<10000 {for k in 0..<4 {exercise(k,i)}}
 assert(start==track.total_allocation_count+temp.total_allocation_count)
 fmt.eprintfln("warm=10000 alloc=0 sink=%d",sink)
}


residual_test :: proc(){
 y:s.Targets
 for x,i in train {y[i]=64*int(x[0]>=3)-16*int(x[1]>=3)}
 bank:s.Bank
 r:=s.pursue_residuals(&train,&y,dict[:],values[:],2,&bank)
 assert(r.status_u8==1&&len(bank)==2&&r.metric_b_i64==0)
 h:u64
 for &x in test {
  v:=s.eval_layer_certified_checked(bank[:],x[:])
  assert(int(v.result_u64)==64*int(x[0]>=3)-16*int(x[1]>=3))
  h=s.mix(h,v.result_u64)
 }
 r.aux_u64=h;record(r)
 for x,j in train {y[j]=16*int(x[1]>=5)}
 r=s.pursue_residuals(&train,&y,dict[:],values[:],2,&bank)
 assert(r.status_u8==4);record(r)
 for i in 0..<5 {
  for x,j in train {y[j]=targets[8+i*10][j]+int(2*x[0]+x[1]>=3)}
  r=s.pursue_residuals(&train,&y,dict[:],values[:],2,&bank)
  assert(r.status_u8==4&&r.belnap_u8==0);record(r)
 }
}



differential :: proc(){
 state:=u64(20261226)
 for width in 0..<2 {
  w:=8<<uint(width)
  for dim in 1..=64 {
   for trial in 0..<8 {
    x,coeff:[64]int
    direct:[8]int
    routes:[8]s.Dyadic2_BP
    for &v in x[:dim] {
     state=state*6364136223846793005+1
     v=int(state>>uint(64-w))-(1<<uint(w-1))
    }
    for &d,i in routes {
     for &v,j in coeff[:dim] {
      state=state*6364136223846793005+1
      v=int((state>>32)%7)-3
      if trial==0 {v=0}
      direct[i]+=x[j]*v
     }
     d=enc(coeff[:dim])
    }
    r:=s.moe_route_topk_certified(routes[:],2,x[:dim],w)
    mask:u64
    for _,i in direct {
     rank:=0
     for v,j in direct {rank+=int(v>direct[i]||v==direct[i]&&j<i)}
     if rank<2 {mask|=u64(1)<<uint(i)}
    }
    assert(r.status_u8==0&&r.result_u64==mask)
    p,st:=s.encode_int_bitplanes_checked(x[:dim],w)
    assert(st==0)
    for d,i in routes {assert(s.dot_dyadic2_exact_bp(d,&p)==direct[i])}
    x[dim-1]=1<<uint(w-1)
    _,fail:=s.encode_int_bitplanes_checked(x[:dim],w)
    assert(fail==6)
   }
  }
 }
 fmt.eprintln("extra_routes=1024 extra_dots=8192 overflow=1024")
}

