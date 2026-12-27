package synapse_a002

Vec :: [4]int
Block :: struct {f1,f2:[2]Neuron}

block_step :: proc(b:Block,x:Vec,back:bool)->(Vec,int){
 y:=x
 for v in x {if v< -32768||v>32767{return {},6}}
 for pass in 0..<2 {
  left:=(pass==0)!=back
  offset:=0 if left else 2
  src:=2-offset
  bp,st:=encode_int_bitplanes_checked(y[src:src+2],16)
  if st!=0 {return {},st}
  for j in 0..<2 {
   t:=b.f1[j] if left else b.f2[j]
   if !legal(t,2) {return {},5}
   d,_:=eval_swiglu_neuron_certified(t,&bp)
   y[offset+j]+= -d if back else d
   if y[offset+j]< -32768||y[offset+j]>32767 {return {},6}
  }
 }
 return y,0
}
block_receipt :: proc(b:Block,x:Vec,dst:^Vec,back:bool)->Receipt{
 y,st:=block_step(b,x,back)
 if st!=0{return seal(4,st)}
 dst^=y
 packed:u64
 for v,i in y {packed|=u64(u16(v))<<uint(i<<4)}
 return seal(4,0,int(packed),0,0,0,4)
}
feistel_block_fwd_16 :: proc(b:Block,x:Vec,dst:^Vec)->Receipt{return block_receipt(b,x,dst,false)}
feistel_block_inv_16 :: proc(b:Block,x:Vec,dst:^Vec)->Receipt{return block_receipt(b,x,dst,true)}

feistel_credit_localize_and_repair_f1 :: proc(stack:^[4]Block,xs,ys:[]Vec)->Receipt{
 if len(xs)!=len(ys)||len(xs)<2 {return seal(5,5)}
 delta:[4]Vec
 bad:[4]bool
 for x,i in xs {
  h,t:[5]Vec
  h[0]=x;t[4]=ys[i]
  st:int
  for j in 0..<4 {
   h[j+1],st=block_step(stack[j],h[j],false)
   if st!=0{return seal(5,st)}
   t[3-j],st=block_step(stack[3-j],t[4-j],true)
   if st!=0{return seal(5,st)}
  }
  for j in 0..<4 {
   if h[j][2]!=t[j][2]||h[j][3]!=t[j][3] {bad[j]=true;continue}
   for k in 0..<2 {
    d:=t[j+1][k]-h[j+1][k]
    if d!=0 {
     if delta[j][k]!=0&&delta[j][k]!=d {bad[j]=true}
     delta[j][k]=d
    }
   }
  }
 }
 found:=-1
 candidate:=stack^
 for j in 0..<4 {
  if bad[j] {continue}
  for k in 0..<2 {
   if delta[j][k]==0||delta[j][1-k]!=0 {continue}
   trial:=stack^
   trial[j].f1[k].bias+=delta[j][k]
   ok:=true
   for x,i in xs {
    y:=x
    for b in trial {
     st:int
     y,st=block_step(b,y,false)
     if st!=0 {ok=false;break}
    }
    if y!=ys[i]{ok=false;break}
   }
   if ok {
    if found>=0{return seal(5,2)}
    candidate=trial;found=(j<<8)|k
   }
  }
 }
 if found<0{return seal(5,4)}
 stack^=candidate
 return seal(5,1,found,0,len(xs),0)
}


