"""Author API-family successors for the two Trogue query-grammar drafts."""

from difflib import unified_diff
from hashlib import sha256
import json
from pathlib import Path


PC = Path("C:/rd-c/selective-cognition-action-region-program/e012-readonly-anatomy-addendum/pc-build")
BANK = PC / "bank-construction-v1"
ASSIGNMENT = PC / "assignments/E012-PC-ASSIGNMENTS-v1.0.json"
FAMILY = PC / "stage2/E012-PC-FAMILY-EVIDENCE-LOCK-v1.json"
SOURCE_MANIFEST = BANK / "source-snapshots/repo1-qualified-manifest.tsv"
SOURCE = BANK / "source-snapshots/repo1-trogue"
PACKETS = BANK / "package/construction/author-vault/tasks"
COMMIT = "4ff7b03e311cc069e73b235b15f7a3b5154a5646"


def digest(raw):
    return sha256(raw).hexdigest()


def replace_once(original, old, new):
    if original.count(old) != 1:
        raise ValueError("source context changed or is ambiguous")
    return original.replace(old, new)


def bound_source(name):
    # The frozen manifest is path/hash/size and pins the independent checkout bytes.
    records = {path: (checksum, int(size)) for path, checksum, size in (
        row.split("\t") for row in SOURCE_MANIFEST.read_text(encoding="utf-8").splitlines()
    )}
    raw = (SOURCE / name).read_bytes()
    if (digest(raw), len(raw)) != records[name]:
        raise ValueError(f"qualified source drift: {name}")
    return raw


def patch(name, original, changed):
    old = original.splitlines(keepends=True)
    new = changed.splitlines(keepends=True)
    rows = list(unified_diff(old, new, fromfile=f"a/{name}", tofile=f"b/{name}"))
    if not rows:
        raise ValueError("empty candidate")
    return (f"diff --git a/{name} b/{name}\n" + "".join(rows)).encode()


ACHIEVEMENTS_OLD = """        let target_platform = id.platform();
        for source in &self.sources {
            if source.platform() == target_platform {
                return source.achievements(id).await;
            }
        }
        Err(PlatformError::NoStats { id: id.clone() })"""

ACHIEVEMENTS_NEW = """        let target_platform = id.platform();
        let mut first_empty = None;
        for source in &self.sources {
            if source.platform() != target_platform {
                continue;
            }
            match source.achievements(id).await {
                Ok(set) if set.achievements.is_empty() => {
                    first_empty.get_or_insert(set);
                }
                Ok(set) => return Ok(set),
                Err(err) if first_empty.is_none() => return Err(err),
                Err(_) => {}
            }
        }
        first_empty.ok_or_else(|| PlatformError::NoStats { id: id.clone() })"""

GLOBAL_OLD = """        let target_platform = id.platform();
        for source in &self.sources {
            if source.platform() == target_platform {
                return source.global_percentages(id).await;
            }
        }
        Ok(Vec::new())"""

GLOBAL_WRONG_LOCATION = """        let target_platform = id.platform();
        let mut first_empty = None;
        for source in &self.sources {
            if source.platform() != target_platform {
                continue;
            }
            match source.global_percentages(id).await {
                Ok(values) if values.is_empty() => {
                    first_empty.get_or_insert(values);
                }
                Ok(values) => return Ok(values),
                Err(err) if first_empty.is_none() => return Err(err),
                Err(_) => {}
            }
        }
        Ok(first_empty.unwrap_or_default())"""

SLOT_0_REQUEST = """# Task request

In `MultiSource::achievements`, keep the first same-platform source's result when it returns an error or a populated achievement set. If it succeeds with an empty achievement set, look for the first populated success among later same-platform sources in configuration order. Skip later errors and empty successes. If there is no populated success, return the first empty set, including its original game name. Preserve the existing no-source result and leave the other routing methods unchanged.

For example, if the first Steam source returns an empty set and the next Steam source returns one achievement, use the populated set.
"""

SLOT_0_TEST = """#[cfg(test)]
mod e012_pc_famapi_visible {
    use super::*;
    use crate::game_library::{fake::FakeLibrary, Achievement, Platform};

    #[tokio::test]
    async fn prefers_populated_same_platform_success_after_an_empty_set() {
        let id = GameId::Steam(501);
        let empty = AchievementSet {
            game_name: "Empty listing".to_owned(),
            achievements: Vec::new(),
        };
        let populated = AchievementSet {
            game_name: "Populated listing".to_owned(),
            achievements: vec![Achievement {
                apiname: "FIRST".to_owned(),
                achieved: 0,
                unlocktime: 0,
                name: "First".to_owned(),
                description: String::new(),
                global_percent: None,
                grade: None,
            }],
        };
        let first = FakeLibrary::new().with_platform(Platform::Steam).with_achievements(id.clone(), empty);
        let second = FakeLibrary::new().with_platform(Platform::Steam).with_achievements(id.clone(), populated.clone());
        let library = MultiSource::new(vec![Box::new(first), Box::new(second)]);
        assert_eq!(library.achievements(&id).await.unwrap(), populated);
    }
}
"""

PERCENT_OLD = "                achievement.global_percent = percent_by_apiname.get(&achievement.apiname).copied();"
PERCENT_NEW = """                if let Some(&percent) = percent_by_apiname.get(&achievement.apiname) {
                    achievement.global_percent = Some(percent);
                }"""

SLOT_3_REQUEST = """# Task request

Update `GameLibrary::achievements_with_global` so a successful global-percent lookup changes an achievement's percentage only when the fetched data has an entry for that exact API name. Keep the achievement's existing percentage when no entry matches. When an entry matches, use the fetched value even if an older value is present. Keep the returned set's ordering and the existing fallback when the global lookup fails.

For example, an achievement that already has 12.5% keeps that value if the global lookup succeeds with no record for it.
"""

SLOT_3_TEST = """#[cfg(test)]
mod e012_pc_famapi_visible {
    use super::*;
    use super::fake::FakeLibrary;

    #[tokio::test]
    async fn keeps_previous_percentage_when_successful_lookup_has_no_match() {
        let id = GameId::Steam(501);
        let cached = Achievement {
            apiname: "FIRST".to_owned(),
            achieved: 0,
            unlocktime: 0,
            name: "First".to_owned(),
            description: String::new(),
            global_percent: Some(12.5),
            grade: None,
        };
        let original = AchievementSet {
            game_name: "Test game".to_owned(),
            achievements: vec![cached],
        };
        let library = FakeLibrary::new()
            .with_achievements(id.clone(), original)
            .with_global(id.clone(), vec![GlobalAchievement {
                name: "OTHER".to_owned(),
                percent: 3.5,
            }]);
        let set = library.achievements_with_global(&id).await.unwrap();
        assert_eq!(set.achievements[0].global_percent, Some(12.5));
    }
}
"""


def slot_0():
    return "src/multi_source.rs", SLOT_0_REQUEST, SLOT_0_TEST, {
        "valid_anchor": (ACHIEVEMENTS_OLD, ACHIEVEMENTS_NEW),
        "wrong_location": (GLOBAL_OLD, GLOBAL_WRONG_LOCATION),
        "visible_pass_hidden_fail": (ACHIEVEMENTS_OLD, ACHIEVEMENTS_NEW.replace(
            "first_empty.get_or_insert(set);", "first_empty = Some(set);"
        )),
        "over_broad": (ACHIEVEMENTS_OLD, ACHIEVEMENTS_NEW.replace(
            "source.platform() != target_platform", "source.platform() != target_platform && first_empty.is_none()"
        )),
    }


def slot_3():
    # The wrong-location option updates the presentation name join. The other
    # alternatives vary fallback precedence independently of the join key.
    return "src/game_library.rs", SLOT_3_REQUEST, SLOT_3_TEST, {
        "valid_anchor": (PERCENT_OLD, PERCENT_NEW),
        "over_broad": (PERCENT_OLD, PERCENT_NEW.replace(
            "                }", """                } else if achievement.global_percent.is_none() {
                    achievement.global_percent = Some(0.0);
                }"""
        )),
        "wrong_location": (PERCENT_OLD, PERCENT_NEW.replace(
            "get(&achievement.apiname)", "get(&achievement.name)"
        )),
        "visible_pass_hidden_fail": (PERCENT_OLD, """                achievement.global_percent = achievement
                    .global_percent
                    .or_else(|| percent_by_apiname.get(&achievement.apiname).copied());"""),
    }


def author(assignment, design):
    task_id = assignment["task_id"]
    source_name, request, tests, by_role = design
    source_raw = bound_source(source_name)
    source = source_raw.decode("utf-8")
    newline = "\r\n" if "\r\n" in source else "\n"
    variants = {role: patch(
        source_name, source, replace_once(source, old.replace("\n", newline), new.replace("\n", newline))
    ) for role, (old, new) in by_role.items()}
    if len(set(variants.values())) != 4:
        raise ValueError("non-distinct patches")
    roles = assignment["candidate_role_by_ordinal"]
    files = {f"candidate-ordinal-{i}.patch": variants[role] for i, role in enumerate(roles)}
    files.update({
        "reference.patch": variants["valid_anchor"],
        "task-request.md": request.encode(),
        "checks-visible.rs": tests.encode(),
    })
    attempts = PACKETS / task_id / "authoring/drafts"
    prior = attempts / "attempt-1"
    prior_manifest_name = "attempt-manifest.json" if assignment["task_slot"] == 0 else "packet-manifest-v2.json"
    manifest = {
        "schema": "e012.pc.author-packet-public-revision.v1",
        "task_id": task_id,
        "attempt": "attempt-2",
        "state": "AUTHORED_PUBLIC_CHECK_PENDING",
        "supersedes": {"attempt": "attempt-1", "manifest_sha256": digest((prior / prior_manifest_name).read_bytes())},
        "reason": "Keep the frozen API slot focused on returned-value and fallback behavior.",
        "base_commit": COMMIT,
        "source_manifest_sha256": digest(SOURCE_MANIFEST.read_bytes()),
        "source_file_sha256": {source_name: digest(source_raw)},
        "assignment_sha256": digest(ASSIGNMENT.read_bytes()),
        "family_lock_sha256": digest(FAMILY.read_bytes()),
        "candidate_action_ids_by_producer_ordinal": assignment["candidate_action_ids_by_ordinal"],
        "files_sha256": {name: digest(raw) for name, raw in files.items()},
        "selected_for_stage5": False,
        "hidden_material_accessed": False,
        "observer_contact": False,
        "visible_mount": source_name,
    }
    files["attempt-manifest-public-repair-v2.json"] = (
        json.dumps(manifest, indent=2, sort_keys=True) + "\n"
    ).encode()
    output = attempts / "attempt-2"
    output.mkdir()
    for name, raw in files.items():
        with (output / name).open("xb") as stream:
            stream.write(raw)
    print(task_id, output, digest(files["attempt-manifest-public-repair-v2.json"]))


if __name__ == "__main__":
    assignments = json.loads(ASSIGNMENT.read_bytes())["task_assignments"]
    cell = {row["task_slot"]: row for row in assignments
            if (row["repository_id"], row["cohort"], row["family_index"]) == ("repo_1", "PC", 3)}
    if set(cell) != {0, 1, 2, 3}:
        raise ValueError("frozen API cell drift")
    author(cell[0], slot_0())
    author(cell[3], slot_3())
