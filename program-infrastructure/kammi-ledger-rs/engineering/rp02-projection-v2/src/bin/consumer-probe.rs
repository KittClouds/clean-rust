//! This binary must run as the bound actual consumer LPAC principal.
fn main() {
    std::panic::set_hook(Box::new(|_| eprintln!("SYNTHETIC_PROBES_FAIL")));
    #[cfg(windows)] {
        let args: Vec<_> = std::env::args().skip(1).take(6).collect();
        let result = (|| {
            if args.len()==1 && args[0]=="prepublication" {
                return rp02_projection_synthetic::windows::run_prepublication_probe().map_err(|_| ());
            }
            if args.len() != 5 { return Err(()); }
            let pid: u32 = args[0].parse().map_err(|_| ())?;
            let mut ports=[0u16;4];
            for (port,arg) in ports.iter_mut().zip(&args[1..]){*port=arg.parse().map_err(|_|())?;}
            let report = rp02_projection_synthetic::windows::run_consumer_probe(pid,ports).map_err(|_| ())?;
            if !report.passed() { return Err(()); } Ok(())
        })();
        if result.is_err() { eprintln!("SYNTHETIC_PROBES_FAIL"); std::process::exit(2); }
    }
    #[cfg(not(windows))] { eprintln!("BOUNDARY_UNSUPPORTED"); std::process::exit(2); }
}
