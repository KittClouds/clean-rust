use anyhow::{bail, Result};
use phoenix_app_core::open_workspace_writer;
use phoenix_workspace_recovery as recovery;
use std::path::Path;

pub(crate) fn run(workspace: &Path, args: &[String]) -> Result<()> {
    let result = match args {
        [verb, flag, path] if verb == "migrate" && flag == "--legacy-path" => {
            let writer = open_workspace_writer(workspace, None, Path::new(path))?;
            serde_json::to_value(writer.identity())?
        }
        [verb, dest] if verb == "backup" => {
            serde_json::to_value(recovery::create_backup(workspace, None, Path::new(dest))?)?
        }
        [verb, dest, flag, scene] if verb == "backup" && flag == "--scene-root" => {
            serde_json::to_value(recovery::create_backup(
                workspace,
                Some(Path::new(scene)),
                Path::new(dest),
            )?)?
        }
        [verb, bundle] if verb == "verify" => {
            serde_json::to_value(recovery::verify_backup(Path::new(bundle))?)?
        }
        [verb, bundle, dest] if verb == "restore" => serde_json::to_value(
            recovery::restore_backup(Path::new(bundle), Path::new(dest), false)?,
        )?,
        [verb, bundle, dest, flag] if verb == "restore" && flag == "--legacy-rollback" => {
            serde_json::to_value(recovery::restore_backup(
                Path::new(bundle),
                Path::new(dest),
                true,
            )?)?
        }
        [verb] if verb == "inspect-standby" => {
            serde_json::to_value(recovery::inspect_standby(workspace)?)?
        }
        [verb, flag] if verb == "activate" && flag == "--confirm-original-retired" => {
            serde_json::to_value(recovery::activate_backup(workspace, true)?)?
        }
        _ => bail!(concat!(
            "workspace commands: migrate --legacy-path PATH | backup DEST [--scene-root PATH] | ",
            "verify BUNDLE | restore BUNDLE DEST [--legacy-rollback] | inspect-standby | ",
            "activate --confirm-original-retired",
        )),
    };
    println!("{}", serde_json::to_string_pretty(&result)?);
    Ok(())
}
