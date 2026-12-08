# GR-00 H11 · Offline independent-author feasibility and contingent broker proposal (V02)

Authorization: OWNER_DIRECTION · GRIMOIRE H11, sections 3, 5 and 7.
Status: feasibility assessment and proposal. Nothing here is implemented or activated.

## 1. Question

Can an independent author, separate from the candidate and the regression reference, write a Python reference from the frozen specification packet (`GR00-CLEANROOM-SPECIFICATION-PACKET.md`, SHA-256 in `receipts/GR00-CLEANROOM-SPECIFICATION-PACKET-CUSTODY-V02.json`) using only an isolated working state?

## 2. Findings from the read-only inventory

Recorded in `receipts/GR00-OFFLINE-AUTHOR-INVENTORY-V02.json`.

**Correction.** The first inventory concluded that no suitable local generative model existed. That was wrong. It searched only the Hugging Face cache and PATH tools and missed the Phoenix model and runtime folders. The corrected inventory finds:

- A local generative candidate: Ternary-Bonsai-2-27B, PTQ1_0 GGUF, 5,946,648,928 bytes, at `D:\phoenix-models\candidates\ternary-bonsai-2-27b\6ed5e12bf84b7a63069882c91dd9e9218647d17b\`. It needs the Prism llama.cpp runtime (`prism-b10685-7dffb15`, win-cuda-12.4). Stock llama.cpp is not assumed to work.
- A second candidate, Swift-Bonsai-2-27B PQ2_0 (7.2 GB, `C:\phoenix-models\...`). It is recorded as frozen and unprobed, and it is not to be used.
- The Ternary pack's identity is **not confirmed**. The qualification record gives its SHA-256 as 63 hex characters, which is not a valid SHA-256. The local file matches that value on all 63 characters and matches the documented size, but the full value is unknown. The owner or the publisher's revision must supply the full hash before the pack's identity can be called confirmed.
- The runtime executable matches its documented hash (`e0ea4fd5…`).
- A sandbox copy exists at `%USERPROFILE%\cleanroom-gr00\model-runtime\`. All 72 copied files equal their sources. Its verification receipt is `receipts/GR00-BONSAI-COPY-VERIFY-V02.json`.
- The search for other Bonsai sizes is incomplete. Only the Ternary and Swift packs have been found.

The GPU and PyTorch CUDA build are present, but the Bonsai runtime is the path that has been qualified on this machine.

## 3. Why an author run is not started here

The owner directive forbids a model-selection campaign and any download without authorization. The author run needs its own approval. It is not authorized by the copy.

Even with a working model, a 27B model is not guaranteed to produce a correct evaluator for this specification without iteration. The packet is detailed (four-valued algebra, canonical encoding, identities, budgets, exact output formats), and the author must verify its own work against its own tests. Two things are still unmeasured: whether the packet plus output fits the 8k context the qualification used, and whether the model passes the author's own tests. Both need measuring with the server's tokenizer and a bounded test, which is a separate step.

## 4. Options

| Option | What it needs | Information boundary | Status |
|---|---|---|---|
| A. Local Ternary Bonsai 2 27B via the Prism runtime (copied into the sandbox) | Owner approval of the cross-project copy (given: "Yes, copy and verify"), owner approval of an author run, and a context-fit measurement. The pack identity must be confirmed. | Fully local. The copy removes the runtime dependency on other folders. Model inputs are limited to the packet. | Copy verified. Pack identity NOT CONFIRMED. Author run not authorized. |
| B. Other local model, downloaded | Owner authorization for the download and a model-selection step | Fully local | Blocked on authorization |
| C. Human independent implementer | Owner assignment | Human, with its own isolated workspace | Acceptable per owner directive section 3. Not yet assigned. |
| D. Contingent host-side inference broker (section 5) | Owner approval for the broker design. Owner approval for any external model. | Credentials stay outside the AppContainer. Model inputs are limited to the packet and the broker's own work. | Proposal only. Not implemented. |

## 5. Contingent broker proposal (not implemented, not activated)

### 5.1 Purpose

Let an independent model author write the reference without giving the AppContainer network access, credentials, the repository, the Library, a shell or arbitrary network tools.

### 5.2 Design

- The AppContainer keeps no network capability. It has read access to the frozen packet and modify access only to its work folder (as in the current boundary).
- A host-side broker runs outside the AppContainer, as the owner's user process, and holds any model credentials. The container never sees them.
- Information flow is one-way per exchange, through files in a broker exchange folder:
  - The broker places the frozen packet, identified by its SHA-256, and a fixed author prompt into the container's input folder. Nothing else.
  - The author writes its program and tests into its work folder.
  - The broker copies out only the program and its test outputs, and records their hashes.
- The broker performs no repository access, no Library access and no shell execution on the author's behalf. It does not pass candidate, reference or population content.
- Every broker exchange is logged with hashes, sizes and timestamps. Logs are kept outside the container.
- A model call goes to a local model, or to an external provider. An external provider receives the packet and must be approved separately, because it is a specification transfer to an external service.

### 5.3 Limits

- The broker design is conditional on a model being available (section 2) or approved (section 4, option B or D with external approval).
- A broker that feeds the author a candidate, a reference, a population or a result would destroy independence. The broker must not do this, and the inputs listed in 5.2 are the only allowed inputs.
- Independence also requires that the author's model has no prior exposure to the candidate. A model trained before the candidate existed is not automatically independent in the strict sense; the record must state what the author saw, not claim more.

### 5.4 Not included

No general-purpose sandbox, agent framework or inference platform is built. The broker is a narrow file exchange, not a framework.

## 6. Recommendation

1. Freeze the packet (done, see custody receipt). Owner confirms the ten drafter decisions in packet section 14 before any author starts.
2. Owner supplies the full SHA-256 of the Ternary Bonsai 2 27B pack, from the publisher revision or the qualification record. Until then the pack's identity is unconfirmed, and any run must say so.
3. Measure the packet plus expected output against the 8k context with the server's tokenizer, once the owner approves starting the copied server. Do not start it before approval.
4. Choose between option A (the local Ternary pack, the recommended route, since it needs no download) and option C (a human independent implementer). Option A needs a bounded test that the model can pass the author's own tests before its output is trusted.
5. Keep option D as the fallback if the owner wants a model that is not local to this machine.

HOLD is retained until an author is in place and the three-way reconciliation runs.

## 7. What this document does not decide

- It does not approve any model download, external inference or specification transfer.
- It does not authorize the broker to be built.
- It does not establish that any author is independent. That is a property of the author's actual information boundary, which the author's session record must state.
