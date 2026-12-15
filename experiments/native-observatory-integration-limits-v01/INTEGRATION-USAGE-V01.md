# Chrysalis and First Breath integration

## ORRÆNIX and Grimoire tools

The native ORRÆNIX worker advertises `lexical_lookup` when its trusted host configuration has a `chrysalis` section. The R02 adapter forwards it as `orraenix_lexical_lookup` and retains a dedicated worker for repeated lookups. `workspace_discover` returns the configured snapshot SHA-256.

Point the host configuration at the approved lexical observation export and supply its expected SHA-256. The host owns preparation and admission of the export. A minimal synthetic export looks like this.

```json
{
  "schema": "orraenix.chrysalis/v1",
  "domains": {
    "library": {
      "alignment": [
        {
          "key": {"domain_id": "library", "local_id": "alignment-artifact"},
          "revision_id": "artifact-1"
        }
      ]
    }
  }
}
```

Set `chrysalis.path` to the local export and `chrysalis.sha256` to the lowercase digest. Restart the configured adapter when the host replaces the snapshot. Call the operation with the domain, exact key and `snapshot_sha256`. It returns authorized current revision references. Call the existing evidence or source tools when bytes are required. Use the same input key spelling as the export. A returned reference indicates a lexical observation. It confers no entity identity or relationship.

The tool serves exact lookups within the 200,000 key, 256 byte key, 32 references per key and 32 MiB export limits. Prefix and fuzzy lookup still require separate serving measurements and tooling. Use `archive_search` for the existing ranked retrieval.

## Memory Ascent

Build a `ChrysalisLane` from the host's admitted generation identifier, sorted unique key bindings and pinned `Universe`. Call `EvidenceConsumer::answer_with_chrysalis` with that same generation. The familiar answer is available in `answer` and the permitted current exact candidates are available in `chrysalis`. The host supplies revision permissions in the same manner as the existing consumer.

## First Breath on LongMemEval

The release arena accepts `--skip-tours --first-breath --lme-out <new-file>`. The optional `--lme-limit` parameter supports a small execution check. Use the existing frozen workload and scorer inputs. The benchmark builds and publishes each generation in a disposable case store, activates it, acquires a refined shortlist, verifies returned source bytes and releases the activation. Each case reuses the original stored document embeddings and records one additional query encoder call.

The report keeps Arms A through E and adds a First Breath result with phase timings, a Chrysalis exact session body lookup observation and the ranked session metrics. The refined score applies within the compressed shortlist. The nested Chrysalis observation uses the existing Recall tokenizer and reports lookup coverage independently of ranking. The overall benchmark timer includes both new stages when enabled.

The arena and Workbench build from the ORRÆA checkout alongside the clean-rust checkout. The arena uses the complete local First Breath dependency tree from clean-rust because the ORRÆA copy lacks the Phoenix Cargo workspace root needed by that dependency.

## First Breath as a local companion tool

Launch the packaged `first-breath-mcp.exe --store <approved-existing-store>` as a separate local MCP server. Follow the existing lifecycle with `vector_describe`, `vector_inspect`, `vector_activate`, `vector_search`, `vector_resolve` and `vector_release`. The caller supplies the approved generation and numerical space. A trusted local host supplies the source policy. A remote workbench route needs an authorization adapter that derives source permissions from the actor because the sibling protocol accepts a caller-provided deny list.
