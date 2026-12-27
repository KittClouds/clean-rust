package chrono_fast

rshift_sym :: proc(x:i64,sh:uint)->i64 {
    m:=i128(x)
    return i64(-((-m)>>sh)) if m<0 else i64(m>>sh)
}
inside_cone :: proc(a,b:i64)->bool{
    if a< -1024||a>1024||b< -1024||b>1024 {return false}
    det:=a*a+b*b
    trace_q20:=a<<11
    return min(1048576-trace_q20+det,1048576+trace_q20+det,1048576-det)>=65536
}
schur_complex_govern_q10 :: proc(a_q10,b_q10:i64)->Receipt{
    a,b:=a_q10,b_q10
    steps:=0
    for !inside_cone(a,b) {
        a,b=rshift_sym(a,1),rshift_sym(b,1)
        steps+=1
    }
    return seal(SCHUR_COMPLEX,ST_SCHUR_THROTTLED if steps>0 else 0,(u64(u32(a))<<32)|u64(u32(b)),u64(steps),a,b)
}
simulate_complex_q10 :: proc(start:Pair,a,b:i64,ticks:int)->Receipt{
    if ticks<0||ticks>1000000||!inside_cone(a,b){return refuse(SCHUR_COMPLEX)}
    x,y:=start[0],start[1]
    for _ in 0..<ticks {
        u:=i128(a)*i128(x)-i128(b)*i128(y)
        v:=i128(b)*i128(x)+i128(a)*i128(y)
        if !fits(u)||!fits(v){return refuse(SCHUR_COMPLEX)}
        x,y=rshift_sym(i64(u),10),rshift_sym(i64(v),10)
    }
    return seal(SCHUR_COMPLEX,0,max(u64(abs(i128(x))),u64(abs(i128(y)))),0,x,y)
}
