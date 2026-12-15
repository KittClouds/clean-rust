"""Independently read the labeled website activation writes through native ORRÆNIX."""

import hashlib
import json
from pathlib import Path

from workbench import Workbench
from verify import call, ref


ROOT = Path("D:/orraenix-workbench-r02")
NOTE_ID = "r02-activation-note"
CAPSULE_ID = "r02-activation-lifeboat"
CAPSULE_REVISION = "r02-activation-capsule-v2"
CHECKPOINT_ID = "r02-website-first-checkpoint"
CHECKPOINT_COMMIT = "c-r02-web-activation-checkpoint-v1"
EXPECTED_NOTE = ("Website activation check. This working note verifies a committed Notebook revision. "
                 "It records no research finding. Café 🦊\n").encode("utf-8")


def main():
    worker = ROOT / "orraenix-workspace.exe"
    owner = Workbench(worker, ROOT / "local-owner.json")
    note = call(owner, "record_current", domain="notebook", local_id=NOTE_ID)
    note_ref = ref(NOTE_ID, note["revision_id"])
    payload = call(owner, "source_read", domain="notebook", reference=note_ref,
                   length=len(EXPECTED_NOTE), binary=True)
    assert note["owner_principal_id"] == "orraenix-website-agent"
    assert note["lifecycle"] == "working" and note["payload_length"] == len(EXPECTED_NOTE)
    assert bytes(payload["data"]) == EXPECTED_NOTE
    capsule_ref = ref(CAPSULE_ID, CAPSULE_REVISION)
    capsule = call(owner, "lifeboat_read", domain="notebook", reference=capsule_ref)
    assert capsule["created_commit_id"] == CHECKPOINT_COMMIT
    assert capsule["document"]["curator_principal_id"] == "orraenix-website-agent"
    assert capsule["document"]["checkpoints"][-1]["checkpoint_id"] == CHECKPOINT_ID
    agent = Workbench(worker, ROOT / "website-agent.json")
    resumed = call(agent, "lifeboat_resume", domain="notebook", request={"capsule": capsule_ref,
                   "max_bytes": 4000, "expand_item_ids": [], "expand_references": False, "reference_excerpt_bytes": 0})
    assert resumed["latest_checkpoint"]["checkpoint_id"] == CHECKPOINT_ID and resumed["budget_respected"]
    print(json.dumps({"status": "PASS", "note": note_ref, "note_owner": note["owner_principal_id"],
                      "note_commit_id": note["created_commit_id"], "note_bytes": len(EXPECTED_NOTE),
                      "note_sha256": hashlib.sha256(EXPECTED_NOTE).hexdigest(), "capsule": capsule_ref,
                      "checkpoint_id": CHECKPOINT_ID, "checkpoint_commit_id": CHECKPOINT_COMMIT,
                      "different_principal_readback": True, "agent_resume_after_new_process": True,
                      "website_catalog_tools": len(agent.tools), "website_write_tools": 12}, indent=2))


if __name__ == "__main__":
    main()
