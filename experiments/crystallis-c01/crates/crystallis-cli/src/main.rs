mod exp_ab;
mod exp_arith;
mod exp_c;
mod exp_c01_full;
mod exp_defg;

use std::env;
use std::path::PathBuf;

fn main() {
    if let Err(e) = run() {
        eprintln!("FATAL: {e}");
        std::process::exit(1);
    }
}

fn run() -> Result<(), Box<dyn std::error::Error>> {
    if env::var_os("ORT_DYLIB_PATH").is_none() {
        if let Some(p) = phoenix_embed::default_ort_dylib_path(&phoenix_embed::workspace_root()) {
            unsafe { env::set_var("ORT_DYLIB_PATH", p) };
        }
    }
    // C01 successor workspace: NEVER write into the frozen C00 deliverables.
    let deliv = PathBuf::from(r"C:\code land\clean-rust\experiments\crystallis-c01\deliverables");
    let art_dir = PathBuf::from(r"D:\crystallis-c01-artifacts");
    std::fs::create_dir_all(&deliv)?;
    std::fs::create_dir_all(&art_dir)?;

    let mode = env::args().nth(1).unwrap_or_else(|| "all".to_owned());
    match mode.as_str() {
        "arith" => exp_arith::run(&deliv, &art_dir)?,
        "c01-full" => exp_c01_full::run(&deliv, &art_dir)?,
        "exp-ab" => exp_ab::run(&deliv, &art_dir)?,
        "exp-c" => exp_c::run(&deliv, &art_dir)?,
        "exp-defg" => exp_defg::run(&deliv, &art_dir)?,
        "all" => {
            exp_ab::run(&deliv, &art_dir)?;
            exp_c::run(&deliv, &art_dir)?;
            exp_defg::run(&deliv, &art_dir)?;
        }
        other => return Err(format!("unknown mode: {other}").into()),
    }
    Ok(())
}
