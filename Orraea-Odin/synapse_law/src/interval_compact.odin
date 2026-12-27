package synapse

box :: proc(l,h:[]int)->int{
 if len(l)!=len(h)||len(l)<1||len(l)>64{return 5}
 for v,i in l {if v>h[i]{return 5};if v< -32768||h[i]>32767{return 6}}
 return 0
}
dot_interval_exact :: proc(d:Dyadic2_BP,l,h:[]int)->(int,int){
 a,b:=0,0
 for v,i in l {
  m:=u64(1)<<uint(i)
  w:=dot_plane_dyadic2(d,m)
  p,q:=scale(v,w),scale(h[i],w)
  a+=min(p,q);b+=max(p,q)
 }
 return a,b
}
eval_layer_interval_checked :: proc(layer:[]Neuron,l,h:[]int)->Receipt{
 if st:=box(l,h);st!=0{return seal(1,st)}
 if len(layer)>64{return seal(1,5)}
 lo,hi:=0,0
 mask:u64
 for t,i in layer {
  if !legal(t,len(l)){return seal(1,5)}
  if dead(t){continue}
  a,b:=dot_interval_exact(t.gate,l,h)
  g:=decision(t,a,b)
  if g==0{continue}
  c,d:=dot_interval_exact(t.value,l,h)
  p,q:=scale(c,t.readout_w)+t.bias,scale(d,t.readout_w)+t.bias
  if g<0&&(p!=0||q!=0) {mask|=u64(1)<<uint(i);p,q=min(0,p,q),max(0,p,q)}
  lo+=min(p,q);hi+=max(p,q)
 }
 return seal(1,2 if mask!=0 else 0,0,mask,lo,hi,len(layer))
}
eval_2layer_mlp_exact :: proc(first,last:[]Neuron,x:[]int)->Receipt{
 if len(first)>64{return seal(1,5)}
 hidden:[64]int
 for _,i in first {
  r:=eval_layer_certified_checked(first[i:i+1],x)
  if r.status_u8!=0{return r}
  hidden[i]=int(r.result_u64)
 }
 return eval_layer_certified_checked(last,hidden[:len(first)])
}
eval_2layer_mlp_interval :: proc(first,last:[]Neuron,l,h:[]int)->Receipt{
 if len(first)+len(last)>64{return seal(1,5)}
 low,high:[64]int
 mask:u64
 for _,i in first {
  r:=eval_layer_interval_checked(first[i:i+1],l,h)
  if r.status_u8>=5{return r}
  low[i],high[i]=int(r.metric_a_i64),int(r.metric_b_i64)
  mask|=r.aux_u64<<uint(i)
 }
 r:=eval_layer_interval_checked(last,low[:len(first)],high[:len(first)])
 if r.status_u8>=5{return r}
 mask|=r.aux_u64<<uint(len(first))
 return seal(1,2 if mask!=0 else 0,0,mask,int(r.metric_a_i64),int(r.metric_b_i64),len(first)+len(last))
}
compact_law_mlp :: proc(layer:[]Neuron,l,h:[]int,dst:^Bank)->Receipt{
 if st:=box(l,h);st!=0{return seal(6,st)}
 if len(layer)>64{return seal(6,5)}
 out:Bank
 for t in layer {
  if !legal(t,len(l)){return seal(6,5)}
  a,b:=dot_interval_exact(t.gate,l,h)
  if dead(t)||decision(t,a,b)==0{continue}
  merged:=false
  for &u in out {
   if u.gate!=t.gate||u.kind!=t.kind||u.lo!=t.lo||u.hi!=t.hi {continue}
   sign:=1
   if u.value!=t.value {
    v:=t.value
    if u.value!=(Dyadic2_BP{v.wn0,v.wp0,v.wn1,v.wp1}) {continue}
    sign=-1
   }
   m:=u.readout_w+scale(t.readout_w,sign)
   bias:=u.bias+t.bias
   if m==0&&bias!=0||m< -32768||m>32767||bias< -2147483648||bias>2147483647 {continue}
   u.readout_w,u.bias=m,bias
   merged=true;break
  }
  if !merged {append(&out,t)}
 }
 dst^={}
 for t in out {if !dead(t){append(dst,t)}}
 return seal(6,3,len(dst^),0,len(layer),len(dst^))
}
eval_base_plus_lora :: proc(base,patch:[]Neuron,x:[]int)->Receipt{
 a,b:=eval_layer_certified_checked(base,x),eval_layer_certified_checked(patch,x)
 if a.status_u8!=0{return a}
 if b.status_u8!=0{return b}
 return seal(3,0,int(a.result_u64)+int(b.result_u64))
}
fold_lora_into_base :: proc(base,patch:[]Neuron,l,h:[]int,dst:^Bank)->Receipt{
 if len(base)+len(patch)>64{return seal(3,5)}
 all:Bank
 append(&all,..base);append(&all,..patch)
 r:=compact_law_mlp(all[:],l,h,dst)
 return seal(3,int(r.status_u8),int(r.result_u64),0,len(all),len(dst^))
}
