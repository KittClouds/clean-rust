#[cfg(windows)]
#[test]
fn windows_job_object_binds_process_and_forbids_child_spawn() {
    use kammi_v3_reader_gateway::job::{
        bind_current_process_to_job, current_process_in_job, DEFAULT_JOB_MEMORY_LIMIT_BYTES,
    };

    let _guard = bind_current_process_to_job(DEFAULT_JOB_MEMORY_LIMIT_BYTES, 1)
        .expect("bind current process to Windows Job Object");
    assert!(
        current_process_in_job().expect("query IsProcessInJob"),
        "process should report active Job Object membership"
    );

    // ActiveProcessLimit = 1 must prevent spawning any child process.
    let spawn = std::process::Command::new("cmd.exe")
        .args(["/C", "exit", "0"])
        .spawn();
    assert!(
        spawn.is_err(),
        "child process creation must be denied under ActiveProcessLimit=1"
    );
}
