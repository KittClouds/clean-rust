"""Strict schemas for the inherited R02 tools exposed by the R03 adapter."""


def obj(properties, required=()):
    value = {"type": "object", "properties": properties, "additionalProperties": False}
    if required:
        value["required"] = list(required)
    return value


def string(maximum=None, enum=None):
    value = {"type": "string", "minLength": 1}
    if maximum is not None:
        value["maxLength"] = maximum
    if enum is not None:
        value["enum"] = enum
    return value


def integer(minimum=0, maximum=None):
    value = {"type": "integer", "minimum": minimum}
    if maximum is not None:
        value["maximum"] = maximum
    return value


def array(items, minimum=0, maximum=None):
    value = {"type": "array", "items": items, "minItems": minimum}
    if maximum is not None:
        value["maxItems"] = maximum
    return value


FAMILIES = ["governance", "source", "identity", "observation", "epistemic", "evidential",
            "temporal", "experiential", "functional", "organizational", "computational",
            "operational", "scientific", "collaborative", "narrative", "spatial",
            "custodial", "continuity"]
RECORD_KEY = obj({"domain_id": string(128), "local_id": string(256)}, ("domain_id", "local_id"))
RECORD_REF = obj({"key": RECORD_KEY, "revision_id": string(256)}, ("key", "revision_id"))
SOURCE_BINDING = obj({
    "binding_id": string(256), "occurrence_id": string(256), "source": RECORD_REF,
    "byte_start": integer(), "byte_end": integer(),
    "coordinate_kind": string(enum=["binary_bytes", "utf8_bytes"]), "evidence_role": string(128),
}, ("binding_id", "occurrence_id", "source", "byte_start", "byte_end", "coordinate_kind", "evidence_role"))
SESSION = obj({"session_id": string(256), "principal_id": string(256),
               "conversation_label": string(512),
               "state": string(enum=["active", "detached", "abruptly_terminated"])},
              ("session_id", "principal_id", "conversation_label", "state"))
PERSONA = obj({"communication_style": string(2048), "intellectual_dispositions": array(string(512), maximum=64),
               "agent_role": string(512), "responsibilities": array(string(1024), maximum=64),
               "working_identity": string(512)},
              ("communication_style", "intellectual_dispositions", "agent_role", "responsibilities", "working_identity"))
EXECUTION_STATE = obj({"current_focus": string(4096), "active_branch": {"type": ["string", "null"]},
                       "open_questions": array(string(2048), maximum=128),
                       "next_actions": array(string(2048), maximum=128),
                       "latest_checkpoint_id": {"type": ["string", "null"]}},
                      ("current_focus", "open_questions", "next_actions"))
LINEAGE = obj({"capsule": RECORD_REF, "relation_kind": string(128), "rationale": string(4096)},
              ("capsule", "relation_kind", "rationale"))
CONTINUITY_ITEM = obj({
    "item_id": string(256),
    "category": string(enum=["accumulated_knowledge", "active_hypothesis", "disagreement", "decision",
                              "negative_result", "open_question", "obligation", "execution_state",
                              "next_action", "collaboration_history", "source_reference"]),
    "epistemic_status": string(enum=["observed_fact", "hypothesis", "speculation", "personal_interpretation"]),
    "retention_class": string(enum=["core", "active", "reference", "transient"]),
    "summary": string(8192), "detail": {"type": ["string", "null"]},
    "rationale": {"type": ["string", "null"]}, "protected": {"type": "boolean"},
    "retired": {"type": "boolean"}, "retirement_rationale": {"type": ["string", "null"]},
    "inherited_from": {"anyOf": [RECORD_REF, {"type": "null"}]},
    "references": array(RECORD_REF, maximum=256), "external_reference_ids": array(string(256), maximum=256),
    "supersedes_item_id": {"type": ["string", "null"]},
}, ("item_id", "category", "epistemic_status", "retention_class", "summary", "protected", "retired",
    "references", "external_reference_ids"))
RETENTION_POLICY = obj({"protect_unresolved_obligations": {"type": "boolean"},
                        "protect_core_items": {"type": "boolean"},
                        "default_resume_budget_bytes": {"type": ["integer", "null"], "minimum": 1, "maximum": 32768}},
                       ("protect_unresolved_obligations", "protect_core_items"))
CAPSULE_DOCUMENT = obj({
    "schema_version": {"const": 1}, "capsule_id": string(256), "project_id": string(256),
    "curator_principal_id": string(256), "collaborator_principals": array(string(256), maximum=128),
    "status": string(enum=["active", "forked", "merged", "archived"]),
    "archive_rationale": {"type": ["string", "null"]}, "persona_profile": PERSONA,
    "project_orientation": string(16384), "execution_state": EXECUTION_STATE,
    "attached_sessions": array(SESSION, maximum=128), "forked_from": {"anyOf": [LINEAGE, {"type": "null"}]},
    "merged_from": array(LINEAGE, maximum=128), "retention_policy": RETENTION_POLICY,
    "items": array(CONTINUITY_ITEM, maximum=4096),
    "checkpoints": array(obj({"checkpoint_id": string(256), "revision_id": string(256), "commit_id": string(256),
                               "label": string(512), "summary": string(4096),
                               "session_id": {"type": ["string", "null"]},
                               "unsaved_state_note": {"type": ["string", "null"]}},
                              ("checkpoint_id", "revision_id", "commit_id", "label", "summary")), maximum=1024),
}, ("schema_version", "capsule_id", "project_id", "curator_principal_id", "collaborator_principals", "status",
    "persona_profile", "project_orientation", "execution_state", "attached_sessions", "merged_from",
    "retention_policy", "items", "checkpoints"))
TEMPORAL = obj({
    "as_of_event_unix_ms": {"type": ["integer", "null"]},
    "as_of_recorded_unix_ms": {"type": ["integer", "null"]},
    "as_of_knowledge_unix_ms": {"type": ["integer", "null"]},
    "valid_start_unix_ms": {"type": ["integer", "null"]},
    "valid_end_unix_ms": {"type": ["integer", "null"]},
    "max_disclosure_ordinal": {"type": ["integer", "null"], "minimum": 0},
    "holder_id": {"type": ["string", "null"], "maxLength": 256},
    "include_world_truth": {"type": "boolean"},
    "reference_time_unix_ms": {"type": ["integer", "null"]},
    "calendar_id": {"type": ["string", "null"], "maxLength": 128},
}, ("include_world_truth",))
CONTINUATION = obj({
    "cursor_offset": integer(), "domain_id": string(128), "request_digest": string(128),
    "lexical_generation_id": {"type": ["string", "null"], "maxLength": 256},
    "numerical_generation_id": {"type": ["string", "null"], "maxLength": 256},
}, ("cursor_offset", "domain_id", "request_digest"))


def schema_for_legacy(name, base):
    props = dict(base.get("properties", {}))
    required = list(base.get("required", []))
    properties = {"domain": string(128)}
    if name in {"document_publish", "document_patch", "working_observation", "annotation_publish",
                "lifeboat_create", "lifeboat_update", "lifeboat_checkpoint", "lifeboat_prune",
                "lifeboat_fork", "lifeboat_merge", "lifeboat_archive", "view_refresh"}:
        properties["domain"] = {"const": "notebook"}
    properties.update(props)
    for key, shape in list(properties.items()):
        if key == "domain":
            continue
        if isinstance(shape, dict) and shape.get("type") == "string":
            properties[key] = string(4096)
        elif isinstance(shape, dict) and shape.get("type") == "array":
            properties[key] = array(string(4096), maximum=256)
    if "reference" in properties:
        properties["reference"] = RECORD_REF
    if name == "revision_compare":
        properties.update({"older": RECORD_REF, "newer": RECORD_REF})

    # Exact optional request fields accepted by the Rust implementation.
    if name in {"archive_search", "recall"}:
        properties.update({
            "domain": string(128), "limit": integer(1, 32), "max_bytes": integer(1, 16384),
            "max_graph_hops": integer(0, 3),
            "lanes": array(string(enum=["lexical", "temporal", "graph", "first_breath"]), 1, 4),
            "numerical": {"type": "boolean"}, "include_context": {"type": "boolean"},
            "include_trace": {"type": "boolean"}, "families": array(string(enum=FAMILIES), maximum=64),
            "identities": array(string(256), maximum=64), "branch": string(256),
            "temporal": TEMPORAL, "continuation": {"anyOf": [CONTINUATION, {"type": "null"}]},
        })
    if name == "records_list":
        properties.update({"family": string(enum=FAMILIES), "branch": string(256), "limit": integer(1, 128)})
    if name == "source_read":
        properties.update({"length": integer(0, 16384), "offset": integer(), "binary": {"type": "boolean"}})
    if name == "evidence_read":
        properties["binding_id"] = string(256)
    if name == "evidence_list":
        properties["limit"] = integer(1, 32)
    if name in {"research_graph", "graph_explore"}:
        properties.update({
            "roots": array(RECORD_REF, maximum=96), "direction": string(enum=["both", "outgoing", "incoming"]),
            "hops": integer(0, 3), "max_nodes": integer(1, 96), "max_edges": integer(1, 384),
            "limit": integer(1, 96), "kinds": array(string(128), maximum=128),
        })
    if name == "lifeboat_list":
        properties.update({"project_id": string(256), "limit": integer(1, 64)})
    if name == "capability_check":
        properties["inputs"] = array(RECORD_REF, maximum=128)
    if name == "foxglove_perspective":
        properties.update({"holder": string(256), "chapter": integer(), "include_world_truth": {"type": "boolean"},
                           "limit": integer(1, 96)})
    if name == "document_publish":
        properties.update({"expected_revision": string(256), "shared": {"type": "boolean"},
                           "target": RECORD_REF, "source_binding": SOURCE_BINDING})
    if name == "document_patch":
        properties.update({"start": integer(), "end": integer()})
    if name in {"working_observation", "annotation_publish"}:
        properties.update({"target": RECORD_REF, "source_binding": SOURCE_BINDING, "shared": {"type": "boolean"}})
    if name == "view_refresh":
        pass

    capsule = {"domain_id": {"const": "notebook"}, "local_id": string(256)}
    capsule_key = obj(capsule, ("domain_id", "local_id"))
    capsule_ref = obj({"key": capsule_key, "revision_id": string(256)}, ("key", "revision_id"))
    if name in {"lifeboat_create", "lifeboat_update", "lifeboat_checkpoint", "lifeboat_prune",
                "lifeboat_fork", "lifeboat_merge", "lifeboat_archive", "lifeboat_resume"}:
        req = properties["request"].setdefault("properties", {})
        if name == "lifeboat_create":
            req.update({"key": capsule_key, "revision_id": string(256), "access_tier": string(enum=["private", "domain_shared"]),
                        "title": string(512), "document": CAPSULE_DOCUMENT, "initial_session": SESSION,
                        "commit_id": string(256), "idempotency_key": string(256)})
            needed = ["key", "revision_id", "access_tier", "title", "document", "commit_id", "idempotency_key"]
        elif name == "lifeboat_update":
            req.update({"key": capsule_key, "expected_current_revision_id": string(256), "revision_id": string(256),
                        "title": string(512), "access_tier": string(enum=["private", "domain_shared"]),
                        "persona_profile": PERSONA, "project_orientation": string(16384), "execution_state": EXECUTION_STATE,
                        "add_collaborators": array(string(256), maximum=128), "remove_collaborators": array(string(256), maximum=128),
                        "upsert_items": array(CONTINUITY_ITEM, maximum=4096), "session_updates": array(SESSION, maximum=128),
                        "commit_id": string(256), "idempotency_key": string(256)})
            needed = ["key", "expected_current_revision_id", "revision_id", "add_collaborators", "remove_collaborators",
                      "upsert_items", "session_updates", "commit_id", "idempotency_key"]
        elif name == "lifeboat_checkpoint":
            req.update({"key": capsule_key, "expected_current_revision_id": string(256), "revision_id": string(256),
                        "checkpoint_id": string(256), "label": string(512), "summary": string(4096), "session": SESSION,
                        "execution_state": EXECUTION_STATE, "unsaved_state_note": string(4096),
                        "commit_id": string(256), "idempotency_key": string(256)})
            needed = ["key", "expected_current_revision_id", "revision_id", "checkpoint_id", "label", "summary", "commit_id", "idempotency_key"]
        elif name == "lifeboat_prune":
            req.update({"key": capsule_key, "expected_current_revision_id": string(256), "revision_id": string(256),
                        "condense_items": array(obj({"item_id": string(256), "condensed_summary": string(8192),
                            "preserve_references": array(RECORD_REF, maximum=256), "rationale": string(4096)},
                            ("item_id", "condensed_summary", "preserve_references", "rationale")), maximum=4096),
                        "retire_items": array(obj({"item_id": string(256), "rationale": string(4096)}, ("item_id", "rationale")), maximum=4096),
                        "drop_transient_ids": array(string(256), maximum=4096), "commit_id": string(256), "idempotency_key": string(256)})
            needed = ["key", "expected_current_revision_id", "revision_id", "condense_items", "retire_items", "drop_transient_ids", "commit_id", "idempotency_key"]
        elif name == "lifeboat_fork":
            req.update({"source": capsule_ref, "target_key": capsule_key, "target_revision_id": string(256),
                        "title": string(512), "curator_principal_id": string(256), "rationale": string(4096),
                        "initial_session": SESSION, "commit_id": string(256), "idempotency_key": string(256)})
            needed = ["source", "target_key", "target_revision_id", "rationale", "commit_id", "idempotency_key"]
        elif name == "lifeboat_merge":
            choice = obj({"item_id": string(256), "choice": string(enum=["keep_target", "take_source"])}, ("item_id", "choice"))
            req.update({"target_key": capsule_key, "expected_target_revision_id": string(256), "new_target_revision_id": string(256),
                        "source_capsule": capsule_ref, "include_item_ids": array(string(256), maximum=4096),
                        "conflict_resolutions": array(choice, maximum=4096), "rationale": string(4096),
                        "commit_id": string(256), "idempotency_key": string(256)})
            needed = ["target_key", "expected_target_revision_id", "new_target_revision_id", "source_capsule", "conflict_resolutions", "rationale", "commit_id", "idempotency_key"]
        elif name == "lifeboat_archive":
            req.update({"key": capsule_key, "expected_current_revision_id": string(256), "revision_id": string(256),
                        "rationale": string(4096), "commit_id": string(256), "idempotency_key": string(256)})
            needed = ["key", "expected_current_revision_id", "revision_id", "rationale", "commit_id", "idempotency_key"]
        else:
            req = obj({"capsule": capsule_ref, "max_bytes": integer(1, 12000),
                       "expand_item_ids": array(string(256), maximum=64), "expand_references": {"const": False},
                       "reference_excerpt_bytes": integer(0, 2048)},
                      ("capsule", "expand_item_ids", "expand_references", "reference_excerpt_bytes"))
            needed = None
        if needed is not None:
            properties["request"] = obj(req, needed)
    if name == "lifeboat_read":
        properties["reference"] = capsule_ref

    # Keep exact original required fields, close each top-level request, and attach the shared typed definitions.
    root = obj(properties, required)
    return root
