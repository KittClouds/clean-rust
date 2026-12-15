use abyss_gf05_lab::generation::GenerationStore;
use std::path::PathBuf;
use std::process;

fn main() {
    let mut args = std::env::args_os().skip(1);
    let Some(root) = args.next() else {
        process::exit(2)
    };
    let root = PathBuf::from(root);
    let Some(phase) = args.next() else {
        process::exit(2)
    };
    let Ok(store) = GenerationStore::open(&root) else {
        process::exit(3)
    };
    if phase == "before-commit" {
        if store
            .stage_for_process_exit("crash-before-commit", b"staged but not committed")
            .is_err()
        {
            process::exit(4)
        }
        process::exit(70);
    }
    if phase == "after-commit" {
        let parent = args.next().and_then(|x| x.into_string().ok());
        let Some(id) = args.next().and_then(|x| x.into_string().ok()) else {
            process::exit(2)
        };
        if store
            .publish(parent.as_deref(), &id, b"committed then process exit")
            .is_err()
        {
            process::exit(5)
        }
        process::exit(71);
    }
    process::exit(2);
}
