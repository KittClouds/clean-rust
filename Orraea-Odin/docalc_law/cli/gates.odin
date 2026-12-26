package main
import l "../src"
import "core:fmt"
import "core:mem"
op :: l.op
inv :: l.inv
Step :: l.Step
Word :: l.Word
Trace :: l.Trace
masks:[7]int
voc:l.Vocab
rs:[dynamic;128]l.Receipt
deep,goal,four,target,mask:int
flat:Trace
ids:=[5]u16{103,100,102,101,3}
branch :: proc(x,y:int)->int{return op(inv(y),inv(op(inv(x),inv(y))))}
term :: proc(t:int){
 a:=l.node(t)
 fmt.printf("%d",a.tag if a.tag!=1 else 4+a.l)
 if a.tag>=2 {term(a.l)}
 if a.tag==3 {term(a.r)}
}
steps :: proc(tr:[]Step){
 fmt.print("[")
 for a,i in tr {if i>0{fmt.print(",")};fmt.printf("[%d,%d]",a.act_id,a.path)}
 fmt.print("]")
}
cert :: proc(t,r,w:int,tr:[]Step,expected:int=0){
 a:=l.verify_certificate(t,r,w,masks[w],tr,voc[:],rs[len(rs)-1])
 assert(int(a.fault_code_u8)==expected)
 append(&rs,a)
 fmt.printf(",[%d,\"",w)
 term(t)
 fmt.print("\",\"")
 term(r)
 fmt.printf("\",%d,%d,%d,",a.fault_code_u8,a.aux_u64,l.errors(t,r,w))
 steps(tr)
 fmt.print("]")
}
proof :: proc(t,r,m:int,w:[]Word=nil)->Trace{
 ok,tr,_:=l.prove_best_first(t,r,m,w,false)
 assert(ok)
 return tr
}
gates :: proc(track,temp:^mem.Tracking_Allocator){
 x,y,z:=l.v(0),l.v(1),l.v(2)
 prev:l.Receipt
 for &m,i in masks {
  m=l.probe_world_axioms(i)
  prev=l.receipt(l.AXIOM_PROBE,i,1,0,l.OK_CERTIFIED,u64(m),11,0,0,prev)
  append(&rs,prev)
 }
 fmt.printf("{{\"masks\":%v,",masks)
 mask=masks[0]&l.MASK_DIRECTED_FILTER
 t,r:=inv(op(inv(x),inv(y))),op(y,x)
 left,right:=op(inv(y),op(y,x)),op(op(x,y),inv(y))
 wt:=[3]int{t,right,left}
 training:[12]Trace
 for a,i in wt {
  tr:=proof(a,r if i==0 else x,mask)
  for j in 0..<4 {training[i*4+j]=tr}
 }
 split:=[4]Trace{training[0],training[0],training[0],training[0]}
 for i in 2..<4 {split[i][1],split[i][2]=split[i][2],split[i][1]}
 raw:=l.mine(split[:],wt[:],nil,mask,true,false)
 merged:=l.mine_words_canonical_hardened(split[:],wt[:],nil,mask)
 assert(len(raw)==0&&len(merged)==1&&merged[0].freq==4)
 polluted:[67]Trace
 copy(polluted[:],training[:])
 for i in 12..<67 {
  polluted[i]=Trace{{4,1},{5,1}} if i<32 else (Trace{{1,1},{2,1}} if i<52 else Trace{{99,1},{99,1}})
 }
 naive:=l.mine_words_naive(polluted[:])
 clean:=l.mine_words_canonical_hardened(training[:],wt[:],nil,mask)
 mined:=l.mine_words_canonical_hardened(polluted[:],wt[:],nil,mask)
 assert(naive[0].word[0].act_id==4&&naive[0].word[1].act_id==5)
 assert(len(mined)==3&&len(clean)==3&&naive[0].freq==20)
 for &c,i in mined {assert(l.same(c.word[:],clean[i].word[:]));append(&voc,c.word)}
 b,c,d:=branch(x,y),branch(y,z),branch(z,x)
 bs:=[3]int{b,c,d}
 round2:[3]Trace
 for a,i in bs {round2[i]=proof(a,l.v(i),mask,voc[:])}
 rec:=l.mine_words_canonical_hardened(round2[:],bs[:],voc[:],mask)
 assert(len(rec)==1)
 append(&voc,rec[0].word)
 short:=proof(t,r,masks[0])
 shortcuts:=[3]Trace{short,short,short}
 alt:=l.mine_words_canonical_hardened(shortcuts[:],wt[:],nil,masks[0])
 assert(len(alt)==1)
 fmt.print("\"shortcut\":")
 steps(alt[0].word[:])
 fmt.print(",\"vocab\":[")
 for &word,i in voc {if i!=0{fmt.print(",")};steps(word[:])}
 fmt.print("],\"split\":[")
 for &tr,i in split {if i!=0{fmt.print(",")};steps(tr[:])}
 val:=[3][2]int{{inv(op(inv(z),inv(x))),op(x,z)},{branch(y,x),y},{branch(z,y),z}}
 candidates:=[5]Word{voc[0],{{8,1}},voc[2],{{4,1},{7,3}},{{5,1},{6,2}}}
 kept:=l.prune_vocab_by_holdout_utility(candidates[:],val[:],mask)
 assert(len(kept)==2&&l.same(kept[0][:],voc[0][:])&&l.same(kept[1][:],voc[2][:]))
 assert(l.term_size(b)==9&&l.stage_cost(b)==3&&l.term_size(x)==1&&l.stage_cost(x)==1)
 fmt.printf("],\"split_counts\":[%d,%d],\"naive_top_freq\":%d,\"kept\":[0,2],\"certs\":[null",len(raw),merged[0].freq,naive[0].freq)
 cert(t,r,0,short[:])
 for &tr,i in training {cert(wt[i>>2],r if i<4 else x,0,tr[:])}
 for &tr,i in round2 {cert(bs[i],l.v(i),0,tr[:])}
 for &tr in split {cert(t,r,0,tr[:])}
 for i in 0..<7 {
  cert(t,r,i,[]Step{{100,1}},2 if i==6 else 0)
  if i==6{continue}
  deny:=2 if i==1||i==2 else 0
  cert(b,x,i,[]Step{{103,1}},deny)
  cert(left,x,i,[]Step{{102,1}},deny)
  cert(right,x,i,[]Step{{101,1}},deny)
  cert(op(op(x,y),inv(x)),y,i,[]Step{{11,1},{5,1},{9,2},{6,1}},2 if i<5 else 0)
 }
 cert(t,r,0,[]Step{{3,1},{3,2},{3,3}},3)
 cert(t,r,0,[]Step{{1,1},{3,3},{3,3}},3)
 cert(b,x,1,[]Step{{103,1}},2)
 cert(t,x,0,[]Step{{100,1}},4)
 deep,goal=op(op(b,c),d),op(op(x,y),z)
 four,target=op(op(b,c),op(d,b)),op(op(x,y),op(z,x))
 i12:=x
 for _ in 0..<12 {i12=inv(i12)}
 u,tr,n:=l.apply_sweep_normalize(i12,[]u16{3},voc[:],masks[1])
 assert(u==x&&n==6)
 cert(i12,x,1,tr[:])
 q,f,k:=l.apply_sweep_normalize(four,ids[:],voc[:],masks[4])
 assert(k==4&&q==target&&len(f)==24)
 flat=f
 cert(four,target,4,flat[:])
 counts:[7][2]int
 for j in 0..<7 {
  src,dst:=deep,goal
  if j<2 {src,dst=op(b,c),op(x,y)}
  sizes:=[7]int{0,4,0,0,3,3,4};nw:=sizes[j]
  ok,path,ex:=l.prove_best_first(src,dst,mask,voc[:nw],j==3||j>=5)
  assert(ok==(j!=2))
  if ok {cert(src,dst,0,path[:])}
  counts[j]={len(path),ex}
 }
 assert(counts[0]==[2]int{10,1070}&&counts[1]==[2]int{2,2}&&counts[5][1]*100<counts[4][1])
 fmt.printf("],\"search\":%v,\"boundaries\":[",counts)
 for i in 0..<5 {
  if i>0 {fmt.print(",")}
  a,h:=l.errors(inv(op(x,y)),op(inv(x),inv(y)),i),l.errors(op(x,y),op(y,x),i)
  assert(a>0&&h>0)
  fmt.printf("[%d,%d]",a,h)
 }
 collisions:=0
 for i:=-8;i<8;i+=1 {if max(0,2*i+4)==max(0,2*i+6){collisions+=1}}
 assert(collisions==6)
 assert(l.compose_path(1<<31,2)==0&&l.get_at_path(inv(x),3)==0)
 cycle:=[1]Word{{{100,1}}}
 assert(l.verify_certificate(x,x,0,mask,[]Step{{100,1}},cycle[:]).fault_code_u8==1)
 assert(l.verify_certificate(b,x,1,4094,[]Step{{103,1}},voc[:]).fault_code_u8==2)
 once:=l.apply_action(i12,{3,1},voc[:],masks[1])
 assert(once!=x&&l.term_size(once)==11)
 for w in 0..<5 {
  ok,_,_:=l.prove_best_first(op(x,y),op(y,x),masks[w],nil,false)
  assert(!ok&&l.audit(op(x,y),op(y,x),w).status==l.REFUSED_UNPROVABLE)
 }
 before:=track.total_allocation_count+temp.total_allocation_count
 for _ in 0..<10000 {
  a,p,h:=l.apply_sweep_normalize(b,ids[:],voc[:],mask)
  assert(h==1&&a==x&&l.verify_certificate(b,x,0,mask,p[:],voc[:]).belnap_u8==1)
 }
 alloc:=track.total_allocation_count+temp.total_allocation_count-before
 assert(alloc==0)
 fmt.printf("],\"collisions\":%d,\"warm_allocs\":%d,\"root\":%d}",collisions,alloc,rs[len(rs)-1].origin_root)
}



