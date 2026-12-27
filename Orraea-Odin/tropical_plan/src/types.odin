package tropical_plan
Tropical_Plan_Receipt_64 :: struct #align(64) {
 result_u64,aux_u64:u64,
 metric_a_i64,metric_b_i64:i64,
 state_epoch,origin_root:u64,
 status_u8,belnap_u8,organ,horizon_u8:u8,
 states_u16,flags_u16:u16,
 ops_u32,pad:u32,
}
Receipt :: Tropical_Plan_Receipt_64
#assert(size_of(Receipt)==64 && align_of(Receipt)==64)
#assert(offset_of(Receipt,result_u64)==0)
#assert(offset_of(Receipt,aux_u64)==8)
#assert(offset_of(Receipt,metric_a_i64)==16)
#assert(offset_of(Receipt,metric_b_i64)==24)
#assert(offset_of(Receipt,state_epoch)==32)
#assert(offset_of(Receipt,origin_root)==40)
#assert(offset_of(Receipt,status_u8)==48)
#assert(offset_of(Receipt,belnap_u8)==49)
#assert(offset_of(Receipt,organ)==50)
#assert(offset_of(Receipt,horizon_u8)==51)
#assert(offset_of(Receipt,states_u16)==52)
#assert(offset_of(Receipt,flags_u16)==54)
#assert(offset_of(Receipt,ops_u32)==56)
#assert(offset_of(Receipt,pad)==60)
ST_OK :: 0
ST_OPTIMAL_UNIQUE :: 1
ST_CONTESTED_TIE :: 2
ST_KLEENE_EXACT :: 3
ST_POSITIVE_CYCLE_WIREHEAD :: 4
ST_NEGATIVE_CYCLE_COST :: 5
ST_ACYCLIC_NO_CYCLE :: 6
ST_UNREACHABLE_GOAL :: 7
ST_REFUSED_INVALID :: 8
BELNAP_UNKNOWN :: 0
BELNAP_TRUE :: 1
BELNAP_FALSE :: 2
BELNAP_CONTESTED :: 3
MATPOW_MAX :: 0
BELLMAN_PLAN :: 1
MINIMAX_GAME :: 2
VITERBI_MIN :: 3
KLEENE_MAX :: 4
KLEENE_MIN :: 5
KARP_EIG :: 6
INTERVAL_BELLMAN :: 7
FORAGE_VOI :: 8
MAX_STATES :: 32
MAX_ACTIONS :: 8
MAX_DISTURB :: 4
MAX_T :: 128
NEG_INF :: -(i64(1)<<50)
POS_INF :: i64(1)<<50
LIMIT :: i64(1)<<30
Vec :: [MAX_STATES]i64
Matrix :: [MAX_STATES]Vec
Rows :: [][]i64
Path :: [MAX_T]u8
Edge :: struct {ns:int, lo,hi:i64}
Model :: struct {
 n,a,d:int,
 edges:[MAX_STATES][MAX_ACTIONS][MAX_DISTURB]Edge,
 lo,hi:Vec,
}
chain :: proc(prev:u64,r:Receipt)->u64 {
 x:=r
 x.origin_root=0
 h:=prev
 for v in (cast(^[8]u64)&x)^ {
  h+=v+0x9e3779b97f4a7c15
  h~=h>>27
  h=(h<<17)|(h>>47)
 }
 return h
}
seal :: proc(prev:Receipt,org,st:int,y:=i64(0),mask:=u64(0),lo:=i64(0),hi:=i64(0),n:=0,t:=0,ops:=0,uncertain:=false)->Receipt{
 tag:=BELNAP_TRUE
 if st==ST_CONTESTED_TIE || uncertain {tag=BELNAP_CONTESTED}
 if st==ST_REFUSED_INVALID || st==ST_UNREACHABLE_GOAL {tag=BELNAP_FALSE}
 if st==ST_ACYCLIC_NO_CYCLE {tag=BELNAP_UNKNOWN}
 r:=Receipt{u64(y),mask,lo,hi,prev.state_epoch+1,0,u8(st),u8(tag),u8(org),u8(t),u16(n),0,u32(ops),0}
 r.origin_root=chain(prev.origin_root,r)
 return r
}
valid :: proc(x:i64)->bool {return x>= -LIMIT && x<=LIMIT}
choice :: proc(mask:u64)->int {
 if mask==0 {return ST_UNREACHABLE_GOAL}
 if mask&(mask-1)!=0 {return ST_CONTESTED_TIE}
 return ST_OPTIMAL_UNIQUE
}
