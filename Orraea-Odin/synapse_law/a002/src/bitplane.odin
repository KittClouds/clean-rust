package synapse_a002
import "core:math/bits"

encode_dyadic2_checked :: proc(w:[]int)->(Dyadic2_BP,int){
 if len(w)<1||len(w)>64 {return {},5}
 a:Dyadic2_BP
 for v,i in w {
  if v< -3||v>3 {return {},5}
  m:=u64(1)<<uint(i)
  if v>0 {if v&1!=0 {a.wp0|=m};if v>=2 {a.wp1|=m}}
  if v<0 {if v&1!=0 {a.wn0|=m};if v<= -2 {a.wn1|=m}}
 }
 return a,0
}
encode_int_bitplanes_checked :: proc(x:[]int,w:int)->(Planes,int){
 if len(x)<1||len(x)>64||w!=8&&w!=16 {return {},5}
 lim:=1<<uint(w-1)
 a:=Planes{width=w,dim=len(x)}
 if w==8&&len(x)&7==0 {
  for offset:=0;offset<len(x);offset+=8 {
   word:u64
   #unroll for i in 0..<8 {
    v:=x[offset+i]
    if v< -128||v>127 {return {},6}
    word|=(u64(v)&255)<<uint(i<<3)
   }
   t:=(word~(word>>7))&0x00aa00aa00aa00aa
   word~=t~(t<<7)
   t=(word~(word>>14))&0x0000cccc0000cccc
   word~=t~(t<<14)
   t=(word~(word>>28))&0x00000000f0f0f0f0
   word~=t~(t<<28)
   #unroll for j in 0..<8 {a.p[j]|=((word>>uint(j<<3))&255)<<uint(offset)}
  }
  return a,0
 }
 if w==8 {
  for v,i in x {
   if v< -128||v>127 {return {},6}
   #unroll for j in 0..<8 {a.p[j]|=((u64(v)>>uint(j))&1)<<uint(i)}
  }
  return a,0
 }
 for v,i in x {
  if v< -lim||v>=lim {return {},6}
  #unroll for j in 0..<16 {a.p[j]|=((u64(v)>>uint(j))&1)<<uint(i)}
 }
 return a,0
}
pop :: proc(x:u64)->int{return int(bits.count_ones(x))}
dot_plane_dyadic2 :: proc(d:Dyadic2_BP,p:u64)->int{
 return pop(d.wp0&p)-pop(d.wn0&p)+((pop(d.wp1&p)-pop(d.wn1&p))<<1)
}
dot_dyadic2_exact_bp :: proc(d:Dyadic2_BP,x:^Planes)->int{
 if x.width==8 {
  s:=-dot_plane_dyadic2(d,x.p[7])
  #unroll for j in 0..<7 {s=(s<<1)+dot_plane_dyadic2(d,x.p[6-j])}
  return s
 }
 s:=-dot_plane_dyadic2(d,x.p[x.width-1])
 for j:=x.width-2;j>=0;j-=1 {s=(s<<1)+dot_plane_dyadic2(d,x.p[j])}
 return s
}
scale :: proc(x,m:int)->int {
 switch m {
 case 0:return 0
 case 1:return x
 case -1:return -x
 case 2:return x<<1
 case -2:return -(x<<1)
 case 3:return x+(x<<1)
 case -3:return -x-(x<<1)
 }
 a,b,s:=x,abs(m),0
 for b!=0 {if b&1!=0 {s+=a};a<<=1;b>>=1}
 return -s if m<0 else s
}
valid :: proc(d:Dyadic2_BP,n:int)->bool{
 p:=d.wp0|d.wp1
 q:=d.wn0|d.wn1
 return p&q==0&&(p|q)>>uint(n)==0
}
legal :: proc(t:Neuron,n:int)->bool{
 return t.kind>=0&&t.kind<=3&&(t.kind!=2||t.lo<t.hi)&&t.readout_w>= -32768&&t.readout_w<=32767&&t.bias>= -2147483648&&t.bias<=2147483647&&valid(t.gate,n)&&valid(t.value,n)
}
dead :: proc(t:Neuron)->bool{return t.readout_w==0||t.value==Dyadic2_BP{}&&t.bias==0}
bounds :: proc(d:Dyadic2_BP)->(int,int){
 return pop(d.wn0)+(pop(d.wn1)<<1),pop(d.wp0)+(pop(d.wp1)<<1)
}
decision :: proc(t:Neuron,l,h:int)->int{
 switch t.kind {
 case 0:if l>=t.lo {return 1};if h<t.lo{return 0}
 case 1:if h<t.lo{return 1};if l>=t.lo{return 0}
 case 2:if h<t.lo||l>=t.hi{return 0};if l>=t.lo&&h<t.hi{return 1}
 case 3:if l==h{return l&1}
 }
 return -1
}
eval_swiglu_neuron_certified :: proc(t:Neuron,x:^Planes)->(int,int){
 if dead(t){return 0,0}
 neg,pos:=bounds(t.gate)
 s:=0
 for j:=x.width-1;j>=0;j-=1 {
  v:=dot_plane_dyadic2(t.gate,x.p[j])
  s+=(-v if j==x.width-1 else v)<<uint(j)
  a:=decision(t,s-((neg<<uint(j))-neg),s+((pos<<uint(j))-pos))
  if a==0{return 0,x.width-j}
  if a==1{return scale(dot_dyadic2_exact_bp(t.value,x),t.readout_w)+t.bias,2*x.width-j}
 }
 panic("incomplete gate")
}
eval_layer_certified_checked :: proc(layer:[]Neuron,x:[]int,w:=16)->Receipt{
 p,st:=encode_int_bitplanes_checked(x,w)
 if st!=0{return seal(0,st)}
 if len(layer)>64{return seal(0,5)}
 y,used,hits:=0,0,0
 for t in layer {
  if !legal(t,len(x)){return seal(0,5)}
  v,k:=eval_swiglu_neuron_certified(t,&p)
  y+=v;used+=k;hits+=int(k<2*w)
 }
 return seal(0,0,y,u64(hits),used,(len(layer)*w)<<1,len(layer),w,used)
}




