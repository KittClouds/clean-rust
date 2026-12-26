package law
import "core:math/bits"
Docalc_Law_Receipt_64 :: struct #align(64) {
 result_u64,aux_u64:u64,
 metric_a_i64,metric_b_i64:i64,
 state_epoch,origin_root:u64,
 world_id_u8,belnap_u8,fault_code_u8,organ,status:u8,
 reserved:u8,flags_u16:u16,ops_u32,pad:u32,
}
Receipt :: Docalc_Law_Receipt_64
#assert(size_of(Receipt)==64 && align_of(Receipt)==64)
#assert(offset_of(Receipt,result_u64)==0)
#assert(offset_of(Receipt,aux_u64)==8)
#assert(offset_of(Receipt,metric_a_i64)==16)
#assert(offset_of(Receipt,metric_b_i64)==24)
#assert(offset_of(Receipt,state_epoch)==32)
#assert(offset_of(Receipt,origin_root)==40)
#assert(offset_of(Receipt,world_id_u8)==48)
#assert(offset_of(Receipt,belnap_u8)==49)
#assert(offset_of(Receipt,fault_code_u8)==50)
#assert(offset_of(Receipt,organ)==51)
#assert(offset_of(Receipt,status)==52)
#assert(offset_of(Receipt,reserved)==53)
#assert(offset_of(Receipt,flags_u16)==54)
#assert(offset_of(Receipt,ops_u32)==56)
#assert(offset_of(Receipt,pad)==60)
BELNAP_UNKNOWN :: 0
BELNAP_TRUE :: 1
BELNAP_FALSE :: 2
BELNAP_CONTESTED :: 3
CERT_OK :: 0
CERT_ERR_BAD_ACTION :: 1
CERT_ERR_AXIOM_DENY :: 2
CERT_ERR_REPLAY_FAIL :: 3
CERT_ERR_RHS_MISMATCH :: 4
AXIOM_PROBE :: 0
WORD_MINE :: 1
CANON_TRACE :: 2
PROVE_SEARCH :: 3
SWEEP_NORM :: 4
CERT_CHECK :: 5
UTILITY_PRUNE :: 6
BOUNDARY_AUDIT :: 7
OK_PROVED :: 0
OK_CERTIFIED :: 1
OK_MINED :: 2
REFUSED_AXIOM :: 3
REFUSED_FORGERY :: 4
REFUSED_UNPROVABLE :: 5
REFUSED_LIMIT :: 6
N_UNIT :: 0
N_VAR :: 1
N_INV :: 2
N_OP :: 3
WORLD_GROUP_SL2Z :: 0
WORLD_LISTS :: 1
WORLD_MAT2X2 :: 2
WORLD_BIJ8 :: 3
WORLD_XBAR_REV_PIPE :: 4
WORLD_ABELIAN_Z256 :: 5
WORLD_TRAP_NON_INV :: 6
INVALID :: 0
R1_ANTI_HOM_FWD :: 1
R2_ANTI_HOM_BWD :: 2
R3_INVOL_ELIM :: 3
R4_ASSOC_R :: 4
R5_ASSOC_L :: 5
R6_UNIT_L_ELIM :: 6
R7_UNIT_R_ELIM :: 7
R8_INV_UNIT :: 8
R9_CANCEL_L :: 9
R10_CANCEL_R :: 10
R11_COMM :: 11
WORD_BASE_ID :: 100
MASK_DIRECTED_FILTER :: 0xffa
Step_Atom :: struct {act_id:u16,path:u32}
Step :: Step_Atom
Trace :: [dynamic;128]Step
Word :: [dynamic;8]Step
Vocab :: [dynamic;16]Word
Term_Node :: struct {tag,l,r:int}
Term_Arena :: struct {nodes:[262144]Term_Node, slots:[524288]int,n:int}
arena:Term_Arena
node :: proc(t:int)->Term_Node{return arena.nodes[t]}
intern :: proc(tag,l,r:int)->int{
 k:=(tag*1000003+l*7919+r*65537)&524287
 z:=Term_Node{tag,l,r}
 for arena.slots[k]!=0 {
  i:=arena.slots[k]
  if node(i)==z {return i}
  k=(k+1)&524287
 }
 assert(arena.n+1<len(arena.nodes))
 arena.n+=1
 arena.nodes[arena.n]=z
 arena.slots[k]=arena.n
 return arena.n
}
unit :: proc()->int{return intern(0,0,0)}
v :: proc(i:int)->int{assert(i>=0&&i<3);return intern(1,i,0)}
inv :: proc(i:int)->int{return intern(2,i,0)}
op :: proc(i,j:int)->int{return intern(3,i,j)}
path_depth :: proc(p:u32)->int{return 31-int(bits.leading_zeros(p))}
mix :: proc(h,x:u64)->u64{return u64(bits.rotate_left(uint(h~x),23))*0x9e3779b97f4a7c15}
chain :: proc(prev:u64,r:Receipt)->u64{
 a:=r
 a.origin_root=0
 h:=prev
 for x in (cast(^[8]u64)&a)^ {h=mix(h,x)}
 return h
}
receipt :: proc(kind,world,belnap,fault,status:int,result,aux:u64,a,b:int,prev:Receipt={})->Receipt{
 r:=Receipt{organ=u8(kind),world_id_u8=u8(world),belnap_u8=u8(belnap),fault_code_u8=u8(fault),status=u8(status),result_u64=result,aux_u64=aux,metric_a_i64=i64(a),metric_b_i64=i64(b),ops_u32=u32(aux),state_epoch=prev.state_epoch+1}
 r.origin_root=chain(prev.origin_root,r)
 return r
}

