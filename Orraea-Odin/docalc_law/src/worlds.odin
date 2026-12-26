package law
stage :: proc(i,x:int,back:bool)->int{
 if i==0 {return ((x~90)-17)*205&255 if back else ((x*5+17)&255)~90}
 if i==1 {
  a:=(x-41)&255
  return (a>>3|a<<5)&255 if back else ((x<<3|x>>5)+41)&255
 }
 a:=(x-11)*171&255
 return (a>>4|a<<4)&255 if back else ((x>>4|x<<4)*3+11)&255
}
pipe :: proc(t,x:int,b:bool=false)->int{
 a:=node(t)
 if a.tag==0{return x}
 if a.tag==1{return stage(a.l,x,b)}
 if a.tag==2{return pipe(a.l,x,!b)}
 if b{return pipe(a.r,pipe(a.l,x,true),true)}
 return pipe(a.l,pipe(a.r,x))
}
Value :: [64]int
matrices := [2][2][3][4]int{
 {{{1,1,0,1},{1,0,1,1},{2,1,1,1}},{{1,2,0,1},{1,0,-2,1},{3,2,1,1}}},
 {{{2,1,0,3},{1,-2,3,1},{0,2,-1,4}},{{3,2,1,1},{2,0,1,-1},{1,3,2,0}}},
}
lists := [2][3][4]int{{{2,1,2,0},{3,3,4,5},{1,6,0,0}},{{1,7,0,0},{2,8,9,0},{3,10,11,12}}}
perms := [3][8]int{{1,2,0,4,3,6,7,5},{2,0,3,1,5,4,7,6},{7,6,5,4,3,2,1,0}}
nums := [2][3]int{{17,43,99},{201,5,88}}
eval :: proc(t,w,e:int)->Value{
 a:=node(t)
 z:Value
 if a.tag==0 {
  if w==0||w==2 {z[0],z[3]=1,1}
  if w==3 {for i in 0..<8 {z[i]=i}}
  return z
 }
 if a.tag==1 {
  switch w {
  case 0,2:copy(z[:4],matrices[w>>1][e][a.l][:])
  case 1:copy(z[:4],lists[e][a.l][:])
  case 3:copy(z[:8],perms[a.l][:])
  case 5,6:z[0]=nums[e][a.l]
  }
  return z
 }
 x:=eval(a.l,w,e)
 if a.tag==2 {
  switch w {
  case 0:z[0],z[1],z[2],z[3]=x[3],-x[1],-x[2],x[0]
  case 2:z=x;z[1],z[2]=x[2],x[1]
  case 1:z[0]=x[0];for i in 1..=x[0]{z[i]=x[x[0]+1-i]}
  case 3:for i in 0..<8 {z[x[i]]=i}
  case 5:z[0]=(-x[0])&255
  case 6:z[0]=(x[0]+1)&255
  }
  return z
 }
 y:=eval(a.r,w,e)
 switch w {
 case 0,2:
  for i in 0..<4 {j,k:=i&2,i&1;z[i]=x[j]*y[k]+x[j+1]*y[k+2]}
 case 1:z=x;copy(z[1+x[0]:],y[1:1+y[0]]);z[0]+=y[0]
 case 3:for i in 0..<8 {z[i]=x[y[i]]}
 case 5,6:z[0]=(x[0]+y[0])&255
 }
 return z
}
errors :: proc(t,r,w:int)->int{
 n:=0
 if w==4 {for x in 0..<256 {if pipe(t,x)!=pipe(r,x){n+=1}};return n}
 assert(stage_cost(t)<=16&&stage_cost(r)<=16)
 for e in 0..<(1 if w==3 else 2){if eval(t,w,e)!=eval(r,w,e){n+=1}}
 return n
}
probe_world_axioms :: proc(w:int)->int{
 x,y,z,e:=v(0),v(1),v(2),unit()
 lhs:=[11]int{inv(op(x,y)),op(inv(y),inv(x)),inv(inv(x)),op(op(x,y),z),op(x,op(y,z)),op(e,x),op(x,e),inv(e),op(inv(x),x),op(x,inv(x)),op(x,y)}
 m:=0
 for t,i in lhs {if errors(t,apply_rule_root(t,u16(i+1)),w)==0 {m|=1<<uint(i+1)}}
 return m
}
