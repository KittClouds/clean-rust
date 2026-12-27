package forage

Forage_Law_Receipt_64 :: struct #align(64) {
 result_u64, aux_u64: u64,
 metric_a_i64, metric_b_i64: i64,
 state_epoch, origin_root: u64,
 status_u8, belnap_u8, organ, flags_u8, pins_quar_u8, active_hits_u8: u8,
 flags_u16: u16,
 ops_u32, pad: u32,
}
Receipt :: Forage_Law_Receipt_64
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
#assert(offset_of(Receipt,flags_u8)==51)
#assert(offset_of(Receipt,pins_quar_u8)==52)
#assert(offset_of(Receipt,active_hits_u8)==53)
#assert(offset_of(Receipt,flags_u16)==54)
#assert(offset_of(Receipt,ops_u32)==56)
#assert(offset_of(Receipt,pad)==60)


mix :: proc(h,v:u64)->u64{
 z:=h~v
 return (z<<23|z>>41)*0x9e3779b97f4a7c15
}
chain :: proc(prev:u64,r:Receipt)->u64{
 a:=r
 a.origin_root=0
 h:=prev
 for x in (cast(^[8]u64)&a)^ {h=mix(h,x)}
 return h
}

ST_OK :: 0
ST_RESOLVED_UNIQUE :: 1
ST_CONTESTED_BUDGET :: 2
ST_OBS_EQUIVALENT :: 3
ST_ALL_REFUTED_NOVEL :: 4
ST_DOMAIN_OVERJAMMED :: 5
ST_INVALID_INPUT :: 6
ST_CUSUM_CALM :: 7
ST_CUSUM_WAKE_DRIFT :: 8
ST_CUSUM_WAKE_FAST :: 9

BELNAP_UNKNOWN :: 0
BELNAP_TRUE :: 1
BELNAP_FALSE :: 2
BELNAP_CONTESTED :: 3

DOMAIN_CHECK :: 0
WEIGHT_POSTERIOR :: 1
COST_MINIMAX_PICK :: 2
FORAGE_SESSION :: 3
PIN_QUARANTINE :: 4
CUSUM_WAKE :: 5
TICKET_SOLVER :: 6
NOISE_AUDIT :: 7

GRAM_C0_HALFSPACE :: 0
GRAM_C1_INTERVAL :: 1
GRAM_C2_PARITY :: 2
GRAM_ADD_PAIR :: 3

ATTENTION :: 0
BOUNDARY :: 1
CREDIT :: 2
HOMEOSTASIS :: 3
HOLO_LAW :: 4
FLAG_NOISY_MODE :: 1
FLAG_COST_AWARE :: 2
FLAG_MEDIAN3_ON :: 4
FLAG_STORM_FILTERED :: 8
MAX_HYPS :: 64
MAX_PROBES :: 128
Atom :: [6]int
Law_Hyp :: struct {a,b:Atom,pair:bool}
Probe_Coord :: struct {x0,x1,ctx,cost:i32}
Options :: struct {budget,min_clean_coords,quar_thresh,pen_q12:int,noisy,use_costs,allow_quarantine:bool}
Ticket :: struct {source,tag:int}
Oracle :: proc(pin,step:int,p:Probe_Coord)->i32
Frame :: struct {
 pred:[MAX_PROBES][MAX_HYPS]int,
 using state:Session_State,
}
Session_State :: struct {
 last:[128][3]int,
 visits,streak:[128]int,
 quar,marked:[128]bool,
 storm:[16]int,
 loss,hits,active,ws:[64]int,
 best,second,total,spent,cost,coords,qcount,flags:int,
 trace:[128]int,
 observations:[128]int,
}
seal :: proc(prev:Receipt,org,st,result,aux,a,b,flags,q,hits,ops:int)->Receipt{
 tag:=1
 if st==2||st==3||st==5 {tag=3}
 if st==4||st==6 {tag=2}
 if st==7 {tag=0}
 r:=Receipt{organ=u8(org),status_u8=u8(st),belnap_u8=u8(tag),result_u64=u64(result),aux_u64=u64(aux),metric_a_i64=i64(a),metric_b_i64=i64(b),flags_u8=u8(flags),pins_quar_u8=u8(q),active_hits_u8=u8(hits),ops_u32=u32(ops),state_epoch=prev.state_epoch+1}
 r.origin_root=chain(prev.origin_root,r)
 return r
}


