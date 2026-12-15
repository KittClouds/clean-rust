use super::{kammi::provider::orraenix, PhoenixShell, TEXT_MUTED};
use gpui::{div, prelude::*, rgb, Context};
use gpui_component::{
    button::{Button, ButtonVariants},
    Disableable, Sizable,
};
use serde_json::{json, Value};
use std::{
    fs,
    os::windows::process::CommandExt,
    path::PathBuf,
    process::{Command, Stdio},
    sync::Arc,
};

#[derive(Default)]
pub(super) struct Sharing {
    busy: bool,
    message: String,
}

fn enabled() -> bool {
    std::env::var_os("PHOENIX_SHARED_NOTEBOOK").is_some()
        && std::env::var_os("PHOENIX_HALL_FIXTURE_DATA_DIR").is_none()
}

fn note_id(workspace: &std::path::Path, id: u64) -> anyhow::Result<String> {
    let identity: Value = serde_json::from_slice(&fs::read(
        workspace.with_file_name("phoenix-workspace-identity-v1.json"),
    )?)?;
    let uuid = uuid::Uuid::parse_str(identity["workspace_id"].as_str().unwrap_or_default())?;
    Ok(format!("phoenix-{}-{id}", uuid.simple()))
}

fn publish(
    workspace: PathBuf,
    id: u64,
    rev: u64,
    title: String,
    text: Arc<str>,
) -> anyhow::Result<String> {
    anyhow::ensure!(
        enabled() && !text.trim().is_empty() && text.len() <= 65536,
        "Share requires 1 to 65,536 UTF-8 bytes"
    );
    let key = note_id(&workspace, id)?;
    let dir = workspace.with_file_name("shared-notebook-v1");
    fs::create_dir_all(&dir)?;
    let path = dir.join(format!("{key}.json"));
    let prior: Option<Value> = match fs::read(&path) {
        Ok(bytes) => Some(serde_json::from_slice(&bytes)?),
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => None,
        Err(e) => return Err(e.into()),
    };
    let hash = blake3::hash(&serde_json::to_vec(&(&key, rev, &title, text.as_ref()))?)
        .to_hex()
        .to_string();
    let mut args = json!({"domain":"notebook","local_id":key,"shared":true,"operation_id":format!("r08-{hash}"),"title":title,"text":text.as_ref()});
    let already = prior.as_ref().is_some_and(|v| v["hash"] == hash);
    if let Some(p) = &prior {
        anyhow::ensure!(
            p["id"] == key && p["head"].is_string(),
            "Invalid Notebook binding"
        );
        args["expected_revision"] = p["head"].clone();
    }
    let head = if already {
        args["expected_revision"].clone()
    } else {
        let result = orraenix::call("document_publish", args)?;
        let reference = &result["reference"];
        anyhow::ensure!(
            reference["key"]["local_id"] == key
                && reference["key"]["domain_id"] == "notebook"
                && reference["revision_id"].is_string(),
            "Unexpected receipt"
        );
        let head = reference["revision_id"].clone();
        let tmp = path.with_extension("pending");
        fs::write(
            &tmp,
            serde_json::to_vec(&json!({"id":key,"hash":hash,"head":head}))?,
        )?;
        fs::rename(tmp, path)?;
        head
    };
    let current = orraenix::call(
        "record_current",
        json!({"domain":"notebook","local_id":key}),
    )?;
    anyhow::ensure!(
        current["revision_id"] == head && current["access_tier"] == "domain_shared",
        "Notebook head changed"
    );
    let indexed = Command::new(std::env::current_exe()?.with_file_name("r08-notebook-index.exe"))
        .creation_flags(0x08000000)
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .is_ok_and(|s| s.success());
    Ok(format!(
        "Shared rev {rev} · {} · {key}",
        if indexed {
            "archive refreshed"
        } else {
            "index pending, retry Share"
        }
    ))
}

impl PhoenixShell {
    pub(super) fn sharing_row(&self, cx: &mut Context<Self>) -> impl IntoElement {
        let panel = div().mx_3().mt_2().text_xs().text_color(rgb(TEXT_MUTED));
        if !enabled() || self.hall.active.is_some() || self.editor_lease.is_none() {
            return div().into_any_element();
        }
        panel
            .child(
                Button::new("share-notebook")
                    .small()
                    .ghost()
                    .w_full()
                    .label(if self.sharing.busy {
                        "Publishing…"
                    } else {
                        "Share saved note with Notebook agents"
                    })
                    .disabled(self.sharing.busy)
                    .on_click(cx.listener(|this, _, _, cx| this.share_note(cx))),
            )
            .child(self.sharing.message.clone())
            .into_any_element()
    }
    fn share_note(&mut self, cx: &mut Context<Self>) {
        if self.sharing.busy || !enabled() || self.hall.active.is_some() {
            return;
        }
        let Some(lease) = self.editor_lease.clone() else {
            return;
        };
        let Some(entry) = self.selected_entry() else {
            return;
        };
        if entry.id != lease.entry_id || self.editor.read_with(cx, |e, _| e.is_dirty()) {
            self.sharing.message = "Save this note before sharing.".into();
            cx.notify();
            return;
        }
        let path = self.kernel.workspace_path().to_owned();
        let background = cx.background_executor().clone();
        self.sharing.busy = true;
        self.sharing.message = format!("Sharing {}…", entry.name);
        cx.notify();
        cx.spawn(async move |shell,cx|{
            let result=background.spawn(async move{publish(path,entry.id.0,lease.revision.0,entry.name,lease.content.clone())}).await;
            let _=shell.update(cx,|this,cx|{
                this.sharing.busy=false;
                this.sharing.message=result.unwrap_or_else(|_|"Share unconfirmed. Check size, connection and Notebook revision before retrying.".into());
                cx.notify();
            });
        }).detach();
    }
}

#[cfg(test)]
mod tests {
    #[test]
    fn workspace_and_entry_bind_notebook_identity() {
        let root = std::env::temp_dir().join(uuid::Uuid::new_v4().to_string());
        std::fs::create_dir(&root).unwrap();
        let path = root.join("workspace-v1.json");
        assert!(super::note_id(&path, 1).is_err());
        let manifest = root.join("phoenix-workspace-identity-v1.json");
        let write = || {
            std::fs::write(
                &manifest,
                serde_json::json!({"workspace_id":uuid::Uuid::new_v4().to_string()}).to_string(),
            )
            .unwrap()
        };
        write();
        let id = super::note_id(&path, 1).unwrap();
        assert_ne!(id, super::note_id(&path, 2).unwrap());
        write();
        assert_ne!(id, super::note_id(&path, 1).unwrap());
        std::fs::remove_file(manifest).unwrap();
        std::fs::remove_dir(root).unwrap();
    }
}
