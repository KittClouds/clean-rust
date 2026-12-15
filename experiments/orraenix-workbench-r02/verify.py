"""Exercise website-agent operations in an empty, disposable Workbench R02 database."""

import json
from pathlib import Path
import sys

from workbench import PREFIX, Workbench


def key(local_id):
    return {"domain_id": "notebook", "local_id": local_id}


def ref(local_id, revision_id):
    return {"key": key(local_id), "revision_id": revision_id}


def call(worker, operation, *, accepted=True, **args):
    response = worker.dispatch("tools/call", {"name": PREFIX + operation, "arguments": args})
    result = response.get("result", {})
    refused = "error" in response or result.get("isError", False)
    if refused == accepted:
        raise AssertionError((operation, response))
    return json.loads(result["content"][0]["text"]) if accepted else response


def capsule(worker, op, marker, **values):
    return call(worker, "lifeboat_" + op, domain="notebook",
                request={"commit_id": "qualification-" + marker, "idempotency_key": "qualification-" + marker, **values})


def exercise(root):
    assert root.name.startswith("orraenix-workbench-r02-qualification-")
    worker = root / "orraenix-workspace.exe"
    agent_config = root / "website-agent.json"
    agent = Workbench(worker, agent_config)
    owner = Workbench(worker, root / "local-owner.json")
    assert len(agent.tools) == 36
    assert agent.tools[PREFIX + "document_publish"]["annotations"]["readOnlyHint"] is False
    assert call(agent, "workspace_discover")["domains"] == ["agent", "foxglove", "library", "notebook"]
    base = {"domain": "notebook", "local_id": "qualification-note", "title": "Qualification note",
            "text": "Café 🦊", "shared": True, "operation_id": "qualification-note-create"}
    initial = call(agent, "document_publish", **base)
    repeated = call(agent, "document_publish", **base)
    assert repeated["reference"] == initial["reference"] and repeated["receipt"]["replayed"]
    old = initial["reference"]["revision_id"]
    append = {"domain": "notebook", "local_id": base["local_id"], "expected_revision": old,
              "operation_id": "qualification-note-append", "text": "\nContinuation."}
    new = call(agent, "document_patch", **append)
    call(agent, "document_patch", accepted=False, **dict(append, operation_id="qualification-note-stale"))
    call(agent, "document_publish", accepted=False, **dict(base, domain="library"))
    call(agent, "document_publish", accepted=False, **dict(base, principal_id="orraenix-local-owner"))
    call(agent, "capability_invoke", accepted=False, domain="notebook", request={})
    annotation = call(agent, "annotation_publish", domain="notebook", local_id="qualification-annotation",
                      title="Independent annotation", text="Check the qualification receipt.",
                      target=new["reference"], operation_id="qualification-annotation", shared=True)
    call(agent, "working_observation", domain="notebook", local_id="qualification-observation",
         title="Working status", text="Published through admitted native mutation.",
         target=annotation["reference"], operation_id="qualification-observation")
    current = call(owner, "record_current", domain="notebook", local_id=base["local_id"])
    assert current["revision_id"] == new["reference"]["revision_id"]
    expected = (base["text"] + append["text"]).encode()
    exact = call(owner, "source_read", domain="notebook", reference=new["reference"], length=len(expected))
    assert exact["data"].encode("utf-8") == expected
    call(owner, "record_inspect", domain="notebook", reference=annotation["reference"])
    private = call(owner, "document_publish", domain="notebook", local_id="qualification-private-owner-note",
                   title="Private control", text="Hidden from agent", operation_id="qualification-private-owner-note")
    call(agent, "record_inspect", accepted=False, domain="notebook", reference=private["reference"])

    capsule_id = "qualification-lifeboat"
    persona = {"communication_style": "Concise", "intellectual_dispositions": ["Preserve disagreement"],
               "agent_role": "Scientist", "responsibilities": ["Maintain project continuity"], "working_identity": "Qualification"}
    state = {"current_focus": "Synthetic validation", "active_branch": None, "open_questions": [],
             "next_actions": ["Read the committed note"], "latest_checkpoint_id": None}
    retention = {"protect_unresolved_obligations": True, "protect_core_items": True, "default_resume_budget_bytes": 4000}
    doc = {"schema_version": 1, "capsule_id": capsule_id, "project_id": "qualification-project",
           "curator_principal_id": "orraenix-website-agent", "collaborator_principals": [], "status": "active",
           "persona_profile": persona, "project_orientation": "Exercise capsule continuity", "execution_state": state,
           "attached_sessions": [], "merged_from": [], "retention_policy": retention, "items": [], "checkpoints": []}
    capsule(agent, "create", "capsule-create", key=key(capsule_id), revision_id="capsule-r1",
            title="Qualification Lifeboat", access_tier="domain_shared", document=doc)
    capsule(agent, "update", "capsule-update", key=key(capsule_id), expected_current_revision_id="capsule-r1",
            revision_id="capsule-r2", project_orientation="Capsule and note are bound", add_collaborators=[],
            remove_collaborators=[], upsert_items=[], session_updates=[])
    checkpoint = capsule(agent, "checkpoint", "capsule-checkpoint", key=key(capsule_id),
                         expected_current_revision_id="capsule-r2", revision_id="capsule-r3",
                         checkpoint_id="checkpoint-1", label="Review point", summary="Committed note and capsule")
    assert checkpoint["revision_id"] == "capsule-r3"
    next_session = Workbench(worker, agent_config)
    packet = call(next_session, "lifeboat_resume", domain="notebook", request={"capsule": ref(capsule_id, "capsule-r3"),
                  "max_bytes": 4000, "expand_item_ids": [], "expand_references": False, "reference_excerpt_bytes": 0})
    assert packet["latest_checkpoint"]["checkpoint_id"] == "checkpoint-1"
    assert packet["persona_profile"] == persona and packet["budget_respected"]
    fork = "qualification-fork"
    capsule(agent, "fork", "capsule-fork", source=ref(capsule_id, "capsule-r3"), target_key=key(fork),
            target_revision_id="fork-r1", rationale="Separate validation branch")
    transient = {"item_id": "scratch", "category": "next_action", "epistemic_status": "personal_interpretation",
                 "retention_class": "transient", "summary": "Temporary note", "protected": False, "retired": False,
                 "references": [], "external_reference_ids": []}
    capsule(agent, "update", "fork-update", key=key(fork), expected_current_revision_id="fork-r1", revision_id="fork-r2",
            add_collaborators=[], remove_collaborators=[], upsert_items=[transient], session_updates=[])
    capsule(agent, "merge", "capsule-merge", target_key=key(capsule_id), expected_target_revision_id="capsule-r3",
            new_target_revision_id="capsule-r4", source_capsule=ref(fork, "fork-r2"), include_item_ids=["scratch"],
            conflict_resolutions=[], rationale="Retain one fork item")
    capsule(agent, "prune", "capsule-prune", key=key(capsule_id), expected_current_revision_id="capsule-r4",
            revision_id="capsule-r5", condense_items=[], retire_items=[], drop_transient_ids=["scratch"])
    capsule(agent, "archive", "fork-archive", key=key(fork), expected_current_revision_id="fork-r2",
            revision_id="fork-r3", rationale="Validation branch finished")
    archived = call(agent, "lifeboat_read", domain="notebook", reference=ref(fork, "fork-r3"))
    assert archived["document"]["status"] == "archived"
    return {"status": "PASS", "surface": "local MCP adapter on disposable clean workspace",
            "tool_count": len(agent.tools), "write_tool_count": 12,
            "note_revision": new["reference"], "exact_bytes": len(expected), "independent_owner_readback": True,
            "capsule_checkpoint": checkpoint, "capsule_resume_after_reopen": True, "fork_merge_prune_archive": True,
            "stale_write_refused": True, "replay_reused_receipt": True, "cross_domain_write_refused": True,
            "principal_override_refused": True, "private_owner_record_refused": True, "capability_invocation_refused": True}


if __name__ == "__main__":
    print(json.dumps(exercise(Path(sys.argv[1])), indent=2))
