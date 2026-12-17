use super::*;
use phoenix_workspace::commit_document;
use std::time::{SystemTime, UNIX_EPOCH};

#[test]
fn indexes_saved_notes_and_resolves_versioned_utf8_sources() {
    let stamp = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap()
        .as_nanos();
    let root = std::env::temp_dir().join(format!("phoenix-search-{}-{stamp}", std::process::id()));
    std::fs::create_dir_all(&root).unwrap();
    let path = root.join("workspace.json");
    let workspace = WorkspaceDocument::seeded();
    let lease = open_document(&path, &workspace, EntryId(3)).unwrap();
    let body = "# Crossing\r\n\r\nMara greeted Élodie at dawn.\r\n\r\nChapter 2: Between Lines\r\n\r\nMara folded the letter.";
    let lease = commit_document(&path, &workspace, lease.token(), body).unwrap();
    let mut workspace_index =
        WorkspaceSearchIndex::build(&path, &workspace, SearchScope::Workspace).unwrap();

    let result = workspace_index.search("greeted élodie").unwrap().remove(0);
    assert_eq!(result.kind, SearchKind::Passage);
    assert_eq!(result.heading.as_deref(), Some("# Crossing"));
    assert_eq!(result.lease, lease.token());
    let range = result.source.unwrap();
    assert_eq!(
        &body[range.start as usize..range.end as usize],
        "greeted Élodie"
    );
    assert_eq!(
        &result.snippet[result.snippet_match.unwrap()],
        "greeted Élodie"
    );

    let heading = workspace_index.search("Between Lines").unwrap().remove(0);
    assert_eq!(heading.kind, SearchKind::Heading);
    assert_eq!(heading.lease, lease.token());
    let result = workspace_index
        .search("Native graph renderer")
        .unwrap()
        .remove(0);
    assert_eq!(result.kind, SearchKind::Note);
    assert_eq!(result.lease.entry_id, EntryId(5));
    assert!(result.source.is_none());
    assert!(workspace_index.search("zqxneverthere").unwrap().is_empty());
    assert!(workspace_index.search("—").unwrap().is_empty());

    let mut scoped =
        WorkspaceSearchIndex::build(&path, &workspace, SearchScope::Note(EntryId(5))).unwrap();
    assert!(scoped.search("Mara").unwrap().is_empty());
    assert_eq!(scoped.search("renderer").unwrap().len(), 1);

    let replacement =
        commit_document(&path, &workspace, lease.token(), "New draft, no Mara.").unwrap();
    assert_ne!(replacement.token(), lease.token());
    let mut rebuilt =
        WorkspaceSearchIndex::build(&path, &workspace, SearchScope::Workspace).unwrap();
    assert!(rebuilt.search("greeted élodie").unwrap().is_empty());
    assert_eq!(
        rebuilt.search("New draft").unwrap()[0].lease,
        replacement.token()
    );
    std::fs::remove_dir_all(root).unwrap();
}

#[test]
fn passage_boundaries_cover_long_utf8_lines_and_ignore_fenced_headings() {
    let body = format!(
        "    {}\n\n{fence}\n# Code\r\n{fence}\n\n# Real end\nEvidence.",
        "é".repeat(3000),
        fence = "~~~"
    );
    let rows: Vec<_> = Passages::new(&body).collect();
    assert!(rows
        .iter()
        .all(|row| row.bytes.len() <= 2048 && body.get(row.bytes.clone()).is_some()));
    assert_eq!(rows.iter().filter(|row| row.heading).count(), 1);
    let heading = rows.iter().find(|row| row.heading).unwrap();
    assert_eq!(&body[heading.bytes.clone()], "# Real end");
    assert_eq!(&body[rows.last().unwrap().bytes.clone()], "Evidence.");
}
