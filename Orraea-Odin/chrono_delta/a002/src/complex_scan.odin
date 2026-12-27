package chrono_fast
import "core:thread"
import "core:sync"

Wide :: [2]i128
turn :: proc(z:Wide,q:u8)->Wide{
    x,y:=z[0],z[1]
    switch q&3 {
    case 1:return {-y,x}
    case 2:return {-x,-y}
    case 3:return {y,-x}
    }
    return z
}
nearest :: proc(x:i128,p:uint)->i128{
    v:=(abs(x)+(1<<(p-1)))>>p
    return -v if x<0 else v
}
shear :: proc(z:Wide,p:uint,back:bool)->Wide{
    x,y:=z[0],z[1]
    a:=nearest(y,p)
    x+=a if back else -a
    b:=nearest(x,p-1)-nearest(x,p+p+p-1)+nearest(x,p+p+p+p+p-1)
    y+= -b if back else b
    c:=nearest(y,p)
    x+=c if back else -c
    return {x,y}
}
Token :: struct {step:Elem, p:int, lift:bool}
transform :: proc(z:Pair,t:Token,back:bool)->(Pair,bool){
    if t.step.q_rot>3||t.lift&&(t.p<2||t.p>8) {return {},false}
    limit :: 1<<58
    if z[0]>= -limit&&z[0]<=limit&&z[1]>= -limit&&z[1]<=limit&&
       t.step.u_re>= -limit&&t.step.u_re<=limit&&t.step.u_im>= -limit&&t.step.u_im<=limit {
        return small_transform(z,t,back),true
    }
    w:=Wide{i128(z[0]),i128(z[1])}
    u:=Wide{i128(t.step.u_re),i128(t.step.u_im)}
    if back {
        w-=u
        if t.lift {w=shear(w,uint(t.p),true)}
        w=turn(w,4-t.step.q_rot)
    } else {
        w=turn(w,t.step.q_rot)
        if t.lift {w=shear(w,uint(t.p),false)}
        w+=u
    }
    if !fits(w[0])||!fits(w[1]) {return {},false}
    return {i64(w[0]),i64(w[1])},true
}
apply :: proc(z:^Pair,t:Token,back:bool)->Receipt{
    next,ok:=transform(z^,t,back)
    if !ok{return refuse(ROTATE_LIFT)}
    z^=next
    return seal(ROTATE_LIFT,0,mix(u64(z[0]),u64(z[1])),0,z[0],z[1])
}
complex_quarter_rot_fwd :: proc(z:^Pair,q:u8)->Receipt{return apply(z,{step={q_rot=q}},false)}
complex_quarter_rot_inv :: proc(z:^Pair,q:u8)->Receipt{return apply(z,{step={q_rot=q}},true)}
rotate_lift_o6_fwd_checked :: proc(z:^Pair,p:int)->Receipt{return apply(z,{p=p,lift=true},false)}
rotate_lift_o6_inv_checked :: proc(z:^Pair,p:int)->Receipt{return apply(z,{p=p,lift=true},true)}
token_dep_complex_step_fwd :: proc(z:^Pair,t:Token)->Receipt{return apply(z,t,false)}
token_dep_complex_step_inv :: proc(z:^Pair,t:Token)->Receipt{return apply(z,t,true)}

monoid_compose :: proc(first,second:Elem)->(Elem,bool){
    q:=second.q_rot
    x,y:=i128(first.u_re),i128(first.u_im)
    if q&1!=0 {x,y= -y,x}
    if q&2!=0 {x,y= -x,-y}
    v:=Wide{x,y}
    v[0]+=i128(second.u_re);v[1]+=i128(second.u_im)
    if first.q_rot>3||second.q_rot>3||!fits(v[0])||!fits(v[1]){return {},false}
    return {(first.q_rot+second.q_rot)&3,i64(v[0]),i64(v[1])},true
}
scan_sequential :: proc(xs,dst:[]Elem)->Receipt{
    if len(xs)==0||len(xs)>1024||len(xs)!=len(dst){return refuse(PARALLEL_SCAN)}
    scratch:[1024]Elem = ---
    acc:Elem
    for x,i in xs {
        ok:bool
        acc,ok=monoid_compose(acc,x)
        if !ok{return refuse(PARALLEL_SCAN)}
        scratch[i]=acc
    }
    copy(dst,scratch[:len(xs)])
    return seal(PARALLEL_SCAN,0,u64(len(xs)),0,acc.u_re,acc.u_im)
}

round_small :: #force_inline proc(x:i64,p:uint)->i64{
    v:=(abs(x)+(1<<(p-1)))>>p
    return -v if x<0 else v
}
small_transform :: proc(z:Pair,t:Token,back:bool)->Pair{
    w:=z
    u:=Pair{t.step.u_re,t.step.u_im}
    if back {w-=u}
    else {w=turn_small(w,t.step.q_rot)}
    if t.lift {
        p:=uint(t.p)
        x,y:=w[0],w[1]
        a:=round_small(y,p)
        x+=a if back else -a
        b:=round_small(x,p-1)-round_small(x,3*p-1)+round_small(x,5*p-1)
        y+= -b if back else b
        c:=round_small(y,p)
        x+=c if back else -c
        w={x,y}
    }
    if back {return turn_small(w,4-t.step.q_rot)}
    return w+u
}
turn_small :: proc(z:Pair,q:u8)->Pair{
    switch q&3 {
    case 1:return {-z[1],z[0]}
    case 2:return -z
    case 3:return {z[1],-z[0]}
    }
    return z
}

Scan_Pool :: struct {
    ready,left_done,finished:sync.Atomic_Sema,
    worker:^thread.Thread,
    quit:bool,
    left:Elem,
    size:int,
    input:[]Elem,
    data:[1024]Elem,
    failed:bool,
}
subtree :: proc(pool:^Scan_Pool,right:bool)->bool{
    n:=pool.size>>1
    base:=n if right else 0
    a:=pool.data[base:base+n]
    failed:=false
    for stride:=2;stride<=n;stride<<=1 {
        for r:=stride-1;r<n;r+=stride {
            v,ok:=monoid_compose(a[r-(stride>>1)],a[r])
            failed=failed||!ok
            a[r]=v
        }
    }
    if right {
        await_token(&pool.left_done)
        _,ok:=monoid_compose(pool.left,a[n-1])
        failed=failed||!ok
        a[n-1]=pool.left
    } else {
        pool.left=a[n-1]
        sync.atomic_sema_post(&pool.left_done)
        a[n-1]={}
    }
    for stride:=n;stride>=2;stride>>=1 {
        for r:=stride-1;r<n;r+=stride {
            l:=r-(stride>>1)
            prefix:=a[r]
            v,ok:=monoid_compose(prefix,a[l])
            failed=failed||!ok
            a[l],a[r]=prefix,v
        }
    }
    for i in 0..<min(n,len(pool.input)-base) {
        v,ok:=monoid_compose(a[i],pool.input[base+i])
        failed=failed||!ok
        a[i]=v
    }
    return failed
}
worker_loop :: proc(pool:^Scan_Pool){
    for {
        await_token(&pool.ready)
        if pool.quit {return}
        pool.failed=subtree(pool,true)
        sync.atomic_sema_post(&pool.finished)
    }
}
open_scan :: proc(pool:^Scan_Pool)->bool{
    if pool.worker!=nil {return false}
    pool.quit=false
    pool.worker=thread.create_and_start_with_poly_data(pool,worker_loop)
    return pool.worker!=nil
}
close_scan :: proc(pool:^Scan_Pool){
    if pool.worker==nil{return}
    pool.quit=true
    sync.atomic_sema_post(&pool.ready)
    thread.join(pool.worker)
    thread.destroy(pool.worker)
    pool.worker=nil
}
scan_reused :: proc(pool:^Scan_Pool,xs,dst:[]Elem)->Receipt{
    n:=len(xs)
    if pool.worker==nil||n==0||n>1024||len(dst)!=n{return refuse(PARALLEL_SCAN)}
    if n==1 {
        if xs[0].q_rot>3{return refuse(PARALLEL_SCAN)}
        dst[0]=xs[0]
        return seal(PARALLEL_SCAN,0,1,0,dst[0].u_re,dst[0].u_im,ops=1)
    }
    depth:=0
    pool.size=1
    for pool.size<n {pool.size<<=1;depth+=1}
    pool.input=xs
    copy(pool.data[:n],xs)
    for i in n..<pool.size {pool.data[i]={}}
    sync.atomic_sema_post(&pool.ready)
    failed:=subtree(pool,false)
    await_token(&pool.finished)
    pool.input=nil
    if failed||pool.failed{return refuse(PARALLEL_SCAN)}
    copy(dst,pool.data[:n])
    last:=dst[n-1]
    return seal(PARALLEL_SCAN,0,u64(n),u64(depth),last.u_re,last.u_im,ops=2*(pool.size-1)+n)
}
scan_parallel_blelloch :: proc(xs,dst:[]Elem)->Receipt{
    pool:Scan_Pool
    if !open_scan(&pool){return refuse(PARALLEL_SCAN)}
    defer close_scan(&pool)
    return scan_reused(&pool,xs,dst)
}


await_token :: proc(s:^sync.Atomic_Sema){
    for _ in 0..<2048 {
        if sync.atomic_load(&s.count)!=0 {break}
        sync.cpu_relax()
    }
    sync.atomic_sema_wait(s)
}
