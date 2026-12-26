package credit

Credit_Law_Receipt_64 :: struct #align(64) {
 result_u64, aux_u64: u64,
 metric_a_i64, metric_b_i64: i64,
 state_epoch, origin_root: u64,
 fault_code_u8, belnap_u8, stage_idx_u8, organ, status, reserved: u8,
 flags_u16: u16,
 ops_u32, pad: u32,
}
Receipt :: Credit_Law_Receipt_64
#assert(size_of(Receipt)==64 && align_of(Receipt)==64)
#assert(offset_of(Receipt,result_u64)==0)
#assert(offset_of(Receipt,aux_u64)==8)
#assert(offset_of(Receipt,metric_a_i64)==16)
#assert(offset_of(Receipt,metric_b_i64)==24)
#assert(offset_of(Receipt,state_epoch)==32)
#assert(offset_of(Receipt,origin_root)==40)
#assert(offset_of(Receipt,fault_code_u8)==48)
#assert(offset_of(Receipt,belnap_u8)==49)
#assert(offset_of(Receipt,stage_idx_u8)==50)
#assert(offset_of(Receipt,organ)==51)
#assert(offset_of(Receipt,status)==52)
#assert(offset_of(Receipt,reserved)==53)
#assert(offset_of(Receipt,flags_u16)==54)
#assert(offset_of(Receipt,ops_u32)==56)
#assert(offset_of(Receipt,pad)==60)
FAULT_NONE_NOISE :: 0
FAULT_LAW_A :: 1
FAULT_LAW_B :: 2
FAULT_BOUNDARY :: 3
FAULT_WIRE_ORDER :: 4
FAULT_CONTESTED :: 5
FAULT_NON_INVERT :: 6
FAULT_COMPOUND :: 7
FAULT_SATURATED :: 8

BELNAP_UNKNOWN :: 0
BELNAP_TRUE :: 1
BELNAP_FALSE :: 2
BELNAP_CONTESTED :: 3

SHAPLEY_EXACT :: 0
GRAPH_1FAULT :: 1
GRAPH_2FAULT :: 2
REV_TARGET_PROP :: 3
REV_MEET_MIDDLE :: 4
HYBRID_CLAMP_TP :: 5
NOISE_AUDIT :: 6
BOUNDARY_REFUSAL :: 7

OK_EXACT :: 0
OK_REPAIRED :: 1
OK_CONTESTED :: 2
OK_NO_FAULT :: 3
REFUSED_NON_INVERT :: 4
REFUSED_SATURATED :: 5

C0_HALFSPACE :: 0
C1_INTERVAL :: 1
C2_PARITY :: 2

BND_B0_AXIS :: 0
BND_B1_OBLIQUE :: 1

MODE_SWITCH :: 0
MODE_ADD :: 1
MODE_CHAIN_AB :: 2
MODE_CHAIN_BA :: 3

STAGE_XOR_ADD :: 0
STAGE_ROT_ADD :: 1
STAGE_MUL_XOR :: 2
STAGE_NIB_ADD :: 3
STAGE_CLAMP :: 4
Law_Atom :: [6]int
Bnd_Atom :: [4]int
Graph_Mode :: int
Graph :: struct {a,b:Law_Atom,bnd:Bnd_Atom,mode:Graph_Mode}
Point :: struct {x,y,ctx,target:int}
Rev_Stage :: [4]int

chain :: proc(prev:u64,r:Receipt)->u64{
 a:=r
 a.origin_root=0
 h:=prev
 for x in (cast(^[8]u64)&a)^ {
  h~=x
  h=(h<<23|h>>41)*0x9e3779b97f4a7c15
 }
 return h
}
seal :: proc(prev:Receipt,organ,fault,tag,status,stage,result,aux,a,b,ops:int)->Receipt{
 r:=Receipt{organ=u8(organ),fault_code_u8=u8(fault),belnap_u8=u8(tag),status=u8(status),stage_idx_u8=u8(stage),result_u64=u64(result),aux_u64=u64(aux),metric_a_i64=i64(a),metric_b_i64=i64(b),ops_u32=u32(ops),state_epoch=prev.state_epoch+1}
 r.origin_root=chain(prev.origin_root,r)
 return r
}
