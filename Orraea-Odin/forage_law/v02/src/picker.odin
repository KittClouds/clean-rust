package forage

pick_probe_v3 :: proc(f:^Frame,pool:[]Probe_Coord,n:int,o:Options,confirm:bool)->(int,int){
 best,num,den,spread:=-1,-1,1,-1
 if confirm {
  for p,i in pool {
   if f.quar[i]||f.visits[i]>0 {continue}
   a:=min(abs(f.pred[i][f.best]),64)
   c:=int(p.cost) if o.use_costs else 1
   if a>0&&a*den>num*c {best,num,den=i,a,c}
  }
  if best>=0{return best,num}
 }
 live:[dynamic;64]int
 for w,h in f.ws[:n] {if w!=0 {append(&live,h)}}
 keys,sums:[128]int
 stamps:[128]int
 for p,i in pool {
  if f.quar[i]{continue}
  lo,hi,mx:=1<<60,-1<<60,0
  for h in live {
   w:=f.ws[h]
   y:=f.pred[i][h]
   slot:=y&127
   for stamps[slot]==i+1&&keys[slot]!=y {slot=(slot+1)&127}
   if stamps[slot]!=i+1 {stamps[slot],keys[slot],sums[slot]=i+1,y,0}
   sums[slot]+=w
   mx=max(mx,sums[slot])
   if w>=4096 {lo=min(lo,y);hi=max(hi,y)}
  }
  s:=max(0,hi-lo)
  a:=f.total-mx
  c:=(int(p.cost) if o.use_costs else 1)*(1+2*f.visits[i])
  if o.noisy {
   a*=clamp(s,1,32)
   b:=f.storm[p.ctx&15]
   if b>=2 {c*=1+8*b}
  }
  lhs,rhs:=i128(a)*i128(den),i128(num)*i128(c)
  if best<0||lhs>rhs||lhs==rhs&&(s>spread||s==spread&&f.visits[i]<f.visits[best]){
   best,num,den,spread=i,a,c,s
  }
 }
 return best,num
}

