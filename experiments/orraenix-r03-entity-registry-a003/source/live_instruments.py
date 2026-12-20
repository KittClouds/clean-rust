"""Host bindings for the existing native Workbench and frozen Arm D runner."""

import hashlib
import json
import math
import os
from pathlib import Path
import subprocess
import tempfile

from workbench import PREFIX, Workbench, problem, validate_deferred_request

SCHEMA = "phoenix-story-boundary-shadow-v1"
ARM = "freeze01_small_hybrid_armD"
MAX_MENTIONS = 256
MAX_RUNNER_OUTPUT = 2 * 1024 * 1024
RUNNER_SHA256 = "a16e6bfed5d9bda2518d6f7bb62438e9e791429118d76c8648a7c89876b32cfb"
REGISTRY_FORMAT = "phoenix.native.entity-registry/v1"
MAX_REGISTRY_BYTES = 4 * 1024 * 1024
EMPTY_REGISTRY = b'{"revision":0,"entities":[]}'


def sha(data):
    return hashlib.sha256(data).hexdigest()


def envelope(data):
    return {"result": {"content": [{"type": "text", "text": json.dumps(data, ensure_ascii=False)}]}}


def decoded(reply):
    result = reply.get("result", {})
    if "error" in reply or result.get("isError"):
        return None
    blocks = result.get("content", [])
    return json.loads(blocks[0]["text"]) if blocks else None


class FrozenNer:
    def __init__(self, root, expected_manifest, registry_config):
        self.schema = root / "story-v1.json"
        self.config = json.loads((root / "armd.json").read_bytes())
        manifest = (root / "assets.json").read_bytes()
        if sha(manifest) != expected_manifest:
            raise ValueError("Phoenix R06 asset manifest mismatch")
        paths = {Path(path).resolve(): digest for path, digest in json.loads(manifest)}
        runner = Path(self.config["runner"]).resolve()
        ort = Path(self.config["ort"]).resolve()
        model = Path(self.config["model"]).resolve()
        required = {runner, ort, self.schema.resolve(), model / "encoder_fp16.onnx",
                    model / "tokenizer.json", model / "fast_manifest.json"}
        required.update(model / f"gather_boundary_L{n}_fp32.onnx" for n in (64, 128, 256, 320, 384, 448, 512))
        if paths.get(runner) != RUNNER_SHA256 or not required <= paths.keys():
            raise ValueError("Frozen Arm D asset identity is incomplete")
        for path, expected in paths.items():
            with path.open("rb") as source:
                if hashlib.file_digest(source, "sha256").hexdigest() != expected:
                    raise ValueError("Frozen Arm D asset digest mismatch")
        schema = json.loads(self.schema.read_bytes())
        if schema["schema_id"] != SCHEMA:
            raise ValueError("Frozen Arm D schema mismatch")
        self.labels = set(schema["labels"])
        self._load_registry(registry_config)

    def _load_registry(self, registry_config):
        required = {"path", "sha256", "format", "revision", "permitted_domains"}
        if not isinstance(registry_config, dict) or set(registry_config) != required:
            raise ValueError("Entity-registry admission is incomplete")
        if registry_config["format"] != REGISTRY_FORMAT or type(registry_config["revision"]) is not int:
            raise ValueError("Entity-registry format or revision is unsupported")
        domains = registry_config["permitted_domains"]
        if domains != ["foxglove"]:
            raise ValueError("Entity-registry domain admission is unsupported")
        digest = registry_config["sha256"]
        if not isinstance(digest, str) or len(digest) != 64 or any(c not in "0123456789abcdef" for c in digest):
            raise ValueError("Entity-registry digest is malformed")
        self.registry_path = Path(registry_config["path"]).resolve(strict=True)
        raw = self.registry_path.read_bytes()
        if len(raw) > MAX_REGISTRY_BYTES or sha(raw) != digest:
            raise ValueError("Entity-registry size or pinned digest mismatch")
        registry = json.loads(raw)
        if (registry.get("format") != REGISTRY_FORMAT
                or registry.get("revision") != registry_config["revision"]
                or not isinstance(registry.get("entities"), list)
                or len(registry["entities"]) > 4096):
            raise ValueError("Entity-registry header or entity count is invalid")
        self.registry_revision = registry["revision"]
        self.registry_sha256 = digest
        self.registry_domains = frozenset(domains)
        self.registry_entity_count = len(registry["entities"])

        # Match the frozen R06 rescue admission rules. Preserve only entries whose
        # provenance source is enabled, and resolve duplicate labels by the same
        # highest-mention-count rule. Equal top counts remain explicitly ambiguous.
        grouped = {}
        ids = set()
        for entity in registry["entities"]:
            if not isinstance(entity, dict):
                raise ValueError("Entity-registry entry is not an object")
            entity_id = entity.get("id")
            label = entity.get("label")
            kind = entity.get("kind")
            count = entity.get("ner_mention_count", 0)
            sources = entity.get("sources")
            if (type(entity_id) is not int or not 0 < entity_id < 2**64 or entity_id in ids
                    or not isinstance(label, str) or not isinstance(kind, str)
                    or type(count) is not int or count < 0 or not isinstance(sources, dict)):
                raise ValueError("Entity-registry entry has an invalid identity or provenance")
            ids.add(entity_id)
            if sources.get("ner") is not True and sources.get("user_tagged") is not True:
                continue
            label = label.strip()
            if (len(label) < 2 or not label[0].isupper() or " and " in label
                    or label == "BLEEP" or label.startswith("Welcome to ") or count < 1):
                continue
            item = {
                "id": entity_id,
                "label": label,
                "kind": kind,
                "custom_kind": entity.get("custom_kind"),
                "ner_mention_count": count,
            }
            current = grouped.get(label)
            if current is None or count > current["count"]:
                grouped[label] = {"count": count, "winner": item, "ambiguous": False}
            elif count == current["count"] and entity_id != current["winner"]["id"]:
                current["ambiguous"] = True
        self.registry_winners = {}
        self.registry_ambiguous = set()
        runner_entities = []
        for label, item in grouped.items():
            if item["ambiguous"]:
                self.registry_ambiguous.add(label)
                continue
            winner = item["winner"]
            self.registry_winners[label] = winner
            # Arm D ignores id, while the Inspector adapter retains it for exact
            # post-run resolution. The runner still receives its native fields.
            runner_entities.append({
                "id": winner["id"], "label": winner["label"], "kind": winner["kind"],
                "custom_kind": winner["custom_kind"],
                "ner_mention_count": winner["ner_mention_count"],
            })
        self.registry_surface_count = len(runner_entities)
        self.runner_registry_bytes = json.dumps(
            {"revision": self.registry_revision, "entities": runner_entities},
            ensure_ascii=False, separators=(",", ":"),
        ).encode("utf-8")

    def _assert_registry_current(self):
        try:
            raw = self.registry_path.read_bytes()
        except OSError as exc:
            raise ValueError("Entity-registry is unavailable; restart after authorized refresh") from exc
        if len(raw) > MAX_REGISTRY_BYTES or sha(raw) != self.registry_sha256:
            raise ValueError("Entity-registry changed after activation; restart after authorized refresh")

    def extract(self, source, offset, domain=None):
        source_sha = sha(source)
        registry_admitted = domain in self.registry_domains
        registry_bytes = self.runner_registry_bytes if registry_admitted else EMPTY_REGISTRY
        if registry_admitted:
            self._assert_registry_current()
        cfg = self.config
        env = dict(os.environ)
        env["ORT_DYLIB_PATH"] = cfg["ort"]
        env["PATH"] = os.pathsep.join([*cfg["dll_dirs"], env.get("PATH", "")])
        with tempfile.TemporaryDirectory(prefix="orraenix-ner-") as tmp:
            tmp = Path(tmp)
            document = tmp / "region.md"
            registry = tmp / "registry.json"
            output = tmp / "mentions.jsonl"
            receipt = tmp / "receipt.json"
            document.write_bytes(source)
            registry.write_bytes(registry_bytes)
            subprocess.run(
                [cfg["runner"], "fast-census", "--arm", ARM, "--device", "cuda",
                 "--precision", "fp16-enc-fp32-head", "--io-binding", "true",
                 "--batch-size", "8", "--mode", "rescue", "--chunk-words", "384",
                 "--overlap-words", "64", "--threshold", "0.5", "--warmup", "0", "--runs", "1",
                 "--model", cfg["model"], "--schema", str(self.schema), "--document", str(document),
                 "--registry", str(registry), "--output-jsonl", str(output), "--receipt", str(receipt)],
                env=env, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL, creationflags=subprocess.CREATE_NO_WINDOW,
                timeout=30, check=True,
            )
            if receipt.stat().st_size > 256 * 1024 or output.stat().st_size > MAX_RUNNER_OUTPUT:
                raise ValueError("Frozen Arm D output exceeds admission")
            report = json.loads(receipt.read_bytes())
            if (report["arm"] != ARM or report["document_sha256"] != source_sha
                    or report["windows_total"] != report["windows_neural"]
                    or report["invalid_ranges"] != 0):
                raise ValueError("Frozen Arm D receipt failed source or coverage validation")
            if registry_admitted:
                self._assert_registry_current()
                if report["registry_surfaces"] != self.registry_surface_count:
                    raise ValueError("Arm D registry surface count differs from the admitted snapshot")
            elif report["registry_surfaces"] != 0:
                raise ValueError("Arm D used a registry outside its admitted domain")
            mentions = []
            count = 0
            with output.open("rb") as rows:
                for line in rows:
                    row = json.loads(line)
                    start, end, score = row["start"], row["end"], row["score"]
                    if (row["document_sha256"] != source_sha or row["schema_id"] != SCHEMA
                            or not 0 <= start < end <= len(source)
                            or row["label"] not in self.labels or not math.isfinite(score)
                            or not 0 <= score <= 1 or source[start:end] != row["text"].encode()
                            or row["provenance"] not in {f"neural_{ARM}", "deterministic_registry"}):
                        raise ValueError("Frozen Arm D returned an invalid source observation")
                    count += 1
                    if count <= MAX_MENTIONS:
                        identity = self.registry_winners.get(row["text"]) if registry_admitted else None
                        ambiguous = registry_admitted and row["text"] in self.registry_ambiguous
                        if row["provenance"] == "deterministic_registry" and identity is None:
                            raise ValueError("Registry-rescued surface has no unique canonical entity identity")
                        mentions.append({
                            "start_byte": offset + start, "end_byte": offset + end,
                            "label": row["label"], "score": score,
                            "provenance": row["provenance"],
                            "entity_id": str(identity["id"]) if identity else None,
                            "identity_resolution": (
                                "exact_registry_label" if identity else
                                "ambiguous_registry_label" if ambiguous else
                                "not_admitted_for_domain" if not registry_admitted else
                                "not_in_registry"
                            ),
                        })
            if count != report["retained_mentions"]:
                raise ValueError("Frozen Arm D receipt count mismatch")
        return {"mentions": mentions, "total_mentions": count,
                "source_slice_sha256": source_sha, "windows": report["windows_total"],
                "neural_windows": report["windows_neural"],
                "registry_entries": self.registry_entity_count if registry_admitted else 0,
                "registry_surfaces": report["registry_surfaces"],
                "registry_revision": self.registry_revision if registry_admitted else 0,
                "registry_sha256": self.registry_sha256 if registry_admitted else None,
                "registry_scope": "foxglove" if registry_admitted else None,
                "deterministic_rescued": report["deterministic_rescued_window_hits"]}


class LiveWorkbench(Workbench):
    def __init__(self, worker, config, *, legacy_worker, legacy_config, ner, admissions):
        super().__init__(worker, config, legacy_worker=legacy_worker, legacy_config=legacy_config)
        self.ner = ner
        self.instrument_admissions = admissions
        if ner is not None:
            self.tools[PREFIX + "ner_extract"]["description"] = (
                "Run frozen GLiNER Small Arm D on one authorized, revision-pinned UTF-8 source interval. "
                "Returns byte spans, labels, scores, and provenance for the fixed story-boundary schema."
            )

    def dispatch(self, method, params):
        name = params.get("name")
        if method == "tools/call" and name == PREFIX + "workspace_discover":
            value = decoded(super().dispatch(method, params))
            if value is not None:
                allowed = set(value["domains"])
                value["instruments"] = {
                    tool: {d: pin for d, pin in by_domain.items() if d in allowed}
                    for tool, by_domain in self.instrument_admissions.items()
                }
                return envelope(value)
        if method != "tools/call" or name != PREFIX + "ner_extract":
            return super().dispatch(method, params)
        args = params.get("arguments")
        if not isinstance(args, dict):
            return problem(-32602, "Invalid extraction arguments.")
        expected = {"domain", "reference", "start_byte", "end_byte", "content_digest", "schema_id"}
        if args.keys() != expected:
            return problem(-32602, "Extraction arguments must match the declared schema.")
        invalid = validate_deferred_request("ner_extract", args, self.domains)
        if invalid:
            return problem(-32602, invalid)
        if args["domain"] != args["reference"]["key"]["domain_id"]:
            return problem(-32602, "Source and request domain must match.")
        return self.extract(args)

    def extract(self, args):
        domain, ref = args["domain"], args["reference"]
        start, end, digest = args["start_byte"], args["end_byte"], args["content_digest"]
        binding = {"domain": domain, "reference": ref}
        base = {"schema": "orraenix.ner_extract/v1", **binding, "content_digest": digest,
                "schema_id": SCHEMA, "start_byte": start, "end_byte": end,
                "producer": "FREEZE-01-SMALL-HYBRID-ARMD",
                "registry_policy": "Phoenix R05 registry revision 2, exact labels, foxglove domain only"}
        def refusal(status, stage):
            return envelope({**base, "status": status, "complete": False, "stage": stage})

        if self.ner is None:
            return refusal("unavailable", "frozen_runner_admission")

        def pinned_source():
            return decoded(super(LiveWorkbench, self).dispatch("tools/call", {
                "name": PREFIX + "record_inspect", "arguments": binding,
            }))

        inspection = pinned_source()
        if not inspection:
            return refusal("unavailable", "source_permission")
        if not inspection["is_current"] or inspection["payload_digest"] != digest:
            return refusal("stale", "source_binding")
        if end > inspection["payload_length"]:
            return refusal("invalid", "byte_range")
        answer = decoded(super().dispatch("tools/call", {
            "name": PREFIX + "source_read", "arguments": {
                **binding, "offset": start, "length": end - start,
            },
        }))
        if not answer or not isinstance(answer.get("data"), str):
            return refusal("unavailable", "source_read")
        data = answer["data"].encode()
        if len(data) != end - start or answer["reference"] != ref:
            return refusal("invalid", "byte_range")
        try:
            result = self.ner.extract(data, start, domain)
        except (OSError, ValueError, KeyError, subprocess.SubprocessError):
            return refusal("unavailable", "frozen_runner")
        replay = pinned_source()
        if not replay:
            return refusal("unavailable", "delivery_permission")
        if not replay["is_current"] or replay["payload_digest"] != digest:
            return refusal("stale", "delivery_binding")
        complete = result["total_mentions"] <= MAX_MENTIONS
        return envelope({**base, **result, "complete": complete,
                         "status": "complete" if complete else "partial_output_limit",
                         "stage": "resolved_mentions"})
