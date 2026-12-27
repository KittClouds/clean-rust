package synapse_a002

Synapse_Law_Receipt_64 :: struct #align(64) {
 result_u64, aux_u64: u64,
 metric_a_i64, metric_b_i64: i64,
 state_epoch, origin_root: u64,
 status_u8, belnap_u8, organ, bit_w_u8: u8,
 neurons_u16, flags_u16: u16,
 ops_u32, pad: u32,
}
Receipt :: Synapse_Law_Receipt_64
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
#assert(offset_of(Receipt,bit_w_u8)==51)
#assert(offset_of(Receipt,neurons_u16)==52)
#assert(offset_of(Receipt,flags_u16)==54)
#assert(offset_of(Receipt,ops_u32)==56)
#assert(offset_of(Receipt,pad)==60)
ST_OK :: 0
ST_EXACT_FIT :: 1
ST_CONTESTED_CLIFF :: 2
ST_COMPACTED_EXACT :: 3
ST_CAPACITY_FLOOR :: 4
ST_REFUSED_INVALID :: 5
ST_REFUSED_OVERFLOW :: 6
ST_REFUSED_PURE_NOISE :: 7
BELNAP_UNKNOWN :: 0
BELNAP_TRUE :: 1
BELNAP_FALSE :: 2
BELNAP_CONTESTED :: 3
DYADIC2_SWIGLU :: 0
INTERVAL_PROP :: 1
LAW_MOE_ROUTER :: 2
LAW_LORA_FOLD :: 3
FEISTEL_REV :: 4
FEISTEL_CREDIT :: 5
COMPACTION :: 6
PURSUIT_FIT :: 7
XOR_2LAYER :: 8
GATE_C0_GE :: 0
GATE_C0_LT :: 1
GATE_C1_BAND :: 2
GATE_C2_PARITY :: 3

mix :: proc(h,v:u64)->u64 {
 z:=h~v
 return (z<<23|z>>41)*0x9e3779b97f4a7c15
}
chain :: proc(prev:u64,r:Receipt)->u64 {
 a:=r
 a.origin_root=0
 h:=prev
 for x in (cast(^[8]u64)&a)^ {h=mix(h,x)}
 return h
}
seal :: proc(org,st:int,y:=0,aux:=u64(0),a:=0,b:=0,n:=0,bits:=16,ops:=0,prev:=Receipt{})->Receipt {
 tag:=BELNAP_TRUE
 if st==2 {tag=3} else if st==4||st==7 {tag=0} else if st>=5 {tag=2}
 r:=Receipt{organ=u8(org),status_u8=u8(st),belnap_u8=u8(tag),result_u64=u64(y),aux_u64=aux,metric_a_i64=i64(a),metric_b_i64=i64(b),neurons_u16=u16(n),bit_w_u8=u8(bits),ops_u32=u32(ops),state_epoch=prev.state_epoch+1}
 r.origin_root=chain(prev.origin_root,r)
 return r
}

Dyadic2_BP :: struct {wp0,wn0,wp1,wn1:u64}
SwiGLU_Neuron_BP :: struct {gate,value:Dyadic2_BP, kind,lo,hi,readout_w,bias:int}
SwiGLU_Neuron_Ex :: SwiGLU_Neuron_BP
Neuron :: SwiGLU_Neuron_BP
Planes :: struct {p:[16]u64, width,dim:int}
Bank :: [dynamic;64]Neuron


