package main
import p "../src"
import "core:fmt"

M :: p.Matrix
V :: p.Vec
N :: p.NEG_INF
P :: p.POS_INF
tables:[8]M
rows:[8][32][]i64
em:[64][4]i64
emit:[64][]i64
trap,game,box:p.Model
path:p.Path
rs:[128]p.Receipt
count:int
prev:p.Receipt
record :: proc(r:p.Receipt){
 assert(r.state_epoch==prev.state_epoch+1 && r.origin_root==p.chain(prev.origin_root,r))
 rs[count]=r
 count+=1
 prev=r
}
set :: proc(m:^p.Model,s,a,j:int,r:i64){
 m.edges[s][a][0]={j,r,r}
}
model :: proc(n,a,d:int)->p.Model {
 m:=p.Model{n=n,a=a,d=d}
 for i in 0..<n {for j in 0..<a {for k in 0..<d {m.edges[i][j][k].ns= -1}}}
 return m
}
seed:u64
random :: proc(n:int)->int {
 seed=(seed*1664525+1013904223)&0xffffffff
 return int(seed>>8)%n
}
print_matrix :: proc(tag:string,m:^M,n:int){
 fmt.printf(",\"%s\":[",tag)
 for i in 0..<n {if i>0 {fmt.print(",")};fmt.printf("%v",m[i][:n])}
 fmt.print("]")
}
setup :: proc(){
 for &table,k in tables {for &row,i in table {rows[k][i]=row[:]}}
 for n,k in ([8]int{12,12,12,4,5,16,10,3}) {
  for i in 0..<n {rows[k][i]=tables[k][i][:n]
   for j in 0..<n {
    if k<3 {tables[k][i][j]=i64((i*13+j*7+k*11+i*j)%29-14)}
    if k==3 {tables[k][i][j]=0 if i==j else 5}
    if k==4 || k==7 {tables[k][i][j]=N}
    if k==5 {tables[k][i][j]=i64((i*7+j*11)%21+1)}
   }
  }
 }
 for i in 0..<4 {tables[4][i][i+1]=i64(i+2)}
 tables[4][3][4]=6
 trap=model(6,2,1)
 set(&trap,0,0,1,6);set(&trap,1,0,1,0)
 set(&trap,0,1,3,-2);set(&trap,3,0,2,5);set(&trap,2,0,4,20)
 box=trap
 box.edges[2][0][0]={4,0,40}
 box.edges[5][0][0]={5,-50,50}
 game=model(4,2,2)
 set(&game,0,0,1,18);game.edges[0][0][1]={2,-18,-18}
 set(&game,0,1,3,3);game.edges[0][1][1]={3,4,4}
 for i in 1..<4 {set(&game,i,0,i,3 if i==3 else 0)}
}
noise :: proc(errors:int)->int {
 correct:=0
 for &row,i in em {
  emit[i]=row[:]
  target:=i>>4
  obs:=target
  if i%4==2 && i>>2<errors {obs=(target+1)%4}
  if obs==target {correct+=1}
  for &x,j in row {x=0 if j==obs else 2}
 }
 return correct
}
gates :: proc(){
 out,b,c,d:M
 a:=rows[0][:12]
 tr:=rows[3][:4]
 dag:=rows[4][:5]
 cost:=rows[5][:16]
 small:=rows[7][:3]
 bad:=rows[0][:1]
 z:=trap
 z.lo[0]=17
 record(p.bellman_plan_checked(&z,0,0,nil,0,prev))
 record(p.trop_matpow_max_checked(a,-3,&out,prev))
 z.edges[0][0][0]={1,20,5}
 record(p.bellman_interval_hardened(&z,0,1,prev))
 z=game
 z.edges[0][0][1].lo=N
 set(&z,0,1,3,5)
 z.edges[0][1][1].ns= -1
 record(p.minimax_plan_hardened(&z,0,1,prev))
 z.edges[0][0][1].lo=20
 z.lo[2]=N
 record(p.minimax_plan_hardened(&z,0,1,prev))
 record(p.kleene_star_max_plus_checked(bad,&out,prev))
 record(p.kleene_star_min_plus_checked(bad,&out,prev))
 record(p.karp_max_cycle_mean_exact(bad,prev))
 z=model(3,2,1)
 set(&z,0,0,1,5);set(&z,0,1,2,0)
 z.lo[2]=N;z.hi[2]=100
 record(p.bellman_interval_hardened(&z,0,1,prev))
 record(p.viterbi_decode_checked(tr,nil,nil,prev))
 record(p.bellman_plan_checked(&trap,6,1,path[:1],0,prev))
 record(p.bellman_plan_checked(&trap,0,-1,nil,0,prev))
 record(p.viterbi_decode_checked(tr,a,path[:12],prev))
 p.trop_matmul_max(&tables[0],&tables[1],12,&b)
 p.trop_matmul_max(&b,&tables[2],12,&c)
 p.trop_matmul_max(&tables[1],&tables[2],12,&b)
 p.trop_matmul_max(&tables[0],&b,12,&d)
 assert(c==d)
 record(p.trop_matpow_max_checked(a,32,&out,prev))
 parity(&tables[0],&out,12,32)
 fmt.print("{\"assoc\":true")
 print_matrix("power",&out,12)
 record(p.bellman_plan_checked(&trap,0,3,path[:3],0,prev))
 fmt.printf(",\"plan\":%v",path[:3])
 z=trap
 set(&z,2,0,4,3)
 record(p.bellman_plan_checked(&z,0,3,path[:3],0,prev))
 z=game
 z.d=1
 record(p.bellman_plan_checked(&z,0,4,path[:4],0,prev))
 ambush:=game.edges[0][path[0]][1].lo
 fmt.printf(",\"ambush\":%d",ambush)
 record(p.minimax_plan_hardened(&game,0,4,prev))
 for errors in 15..=16 {
  raw:=noise(errors)
  record(p.viterbi_decode_checked(tr,emit[:],path[:64],prev))
  score:=0
  for i in 0..<64 {if int(path[i])==i>>4 {score+=1}}
  fmt.printf(",\"hmm%d\":[%d,%d,%v]",errors,raw,score,path[:64])
 }
 record(p.viterbi_decode_checked(tr,emit[:6],path[:6],prev))
 tie_row:=[4]i64{}
 tie:=[][]i64{tie_row[:]}
 record(p.viterbi_decode_checked(tr,tie,path[:1],prev))
 record(p.kleene_star_max_plus_checked(dag,&out,prev))
 print_matrix("dag",&out,5)
 record(p.karp_max_cycle_mean_exact(dag,prev))
 dag[2][2]=1
 record(p.kleene_star_max_plus_checked(dag,&out,prev))
 dag[2][2]=N
 small[0][1]=1;small[1][0]=2
 record(p.karp_max_cycle_mean_exact(small,prev))
 small[1][0]=N;small[1][2]=0;small[2][0]= -2
 record(p.karp_max_cycle_mean_exact(small,prev))
 small[2][0]= -1
 record(p.karp_max_cycle_mean_exact(small,prev))
 record(p.kleene_star_min_plus_checked(cost,&out,prev))
 print_matrix("cost",&out,16)
 cost[7][7]= -1
 record(p.kleene_star_min_plus_checked(cost,&out,prev))
 cost[7][7]=i64((7*18)%21+1)
 z=model(1,1,1);set(&z,0,0,0,16)
 for k in ([2]int{0,3}) {record(p.bellman_plan_checked(&z,0,64,path[:64],k,prev))}
 record(p.bellman_interval_hardened(&box,0,3,prev))
 base:=prev
 record(p.forage_pick_highest_voi_edge(&box,0,3,prev))
 i,a0:=int(prev.result_u64>>8),int(prev.result_u64&255)
 z=box
 e:=&z.edges[i][a0][0]
 e.lo=(e.lo+e.hi)>>1;e.hi=e.lo
 record(p.bellman_interval_hardened(&z,0,3,prev))
 seed=17
 for _ in 0..<500 {z=box;z.edges[2][0][0].lo=i64(random(41));z.edges[5][0][0].lo=i64(random(101)-50);enclosed(&z,base,3)}
 z=trap
 state:=0
 greedy:=i64(0)
 for _ in 0..<3 {
  best:=p.Edge{-1,N,N}
  for j in 0..<z.a {
   step:=z.edges[state][j][0]
   if step.ns>=0 && step.lo>best.lo {best=step}
  }
  greedy+=best.lo
  state=best.ns
 }
 fmt.printf(",\"greedy\":%d",greedy)
 z=trap;z.edges[0][1][0].ns= -1
 record(p.bellman_plan_checked(&z,0,3,path[:3],0,prev))
 fmt.printf(",\"cut\":%v",path[:3])
 z.edges[0][0][0].ns= -1
 record(p.bellman_plan_checked(&z,0,3,path[:3],0,prev))
 random_cases()
}

parity :: proc(m,out:^M,n,h:int){
 for j in 0..<n {
  v,w:V
  for i in 0..<n {v[i]=0 if i==j else N}
  for _ in 0..<h {p.trop_matvec_max(m,&v,n,&w);v=w}
  for i in 0..<n {assert(out[i][j]==v[i])}
 }
}
enclosed :: proc(z:^p.Model,r:p.Receipt,h:int){
 x:=p.bellman_plan_checked(z,0,h,path[:h]).metric_b_i64
 assert(r.metric_a_i64<=x && x<=r.metric_b_i64)
}
random_cases :: proc(){
 m:=rows[6][:10]
 out:M
 for k in 0..<6 {
  seed=u64(2026122641+k)
  for row in m {for &x in row {x=i64(random(31)-15);if k%2==0 {x-=15}}}
  record(p.trop_matpow_max_checked(m,16,&out,prev))
  parity(&tables[6],&out,10,16)
  print_matrix(fmt.tprintf("seed%d",k),&out,10)
  record(p.karp_max_cycle_mean_exact(m,prev))
  st:=prev.status_u8
  record(p.kleene_star_max_plus_checked(m,&out,prev))
  assert((st==4)==(prev.status_u8==4))
  z:=model(10,2,1)
  for i in 0..<10 {for a in 0..<2 {
   j:=random(10)
   v:=i64(random(25)-12)
   z.edges[i][a][0]={j,v,v+8}
  }}
  record(p.bellman_interval_hardened(&z,0,8,prev))
  for _ in 0..<100 {
   sample:=z
   for i in 0..<10 {for a in 0..<2 {sample.edges[i][a][0].lo+=i64(random(9))}}
   enclosed(&sample,prev,8)
  }
 }
}
