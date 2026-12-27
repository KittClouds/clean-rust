package chrono_fast

Chrono_Delta_Receipt_64 :: struct #align(64) {
    result_u64, aux_u64: u64,
    metric_a_i64, metric_b_i64: i64,
    state_epoch, origin_root: u64,
    status_u8, belnap_u8, organ, rank_r_u8: u8,
    dim_k_u16, flags_u16: u16,
    ops_u32, pad: u32,
}
Receipt :: Chrono_Delta_Receipt_64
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
#assert(offset_of(Receipt,rank_r_u8)==51)
#assert(offset_of(Receipt,dim_k_u16)==52)
#assert(offset_of(Receipt,flags_u16)==54)
#assert(offset_of(Receipt,ops_u32)==56)
#assert(offset_of(Receipt,pad)==60)
ST_OK :: 0
ST_WELDED_EDIT :: 1
ST_CRYOSTASIS_HELD :: 2
ST_SCHUR_THROTTLED :: 3
ST_CONTESTED_CLIFF :: 4
ST_CAPACITY_PRESSURE :: 5
ST_MIMO_KEY_COLLISION :: 6
ST_NON_ORTHOGONAL_MIMO :: 7
ST_REFUSED_INVALID :: 8
BELNAP_UNKNOWN :: 0
BELNAP_TRUE :: 1
BELNAP_FALSE :: 2
BELNAP_CONTESTED :: 3
TRAP_SSM :: 0
ROTATE_LIFT :: 1
PARALLEL_SCAN :: 2
MIMO_DELTA :: 3
COMPLEX_MATRIX :: 4
CRYOSTASIS :: 5
SCHUR_COMPLEX :: 6
INTERVAL_TRAJ :: 7

Trap_State :: struct {h,r_dec,r_in,u_prev:i64}
Gaussian_Monoid_Elem :: struct {q_rot:u8,u_re,u_im:i64}
Elem :: Gaussian_Monoid_Elem
Pair :: [2]i64
Key :: [32]i8
Value :: [8]i64
Matrix :: [8][32]i64
Complex_Mimo_State :: struct {
    S_re,S_im:Matrix,
    dv,shift_k:int,
    frozen:[32]bool,
    susp:[32]u8,
    pending_val:[32]Value,
}
State :: Complex_Mimo_State
fits :: proc(v:i128)->bool {return v>= -(1<<63)&&v<1<<63}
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
seal :: proc(org,st:int,y:=u64(0),aux:=u64(0),a:=i64(0),b:=i64(0),rank:=0,dim:=0,ops:=0,prev:=Receipt{})->Receipt{
    tag:=BELNAP_TRUE
    if st==ST_REFUSED_INVALID {tag=BELNAP_FALSE}
    else if st>=ST_CONTESTED_CLIFF {tag=BELNAP_CONTESTED}
    r:=Receipt{organ=u8(org),status_u8=u8(st),belnap_u8=u8(tag),result_u64=y,aux_u64=aux,metric_a_i64=a,metric_b_i64=b,rank_r_u8=u8(rank),dim_k_u16=u16(dim),ops_u32=u32(ops),state_epoch=prev.state_epoch+1}
    r.origin_root=chain(prev.origin_root,r)
    return r
}
refuse :: proc(org:int)->Receipt {return seal(org,ST_REFUSED_INVALID)}

