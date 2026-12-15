use orraenix_workspace::{HostConfig, Workspace, fixture};
use serde_json::{Value, json};
use std::{
    io::{BufRead, BufReader, Write},
    path::Path,
    process::{Child, ChildStdin, ChildStdout, Command, Stdio},
};

struct Client {
    p: Child,
    input: ChildStdin,
    output: BufReader<ChildStdout>,
    sequence: u64,
}
impl Client {
    fn start(path: &Path) -> Self {
        let mut p = Command::new(env!("CARGO_BIN_EXE_orraenix-workspace"))
            .args(["serve"])
            .arg(path)
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .spawn()
            .unwrap();
        let mut c = Self {
            input: p.stdin.take().unwrap(),
            output: BufReader::new(p.stdout.take().unwrap()),
            p,
            sequence: 0,
        };
        assert_eq!(
            c.request("initialize", json!({"protocolVersion":"2024-11-05"}))["result"]["serverInfo"]
                ["name"],
            "orraenix-workspace"
        );
        c
    }
    fn request(&mut self, method: &str, params: Value) -> Value {
        self.sequence += 1;
        writeln!(
            self.input,
            "{}",
            json!({"jsonrpc":"2.0","id":self.sequence,"method":method,"params":params})
        )
        .unwrap();
        let mut result = String::new();
        assert!(self.output.read_line(&mut result).unwrap() > 0);
        let value: Value = serde_json::from_str(&result).unwrap();
        assert_eq!(value["id"], self.sequence);
        value
    }
    fn call(&mut self, name: &str, args: Value) -> Result<Value, String> {
        let v = self.request("tools/call", json!({"name":name,"arguments":args}));
        let text = v["result"]["content"][0]["text"]
            .as_str()
            .unwrap_or_default();
        if v["result"]["isError"] == true {
            Err(text.into())
        } else {
            Ok(serde_json::from_str(text).unwrap_or(v))
        }
    }
}
impl Drop for Client {
    fn drop(&mut self) {
        let _ = self.p.kill();
        let _ = self.p.wait();
    }
}
fn ref_json(d: &str, k: &str, r: &str) -> Value {
    json!(fixture::reference(d, k, r))
}

#[test]
fn scientist_workbench_over_stdio_and_independent_phoenix_session() {
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path().join("workbench");
    fixture::create(&root).unwrap();
    let mut c = Client::start(&root.join("scientist-host.json"));
    let mut phoenix = Workspace::open(
        serde_json::from_slice::<HostConfig>(
            &std::fs::read(root.join("phoenix-host.json")).unwrap(),
        )
        .unwrap(),
    )
    .unwrap();
    let result = c.request("tools/list", json!({}));
    assert!(result["result"]["tools"].as_array().unwrap().len() >= 30);
    let domains = c.call("workspace_discover", json!({})).unwrap();
    assert!(
        domains["domains"]
            .as_array()
            .unwrap()
            .contains(&json!("notebook"))
    );

    let campaign = c
        .call(
            "record_current",
            json!({"domain":"library","local_id":"alignment-project"}),
        )
        .unwrap();
    assert_eq!(campaign["revision_id"], "project-1");
    let legacy = c
        .call(
            "legacy_resolve",
            json!({"domain":"library","source_system":"kammi-v3-fixture",
        "source_key":"research:run:alignment:01"}),
        )
        .unwrap();
    assert_eq!(legacy["local_id"], "alignment-run");
    let capsule = c
        .call(
            "lifeboat_list",
            json!({"domain":"notebook","project_id":"alignment"}),
        )
        .unwrap();
    assert_eq!(capsule[0]["revision_id"], "capsule-1");
    let resumed = c
        .call(
            "lifeboat_resume",
            json!({"domain":"notebook","request":{
                "capsule":ref_json("notebook","alignment-lifeboat","capsule-1"),"max_bytes":12000,
                "expand_item_ids":[],"expand_references":false,"reference_excerpt_bytes":0
            }}),
        )
        .unwrap();
    assert!(
        resumed
            .to_string()
            .contains("Preserve independent disagreements")
    );
    let orientation = c
        .call(
            "project_orientation",
            json!({"domain":"notebook","local_id":"alignment-orientation"}),
        )
        .unwrap();
    assert_eq!(orientation["current_ready"], true);
    assert!(
        orientation["payload"]["items"]
            .as_array()
            .is_some_and(|v| !v.is_empty())
    );
    let search = c
        .call(
            "archive_search",
            json!({"domains":["library","notebook"],"query":"alignment","limit":12}),
        )
        .unwrap();
    let reports = search["domains"].as_array().unwrap();
    assert_eq!(reports.len(), 2);
    for d in reports {
        assert!(d["records"].as_array().is_some_and(|v| !v.is_empty()));
    }
    assert!(!search.to_string().contains("Private sentinel"));
    let graph = c
        .call(
            "research_graph",
            json!({"domain":"notebook",
        "roots":[ref_json("notebook","alignment-note","note-1")],"hops":3}),
        )
        .unwrap();
    for relation in ["extends", "inspired_by", "tested_by", "produced"] {
        assert!(
            graph["edges"]
                .as_array()
                .unwrap()
                .iter()
                .any(|e| e["origin"] == "recorded" && e["relation"]["relation_kind"] == relation),
            "{graph}"
        );
    }
    let evidence = c
        .call(
            "evidence_read",
            json!({"domain":"library",
        "reference":ref_json("library","alignment-run","run-1"),"binding_id":"alignment-evidence"}),
        )
        .unwrap();
    let bytes: Vec<u8> = serde_json::from_value(evidence["data"].clone()).unwrap();
    assert_eq!(bytes, fixture::SOURCE.as_bytes());
    let capability = c
        .call(
            "capability_check",
            json!({"domain":"library",
        "reference":ref_json("library","alignment-integrity","cap-1"),"schema_tag":"source/v1",
        "inputs":[ref_json("library","alignment-artifact","artifact-1")]}),
        )
        .unwrap();
    assert_eq!(capability[0]["outcome"], "applicable_and_authorized");
    let procedure = c
        .call(
            "procedure_read",
            json!({"domain":"library","local_id":"alignment-integrity-procedure"}),
        )
        .unwrap();
    assert_eq!(procedure["steps"].as_array().unwrap().len(), 1);
    let procedure = c
        .call(
            "record_current",
            json!({"domain":"library","local_id":"alignment-integrity-procedure"}),
        )
        .unwrap();
    let receipt_graph = c
        .call(
            "research_graph",
            json!({"domain":"library","roots":[
        {"key":procedure["key"],"revision_id":procedure["revision_id"]}],"hops":1}),
        )
        .unwrap();
    assert!(
        receipt_graph["edges"]
            .as_array()
            .unwrap()
            .iter()
            .any(|edge| edge["relation"]["relation_kind"] == "tested_by"
                && edge["relation"]["to"]["key"]["local_id"] == "cap-out-fixture-verification")
    );
    let task = c
        .call(
            "task_read",
            json!({"domain":"notebook","local_id":"alignment-obligation"}),
        )
        .unwrap();
    assert_eq!(task[1]["objective"], "Repeat the negative control");
    let work = json!({"domain":"notebook","title":"Scientist alignment observation","local_id":"scientist-observation",
        "operation_id":"observation","text":"Working only: a new observation","shared":true,
        "target":ref_json("notebook","alignment-note","note-1")});
    let published = c.call("working_observation", work.clone()).unwrap();
    assert_eq!(
        c.call("working_observation", work).unwrap()["receipt"]["replayed"],
        true
    );
    let stored = phoenix
        .call(
            "record_inspect",
            &json!({"domain":"notebook","reference":published["reference"]}),
        )
        .unwrap();
    assert_eq!(stored["lifecycle"], "working");
    assert_eq!(stored["owner_principal_id"], fixture::SCIENTIST);
    let checkpoint=c.call("lifeboat_checkpoint",json!({"domain":"notebook","request":{
        "key":{"domain_id":"notebook","local_id":"alignment-lifeboat"},"expected_current_revision_id":"capsule-1",
        "revision_id":"capsule-2","checkpoint_id":"scientist-checkpoint","label":"Reviewed",
        "summary":"Reviewed the source and published a working observation.",
        "session":null,"execution_state":null,"unsaved_state_note":null,
        "commit_id":"science-ckpt-1","idempotency_key":"science-ckpt-1"
    }})).unwrap();
    assert_eq!(checkpoint["revision_id"], "capsule-2");
    drop(c);
    let mut c = Client::start(&root.join("scientist-host.json"));
    let summary = c
        .call(
            "lifeboat_list",
            json!({"domain":"notebook","project_id":"alignment"}),
        )
        .unwrap();
    assert_eq!(summary[0]["revision_id"], "capsule-2");
    let early = c
        .call(
            "foxglove_perspective",
            json!({"domain":"foxglove","branch":"main","chapter":1}),
        )
        .unwrap();
    assert!(early.to_string().contains("chapter-one"));
    assert!(!early.to_string().contains("chapter-nine"));
}

#[test]
fn stale_private_scope_and_capability_checks_fail_closed() {
    let t = tempfile::tempdir().unwrap();
    let root = t.path().join("closed");
    fixture::create(&root).unwrap();
    let mut c = Client::start(&root.join("scientist-host.json"));
    for (name, args) in [
        (
            "workspace_discover",
            json!({"principal_id":"fixture-owner"}),
        ),
        (
            "record_current",
            json!({"domain":"library","local_id":"private-fixture"}),
        ),
        (
            "record_current",
            json!({"domain":"sealed","local_id":"missing"}),
        ),
        (
            "capability_invoke",
            json!({"domain":"notebook","request":{}}),
        ),
        (
            "source_read",
            json!({"domain":"library","reference":ref_json("library","alignment-artifact","artifact-1"),"length":90000}),
        ),
    ] {
        assert!(c.call(name, args).is_err(), "{name}");
    }
    let mut cmd = json!({"domain":"notebook","title":"Owned note","local_id":"owned-note","operation_id":"v1","text":"before","shared":true});
    let first = c.call("document_publish", cmd.clone()).unwrap();
    cmd["expected_revision"] = first["reference"]["revision_id"].clone();
    cmd["operation_id"] = json!("v2");
    cmd["text"] = json!("after");
    let second = c.call("document_publish", cmd.clone()).unwrap();
    cmd["operation_id"] = json!("stale");
    cmd["text"] = json!("lost write");
    assert_eq!(
        c.call("document_publish", cmd).unwrap_err(),
        "STALE_REVISION"
    );
    let c2 = c
        .call(
            "record_current",
            json!({"domain":"notebook","local_id":"owned-note"}),
        )
        .unwrap();
    assert_eq!(c2["revision_id"], second["reference"]["revision_id"]);
    assert_eq!(
        c.call(
            "source_read",
            json!({"domain":"notebook","reference":second["reference"],"length":5})
        )
        .unwrap()["data"],
        "after"
    );
    let third = c.call("document_patch",json!({"domain":"notebook","local_id":"owned-note",
        "expected_revision":second["reference"]["revision_id"],"operation_id":"append","text":"🦊"})).unwrap();
    assert_eq!(
        c.call(
            "document_patch",
            json!({"domain":"notebook","local_id":"owned-note",
        "expected_revision":third["reference"]["revision_id"],"operation_id":"invalid-utf8",
        "start":6,"end":7,"text":"x"})
        )
        .unwrap_err(),
        "INVALID_UTF8_BOUNDARY"
    );
    let historical = c
        .call(
            "revision_compare",
            json!({"domain":"notebook",
        "older":first["reference"],"newer":third["reference"]}),
        )
        .unwrap();
    assert_eq!(historical["digest_changed"], true);
    assert_eq!(historical["older"]["is_current"], false);
}

#[test]
fn scientist_forks_and_prunes_without_owner_intervention() {
    let dir = tempfile::tempdir().unwrap();
    let root = dir.path().join("capsule");
    fixture::create(&root).unwrap();
    let mut scientist = Client::start(&root.join("scientist-host.json"));
    let fork=scientist.call("lifeboat_fork",json!({"domain":"notebook","request":{
        "source":ref_json("notebook","alignment-lifeboat","capsule-1"),
        "target_key":{"domain_id":"notebook","local_id":"forked-orientation"},
        "target_revision_id":"fork-1","title":"Independent alternative","curator_principal_id":null,
        "rationale":"Preserve an independent interpretation","initial_session":null,
        "commit_id":"fixture-fork-c","idempotency_key":"fixture-fork-i"
    }})).unwrap();
    assert_eq!(fork["revision_id"], "fork-1");
    let fork_ref = ref_json("notebook", "forked-orientation", "fork-1");
    let state = scientist
        .call(
            "lifeboat_read",
            json!({"domain":"notebook","reference":fork_ref}),
        )
        .unwrap();
    assert_eq!(
        state["document"]["persona_profile"]["working_identity"],
        "Alignment scientist"
    );
    let mut prune = json!({"domain":"notebook","request":{
        "key":fork_ref["key"],"expected_current_revision_id":"fork-1","revision_id":"fork-2",
        "condense_items":[],"retire_items":[],"drop_transient_ids":["open-control"],
        "commit_id":"forbidden-drop-c","idempotency_key":"forbidden-drop-i"
    }});
    assert!(scientist.call("lifeboat_prune", prune.clone()).is_err());
    let mut transient = state["document"]["items"][0].clone();
    transient["item_id"] = json!("temporary-thought");
    transient["category"] = json!("open_question");
    transient["retention_class"] = json!("transient");
    transient["protected"] = json!(false);
    transient["summary"] = json!("Temporary alternate explanation");
    scientist.call("lifeboat_update",json!({"domain":"notebook","request":{
        "key":fork_ref["key"],"expected_current_revision_id":"fork-1","revision_id":"fork-2",
        "title":null,"access_tier":null,"persona_profile":null,"project_orientation":null,
        "execution_state":null,"add_collaborators":[],"remove_collaborators":[],"upsert_items":[transient],
        "session_updates":[],"commit_id":"fixture-transient-c","idempotency_key":"fixture-transient-i"
    }})).unwrap();
    prune["request"]["expected_current_revision_id"] = json!("fork-2");
    prune["request"]["revision_id"] = json!("fork-3");
    prune["request"]["drop_transient_ids"] = json!(["temporary-thought"]);
    prune["request"]["commit_id"] = json!("fixture-prune-c");
    prune["request"]["idempotency_key"] = json!("fixture-prune-i");
    let pruned = scientist.call("lifeboat_prune", prune).unwrap();
    assert_eq!(pruned["revision_id"], "fork-3");
    let updated = scientist
        .call(
            "lifeboat_read",
            json!({"domain":"notebook",
        "reference":ref_json("notebook","forked-orientation","fork-3")}),
        )
        .unwrap();
    assert_eq!(updated["document"]["items"].as_array().unwrap().len(), 1);
    assert_eq!(updated["document"]["items"][0]["item_id"], "open-control");
    assert_eq!(updated["document"]["items"][0]["protected"], true);
}

#[test]
fn scoped_library_registration_keeps_proposals_separate_from_authority() {
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path().join("register");
    fixture::create(&root).unwrap();
    let config = root.join("scientist-host.json");
    let mut host: Value = serde_json::from_slice(&std::fs::read(&config).unwrap()).unwrap();
    host["writable"] = json!(["library", "notebook"]);
    std::fs::write(&config, serde_json::to_vec(&host).unwrap()).unwrap();
    let mut client = Client::start(&config);
    let mut publish = json!({"domain":"library","request":{
        "commit_id":"client-label","idempotency_key":"fixture-proposed-run",
        "records":[{
            "key":{"domain_id":"library","local_id":"research:run:fixture:proposed"},
            "revision_id":"fixture-proposed-v1","expected_current_revision_id":null,
            "format_id":"text/utf-8","schema_id":"orraenix/scientific-test/v1","payload":[110,117,108,108],
            "envelope":{"schema_version":1,"lifecycle":"proposed","access_tier":"domain_shared",
                "owner_principal_id":"fixture-scientist","branch_id":null,"title":"Proposed null run",
                "family_data":{"family":"scientific","record":{"kind":"run","status":"proposed",
                    "campaign_id":"alignment","negative_reason":"no detected effect"}},
                "authority_evidence":null,"authority_rationale":null},
            "source_bindings":[],"temporal_coordinates":[]
        }],"relations":[],"cross_domain_grants":[],"external_references":[],"legacy_mappings":[]
    }});
    let first = client.call("research_publish", publish.clone()).unwrap();
    assert_eq!(first["replayed"], false);
    assert_eq!(
        client.call("research_publish", publish.clone()).unwrap()["replayed"],
        true
    );
    publish["request"]["idempotency_key"] = json!("not-a-promotion");
    publish["request"]["records"][0]["envelope"]["lifecycle"] = json!("governing");
    assert!(client.call("research_publish", publish).is_err());
    let found = client
        .call(
            "record_inspect",
            json!({"domain":"library","reference":first["records"][0]}),
        )
        .unwrap();
    assert_eq!(found["lifecycle"], "proposed");
}

#[test]
fn graph_snapshot_and_workspace_discover_advertise_and_pin_recorded_relations() {
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path().join("graph-snap");
    fixture::create(&root).unwrap();
    let mut client = Client::start(&root.join("scientist-host.json"));

    // workspace_discover must advertise graph_snapshot & semantics truthfully.
    let discover = client.call("workspace_discover", json!({})).unwrap();
    let cap = &discover["graph_capabilities"];
    assert_eq!(cap["semantics"], "recorded_relations_not_entailment");
    assert_eq!(cap["revision_bound"], true);
    let tools = cap["tools"].as_array().unwrap();
    assert!(tools.contains(&json!("research_graph")));
    assert!(tools.contains(&json!("graph_snapshot")));

    // Fetch full snapshot across library + notebook.
    let snap = client
        .call(
            "graph_snapshot",
            json!({"domains":["library","notebook"],"max_nodes":1024,"max_edges":2048}),
        )
        .unwrap();
    assert_eq!(snap["schema"], "orraenix.graph_snapshot/v1");
    assert_eq!(snap["unchanged"], false);
    assert_eq!(snap["semantics"], "recorded_relations_not_entailment");
    let commit = snap["generation_commit_id"].as_str().unwrap().to_owned();
    assert!(!commit.is_empty());
    assert!(!snap["nodes"].as_array().unwrap().is_empty());
    assert!(!snap["edges"].as_array().unwrap().is_empty());
    assert!(!snap.to_string().contains("private-fixture"));

    // Passing known_commit_id short-circuits cleanly with unchanged=true.
    let unchanged = client
        .call(
            "graph_snapshot",
            json!({"domains":["library","notebook"],"known_commit_id":commit}),
        )
        .unwrap();
    assert_eq!(unchanged["unchanged"], true);
    assert!(unchanged["nodes"].as_array().unwrap().is_empty());
    assert!(unchanged["edges"].as_array().unwrap().is_empty());

    // Unauthorized domain fails closed.
    assert!(
        client
            .call("graph_snapshot", json!({"domains":["sealed"]}))
            .is_err()
    );
}
