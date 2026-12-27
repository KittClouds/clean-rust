package main
import c "../src"
import "core:time"
import "core:fmt"
import "core:slice"

timing :: proc(){
    initial:=freeze()
    state:=c.State{dv=4,shift_k=4}
    i,a:=cpu()
    time.sleep(time.Second)
    j,b:=cpu()
    if b<=a||(j-i)*100<(b-a)*85 {fmt.eprintln("QUIET_HOST_BLOCKED");return}
    names:=[6]string{"TRAP_1024","ROTATE_LIFT_1000","PAR_SCAN_512","MIMO_RANK4_WRITE","COMPLEX_MAT_128","CRYO_STEP_200"}
    results:[6][41]int
    for &samples,k in results {
        for &ns,t in samples {
            ice:=initial
            w:=batch(t)
            z:=c.Pair{10000,-7000}
            clock:=time.tick_now()
            switch k {
            case 0:sink+=trap().origin_root
            case 1:
                for u in 0..<1000 {sink+=c.rotate_lift_o6_fwd_checked(&z,int(tokens[u][4])).origin_root}
            case 2:sink+=scan(&cases[0]).origin_root
            case 3:
                for _ in 0..<32 {
                    w[0].val[0]+=1
                    sink+=c.mimo_delta_write_hardened(&state,w[:]).origin_root
                }
            case 4:sink+=matrices(false).origin_root
            case 5:
                for noise in storm[0] {sink+=c.cryostasis_delta_step(&ice,3,value(3)+noise).origin_root}
            }
            ns=int(time.duration_nanoseconds(time.tick_since(clock)))
            if k==3 {ns>>=5}
        }
        slice.sort(samples[:])
    }
    time.sleep(time.Second)
    l,d:=cpu()
    if d<=b||(l-j)*100<(d-b)*85 {fmt.eprintln("QUIET_HOST_BLOCKED");return}
    fmt.eprintfln("busy_bp=%d,%d sink=%d",10000-10000*(j-i)/(b-a),10000-10000*(l-j)/(d-b),sink)
    for q,k in results {fmt.eprintfln("%s p50_ns=%d p95_ns=%d",names[k],q[20],q[38])}
}

