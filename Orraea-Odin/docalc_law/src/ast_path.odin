package law
Stats :: struct {size,pen:int,counts:[3]int}
stats :: proc(t:int)->Stats{
 a:=node(t)
 s:=Stats{size=1}
 if a.tag==1 {s.counts[a.l]=1}
 if a.tag>=2 {
  s=stats(a.l)
  s.size+=1
  if a.tag==2 {s.pen+=3 if node(a.l).tag>=2 else 1}
  else {b:=stats(a.r);s.size+=b.size;s.pen+=b.pen;s.counts+=b.counts}
 }
 return s
}
term_size :: proc(t:int)->int{return stats(t).size}
var_counts3 :: proc(t:int)->[3]int{return stats(t).counts}
stage_cost :: proc(t:int)->int{a:=var_counts3(t);return a[0]+a[1]+a[2]}
inv_depth_penalty :: proc(t:int)->int{return stats(t).pen}
heuristic_dist :: proc(t,rhs:int)->int{
 if t==rhs{return 0}
 a,b:=stats(t),stats(rhs)
 d:=a.counts-b.counts
 return abs(a.size-b.size)*2+(abs(d[0])+abs(d[1])+abs(d[2]))*4+a.pen
}
compose_path :: proc(p,q:u32)->u32{
 if p==0||q==0||path_depth(p)+path_depth(q)>31{return 0}
 d:=uint(path_depth(q))
 return (p<<d)|(q~(1<<d))
}
is_ancestor_path :: proc(a,b:u32)->bool{
 d:=path_depth(b)-path_depth(a)
 return a!=0&&d>=0&&b>>uint(d)==a
}
paths_disjoint :: proc(a,b:u32)->bool{return a!=0&&b!=0&&!is_ancestor_path(a,b)&&!is_ancestor_path(b,a)}
get_at_path :: proc(t:int,p:u32)->int{
 if p==0{return 0}
 i:=t
 for j:=path_depth(p)-1;j>=0;j-=1 {
  a:=node(i)
  if a.tag<2{return 0}
  i=a.l if (p>>uint(j))&1==0 else a.r
 }
 return i
}
set_at_path :: proc(t:int,p:u32,r:int)->int{
 if get_at_path(t,p)==0||r==0{return 0}
 i,z:=p,r
 for i>1 {
  a:=node(get_at_path(t,i>>1))
  if i&1==1 {z=op(a.l,z)} else if a.tag==2 {z=inv(z)} else {z=op(z,a.r)}
  i>>=1
 }
 return z
}
Paths :: [dynamic;128]u32
all_paths :: proc(t:int,out:^Paths,p:u32=1){
 assert(p!=0&&len(out)<128)
 append(out,p)
 a:=node(t)
 if a.tag>=2 {assert(p<1<<31);all_paths(a.l,out,p<<1)}
 if a.tag==3 {all_paths(a.r,out,p<<1|1)}
}
canonicalize_trace :: proc(s:[]Step){
 for i in 1..<len(s){
  for j:=i;j>0&&s[j].path<s[j-1].path&&paths_disjoint(s[j].path,s[j-1].path);j-=1 {s[j],s[j-1]=s[j-1],s[j]}
 }
}
rebase_window :: proc(s:[]Step)->Word{
 if len(s)==0||len(s)>8{return {}}
 p:=s[0].path
 for a in s {if a.path==0{return {}};for !is_ancestor_path(p,a.path){p>>=1}}
 w:Word
 for a in s {d:=uint(path_depth(a.path)-path_depth(p));append(&w,Step{a.act_id,(1<<d)|(a.path&((1<<d)-1))})}
 return w
}
hash_term :: proc(t:int)->u64{
 a:=node(t)
 if a.tag<2{return u64(1+a.tag+a.l)}
 return mix(mix(u64(a.tag),hash_term(a.l)),hash_term(a.r))
}
