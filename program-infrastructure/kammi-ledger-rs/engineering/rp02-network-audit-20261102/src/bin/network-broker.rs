//! Launch only the installed synthetic consumer with the existing LPAC broker.
use rp02_projection_synthetic::windows::{SyntheticBoundary,Role,Limits};
use std::path::Path;
fn main()->Result<(),Box<dyn std::error::Error>> {
    let args:Vec<_>=std::env::args().skip(1).collect();
    if args.len()!=9 {return Err("argument scope".into());}
    let boundary=SyntheticBoundary::open_bound(Path::new(&args[0]),&args[1],
        Path::new(&args[2]),&args[3],&args[4]).map_err(|e|e.code())?;
    let mut child_args=vec!["restricted".to_string()];child_args.extend_from_slice(&args[5..]);
    let child=boundary.launch(Role::Consumer,&child_args,Limits::default(),false).map_err(|e|e.code())?;
    println!("SYNTHETIC_CONSUMER_PID={}",child.process_id());
    println!("SYNTHETIC_LPAC_VALIDATED={}",child.token_validated());
    println!("SYNTHETIC_TOKEN_FACTS={}",serde_json::to_string(child.token_facts().map_err(|e|e.code())?)?);
    child.wait_success().map_err(|e|e.code())?;
    println!("SYNTHETIC_NETWORK_DIAGNOSTIC_COMPLETE");Ok(())
}
