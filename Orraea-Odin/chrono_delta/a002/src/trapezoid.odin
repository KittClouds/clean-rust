package chrono_fast

trap_ssm_step_checked :: proc(s:^Trap_State,u,d,lam:i64)->Receipt{
    if d<0||d>512||lam<0||lam>4||s.r_dec<0||s.r_dec>1023||s.r_in<0||s.r_in>3 {return refuse(TRAP_SSM)}
    a:=i128(s.h)*i128(d)+i128(s.r_dec)
    b:=(4-i128(lam))*i128(s.u_prev)+i128(lam)*i128(u)+i128(s.r_in)
    dec,input:=a>>10,b>>2
    next:=i128(s.h)-dec+input
    if !fits(next){return refuse(TRAP_SSM)}
    s^={i64(next),i64(a&1023),i64(b&3),u}
    return seal(TRAP_SSM,0,u64(s.h),u64((s.r_dec<<2)|s.r_in),i64(dec),i64(input))
}

Range :: [2]i64
interval_trap_trajectory_checked :: proc(h_lo,h_hi:i64,ul,uh,d,lam:[]i64,threshold:i64,out:[]Range)->Receipt{
    n:=len(ul)
    if h_lo>h_hi||n<1||n>1024||len(uh)!=n||len(d)!=n||len(lam)!=n||len(out)!=n {return refuse(INTERVAL_TRAJ)}
    low,high:=Trap_State{h=h_lo},Trap_State{h=h_hi}
    scratch:[1024]Range
    hits:=0
    for v,i in ul {
        if v>uh[i] {return refuse(INTERVAL_TRAJ)}
        if i>0 {
            low.r_dec,low.r_in=1023,0
            high.r_dec,high.r_in=0,3
        }
        a:=trap_ssm_step_checked(&low,v,d[i],lam[i])
        b:=trap_ssm_step_checked(&high,uh[i],d[i],lam[i])
        if a.status_u8!=0||b.status_u8!=0 {return refuse(INTERVAL_TRAJ)}
        scratch[i]={low.h,high.h}
        hits+=int(low.h<threshold&&threshold<=high.h)
    }
    copy(out,scratch[:n])
    return seal(INTERVAL_TRAJ,ST_CONTESTED_CLIFF if hits>0 else ST_OK,u64(n),u64(hits),low.h,high.h)
}

