package homeo

Homeo_Law_Receipt_64 :: struct #align(64) {
 result_u64, aux_u64: u64,
 metric_a_i64, metric_b_i64: i64,
 state_epoch, origin_root: u64,
 status_u8, belnap_u8, role_u8, organ, lifecycle_u8, reserved: u8,
 flags_u16: u16,
 ops_u32, pad: u32,
}
Receipt :: Homeo_Law_Receipt_64
#assert(size_of(Receipt)==64 && align_of(Receipt)==64)
#assert(offset_of(Receipt,result_u64)==0)
#assert(offset_of(Receipt,aux_u64)==8)
#assert(offset_of(Receipt,metric_a_i64)==16)
#assert(offset_of(Receipt,metric_b_i64)==24)
#assert(offset_of(Receipt,state_epoch)==32)
#assert(offset_of(Receipt,origin_root)==40)
#assert(offset_of(Receipt,status_u8)==48)
#assert(offset_of(Receipt,belnap_u8)==49)
#assert(offset_of(Receipt,role_u8)==50)
#assert(offset_of(Receipt,organ)==51)
#assert(offset_of(Receipt,lifecycle_u8)==52)
#assert(offset_of(Receipt,reserved)==53)
#assert(offset_of(Receipt,flags_u16)==54)
#assert(offset_of(Receipt,ops_u32)==56)
#assert(offset_of(Receipt,pad)==60)

ST_OK :: 0
ST_MERGED_CONSOLIDATED :: 1
ST_ANNIHILATED_ZERO_SUM :: 2
ST_SHELTERED_OK :: 3
ST_WOKEN_OK :: 4
ST_EVICTED_OK :: 5
ST_EVICTED_SHELTER_LRU :: 6
ST_EVICTED_SPOOF :: 7
ST_REFUSED_SENTINEL_LOCK :: 8
ST_REFUSED_SENTINEL_QUOTA :: 9
ST_REFUSED_HARD_FULL :: 10
ST_REFUSED_CONSERVATION :: 11
ST_CAPACITY_PRESSURE :: 12
ST_STABILITY_THROTTLED :: 13

BELNAP_UNKNOWN :: 0
BELNAP_TRUE :: 1
BELNAP_FALSE :: 2
BELNAP_CONTESTED :: 3

ROLE_GENERAL :: 0
ROLE_CARRIER :: 1
ROLE_SENTINEL :: 2
ROLE_TRANSIENT :: 3

SENTINEL_CAP :: 0
SCHMITT_HYST :: 1
CONSERVATION_WD :: 2
SCHUR_2D :: 3
JURY_3D :: 4
CONSOLIDATE :: 5
DUAL_TIER_CAP :: 6
SPOOF_AUDIT :: 7
COUPLED_LOOP :: 8

STATE_EMPTY :: 0
STATE_ACTIVE :: 1
STATE_SHELTERED :: 2
STATE_EVICTED :: 3

C0_HALFSPACE :: 0
C1_INTERVAL :: 1
C2_PARITY :: 2
Law_Atom :: [6]int
Sentinel_Probe :: struct {x0,x1,ctx,expected_y:i32}
Slot :: struct {
 law:Law_Atom,
 role,state,utility,last:int,
 probe:Sentinel_Probe,
}
Bank :: struct {
 slots:[16]Slot,
 cap_active,cap_shelter:int,
}
Ledger :: struct {
 n:int,
 points:[128]Sentinel_Probe,
 y,g,e:[128]int,
}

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
seal :: proc(prev:Receipt,org,status,result,aux,a,b:int,ops:int=0,role:int=0,state:int=0)->Receipt{
 tag:=BELNAP_TRUE
 if status>=8&&status<=11 {tag=BELNAP_FALSE}
 if status==12 {tag=BELNAP_CONTESTED}
 r:=Receipt{organ=u8(org),status_u8=u8(status),belnap_u8=u8(tag),role_u8=u8(role),lifecycle_u8=u8(state),result_u64=u64(result),aux_u64=u64(aux),metric_a_i64=i64(a),metric_b_i64=i64(b),ops_u32=u32(ops),state_epoch=prev.state_epoch+1}
 r.origin_root=chain(prev.origin_root,r)
 return r
}
pop :: proc(n:int)->int{
 x,c:=n,0
 for x!=0 {x&=x-1;c+=1}
 return c
}
eval_law :: proc(l:Law_Atom,p:Sentinel_Probe)->int{
 x:=int(p.x0 if l[1]==0 else p.x1)
 switch l[0] {
 case 0:if (x<l[3])==(l[2]==1){return x*l[4]+l[5]}
 case 1:if x>=l[2]&&x<l[3]{return l[4]}
 case 2:if pop(int(p.ctx)&l[2])&1==l[3]{return x*l[4]+l[5]}
 }
 return 0
}
