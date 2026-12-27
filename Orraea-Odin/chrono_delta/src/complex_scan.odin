package chrono_delta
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
    v:=turn({i128(first.u_re),i128(first.u_im)},second.q_rot)
    v[0]+=i128(second.u_re);v[1]+=i128(second.u_im)
    if first.q_rot>3||second.q_rot>3||!fits(v[0])||!fits(v[1]){return {},false}
    return {(first.q_rot+second.q_rot)&3,i64(v[0]),i64(v[1])},true
}
scan_sequential :: proc(xs,dst:[]Elem)->Receipt{
    if len(xs)==0||len(xs)>1024||len(xs)!=len(dst){return refuse(PARALLEL_SCAN)}
    scratch:[1024]Elem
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
Tree :: struct {
    barrier:sync.Barrier,
    data:[1024]Elem,
    input:[]Elem,
    size:int,
    failed:[2]bool,
}
lane :: proc(tree:^Tree,id:int){
    for stride:=2;stride<=tree.size;stride<<=1 {
        for r:=stride-1+id*stride;r<tree.size;r+=stride<<1 {
            v,ok:=monoid_compose(tree.data[r-(stride>>1)],tree.data[r])
            if !ok {tree.failed[id]=true}
            tree.data[r]=v
        }
        sync.barrier_wait(&tree.barrier)
    }
    if id==0 {tree.data[tree.size-1]={}}
    sync.barrier_wait(&tree.barrier)
    for stride:=tree.size;stride>=2;stride>>=1 {
        for r:=stride-1+id*stride;r<tree.size;r+=stride<<1 {
            l:=r-(stride>>1)
            prefix:=tree.data[r]
            v,ok:=monoid_compose(prefix,tree.data[l])
            if !ok {tree.failed[id]=true}
            tree.data[l],tree.data[r]=prefix,v
        }
        sync.barrier_wait(&tree.barrier)
    }
    for i:=id;i<len(tree.input);i+=2 {
        v,ok:=monoid_compose(tree.data[i],tree.input[i])
        if !ok {tree.failed[id]=true}
        tree.data[i]=v
    }
}
helper :: proc(tree:^Tree){lane(tree,1)}
scan_parallel_blelloch :: proc(xs,dst:[]Elem)->Receipt{
    if len(xs)==0||len(xs)>1024||len(xs)!=len(dst){return refuse(PARALLEL_SCAN)}
    tree:=Tree{size=1,input=xs}
    depth:=0
    for tree.size<len(xs){tree.size<<=1;depth+=1}
    copy(tree.data[:],xs)
    sync.barrier_init(&tree.barrier,2)
    worker:=thread.create_and_start_with_poly_data(&tree,helper)
    if worker==nil{return refuse(PARALLEL_SCAN)}
    lane(&tree,0)
    thread.join(worker)
    thread.destroy(worker)
    if tree.failed[0]||tree.failed[1]{return refuse(PARALLEL_SCAN)}
    copy(dst,tree.data[:len(xs)])
    last:=dst[len(xs)-1]
    return seal(PARALLEL_SCAN,0,u64(len(xs)),u64(depth),last.u_re,last.u_im,ops=2*(tree.size-1)+len(xs))
}
