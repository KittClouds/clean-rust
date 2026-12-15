fn main() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<_> = std::env::args_os().collect();
    if args.len() == 4 && args[1] == "--ii02b-child-before" {
        return memory_ascent_ii_02b_persistent_geometry::interruption::child(
            "before",
            std::path::Path::new(&args[2]),
            std::path::Path::new(&args[3]),
        );
    }
    if args.len() == 4 && args[1] == "--ii02b-child-after" {
        return memory_ascent_ii_02b_persistent_geometry::interruption::child(
            "after",
            std::path::Path::new(&args[2]),
            std::path::Path::new(&args[3]),
        );
    }
    if args.len() == 3 && args[1] == "--run-id" {
        let run_id = args[2].to_str().ok_or("run identity is not UTF-8")?;
        return memory_ascent_ii_02b_persistent_geometry::run_with_id(run_id);
    }
    if args.len() != 1 {
        return Err("unexpected command-line arguments".into());
    }
    memory_ascent_ii_02b_persistent_geometry::run()
}
