package synapse_a002

Samples :: [128]Vec
Targets :: [128]int
Column :: [128]int


column :: proc(xs:^Samples,p:Dyadic2_BP)->Column{
 values:Column
 for x,i in xs {
  for a,j in x {values[i]+=scale(a,dot_plane_dyadic2(p,u64(1)<<uint(j)))}
 }
 return values
}
thresholds :: proc(c:^Column)->[dynamic;64]int{
 vals:[dynamic;64]int
 for i:=0;i<128;i+=2 {
  x:=c[i]
  k:=0
  for k<len(vals)&&vals[k]<x {k+=1}
  if k<len(vals)&&vals[k]==x {continue}
  append(&vals,x)
  for j:=len(vals)-1;j>k;j-=1 {vals[j]=vals[j-1]}
  vals[k]=x
 }
 return vals
}
admit :: proc(y,p:^Targets,exact:bool,org:int)->Receipt{
 base,err,bh,nh,gain,dmg,ds,n:=0,0,0,0,0,0,0,0
 for i:=1;i<128;i+=2 {
  a,b:=abs(y[i]),abs(y[i]-p[i])
  base+=a;err+=b;bh+=min(a,16);nh+=min(b,16)
  if p[i]!=0{n+=1}
  ds+=int(a>b)-int(b>a)
  gain+=max(0,a-b);dmg+=max(0,b-a)
 }
 ok:=n>=6&&ds>0&&ds*ds>=9*n&&gain>2*dmg&&4*nh<=3*bh&&10*err<=7*base
 st:=1 if ok else 7
 if exact&&err>0 {st=4}
 return seal(org,st,int(st==1),u64(n),base,err,1)
}
valid_training :: proc(xs:^Samples,y:^Targets,ps:[]Dyadic2_BP)->bool{
 if len(ps)<1||len(ps)>16{return false}
 for p in ps {if !valid(p,4){return false}}
 for row,i in xs {
  if y[i]< -1000000||y[i]>1000000{return false}
  for v in row {if v< -32768||v>32767{return false}}
 }
 return true
}
fit_law_mlp_holdout_certified :: proc(xs:^Samples,y:^Targets,ps,values:[]Dyadic2_BP,band,exact:bool,dst:^Neuron)->Receipt{
 if !valid_training(xs,y,ps)||!valid_training(xs,y,values){return seal(7,5)}

 best:=1<<60
 chosen:Neuron
 prediction:Targets
 for value in values {
 if best==0 {break}
 val:=column(xs,value)

 order:[64]int
 errors:[64]int
 for k in 0..<64 {
  row:=k<<1
  d:=y[row]-scale(val[row],3)
  j:=k
  for j>0&&errors[j-1]>d {
   errors[j],order[j]=errors[j-1],order[j-1]
   j-=1
  }
  errors[j],order[j]=d,row
 }
 for p in ps {
  if best==0 {break}
  c:=column(xs,p)
  cuts:=thresholds(&c)
  for lo,i in cuts {
   for j:=i+1;j<=(len(cuts)-1 if band else i+1);j+=1 {
    if best==0 {break}
    hi:=cuts[j] if band else 0
    residual:[64]int
    count:=0
    cost:=0
    for row,k in order {
     if c[row]<lo||band&&c[row]>=hi {
      cost+=min(16,abs(y[row]))
      if cost>=best {break}
     } else {
      residual[count]=errors[k]
      count+=1
     }
    }
    if count<6||cost>=best {continue}
    bias:=residual[count>>1]
    if !exact {bias=((bias+8)>>4)<<4}
    for d in residual[:count] {
     cost+=min(16,abs(d-bias))
     if cost>=best {break}
    }
    if cost<best {
     best=cost
     chosen={p,value,2 if band else 0,lo,hi,3,bias}
     for v,s in c {prediction[s]=(scale(val[s],3)+bias) if v>=lo&&(!band||v<hi) else 0}
    }
   }
  }
 }
 }
 r:=admit(y,&prediction,exact,7)
 if r.status_u8==1 {dst^=chosen}
 return r
}
fit_2layer_xor_data_driven :: proc(xs:^Samples,y:^Targets,ps:[]Dyadic2_BP,first:^[2]Neuron,last:^Neuron)->Receipt{
 if !valid_training(xs,y,ps)||len(ps)<2{return seal(8,5)}
 best:=1<<60
 choices:[2]Neuron
 prediction:Targets
 for p,i in ps {
  a:=column(xs,p)
  aa:=thresholds(&a)
  for q in ps[i+1:] {
   b:=column(xs,q)
   bb:=thresholds(&b)
   for lo in aa {
    for hi in bb {
     cost:=0
     for s:=0;s<128;s+=2 {
      v:=64 if (a[s]>=lo)!=(b[s]>=hi) else 0
      cost+=min(16,abs(y[s]-v))
     }
     if cost<best {
      best=cost
      choices[0]={p,{},0,lo,0,1,1};choices[1]={q,{},0,hi,0,1,1}
      for s in 0..<128 {prediction[s]=64 if (a[s]>=lo)!=(b[s]>=hi) else 0}
     }
    }
   }
  }
 }
 r:=admit(y,&prediction,false,8)
 if r.status_u8==1 {
  first^=choices
  last^=Neuron{Dyadic2_BP{wp0=3},{},2,1,2,1,64}
 }
 return seal(8,int(r.status_u8),int(r.result_u64),r.aux_u64,int(r.metric_a_i64),int(r.metric_b_i64),3)
}



pursue_residuals :: proc(xs:^Samples,y:^Targets,ps,values:[]Dyadic2_BP,steps:int,dst:^Bank)->Receipt{
 if steps<1||steps>8||!valid_training(xs,y,ps)||!valid_training(xs,y,values){return seal(7,5)}
 residual:=y^
 result:Bank
 base,err:=0,0
 for i:=1;i<128;i+=2 {base+=abs(y[i])}
 err=base
 for _ in 0..<steps {
  t:Neuron
  r:=fit_law_mlp_holdout_certified(xs,&residual,ps,values,false,false,&t)
  if r.status_u8!=ST_EXACT_FIT {break}
  one:=[1]Neuron{t}
  for &x,i in xs {
   v:=eval_layer_certified_checked(one[:],x[:])
   if v.status_u8!=0{return v}
   residual[i]-=int(v.result_u64)
  }
  append(&result,t)
  err=int(r.metric_b_i64)
  if err==0 {break}
 }
 if len(result)==0||err*10>base*7 {return seal(7,ST_CAPACITY_FLOOR,0,0,base,err)}
 dst^=result
 return seal(7,1,len(result),0,base,err,len(result))
}


