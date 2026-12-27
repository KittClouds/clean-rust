package main
import "core:thread"
import "core:sync"
import c "../../a002/src"

Elem :: c.Elem
Receipt :: c.Receipt
seal :: c.seal
refuse :: c.refuse
PARALLEL_SCAN :: c.PARALLEL_SCAN
monoid_compose :: c.monoid_compose
CAP :: 1<<20
scan_sequential :: proc(xs,dst,scratch:[]Elem)->Receipt{
    if len(xs)==0||len(xs)>CAP||len(xs)!=len(dst){return refuse(PARALLEL_SCAN)}
    if len(scratch)<len(xs){return refuse(PARALLEL_SCAN)}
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

Scan_Pool :: struct {
    ready,left_done,finished:sync.Atomic_Sema,
    worker:^thread.Thread,
    quit:bool,
    left:Elem,
    size:int,
    input:[]Elem,
    data:[]Elem,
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
    if pool.worker==nil||n==0||n>CAP||len(dst)!=n{return refuse(PARALLEL_SCAN)}
    if n==1 {
        if xs[0].q_rot>3{return refuse(PARALLEL_SCAN)}
        dst[0]=xs[0]
        return seal(PARALLEL_SCAN,0,1,0,dst[0].u_re,dst[0].u_im,ops=1)
    }
    depth:=0
    pool.size=1
    for pool.size<n {pool.size<<=1;depth+=1}
    if pool.size>len(pool.data){return refuse(PARALLEL_SCAN)}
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
await_token :: proc(s:^sync.Atomic_Sema){
    for _ in 0..<2048 {
        if sync.atomic_load(&s.count)!=0 {break}
        sync.cpu_relax()
    }
    sync.atomic_sema_wait(s)
}



