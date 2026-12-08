# GR-00 H11 · Offline independent-author feasibility and contingent broker proposal (V02)

Authorization: OWNER_DIRECTION · GRIMOIRE H11, sections 3, 5 and 7.
Status: feasibility assessment and proposal. Nothing here is implemented or activated.

## 1. Question

Can an independent author, separate from the candidate and the regression reference, write a Python reference from the frozen specification packet (`GR00-CLEANROOM-SPECIFICATION-PACKET.md`, SHA-256 in `receipts/GR00-CLEANROOM-SPECIFICATION-PACKET-CUSTODY-V02.json`) using only an isolated working state?

## 2. Findings from the read-only inventory

Recorded in `receipts/GR00-OFFLINE-AUTHOR-INVENTORY-V02.json`.

- No local inference runtime is installed: no Ollama, llama.cpp, LM Studio, vLLM or KoboldCpp.
- The only weight file in the local model cache is UltraBERT-150M, an encoder. It cannot generate a program.
- Three generative entries (LFM3-1.7B-Base, Qwen3.5-0.8B-Base, supertonic-3) hold only reference files, with no weights.
- The GPU and PyTorch CUDA build are present. Hardware alone does not supply a usable generative model.

**Result: no suitable offline generative author is present.** Making one available would mean downloading a model, which needs owner authorization. Section 3 says why a download decision is not made here.

## 3. Why a model selection is not started here

The owner directive forbids a model-selection campaign and any download without authorization. The inventory therefore stops at what exists.

Even when a model is available, a small base model is unlikely to produce a correct evaluator for this specification without many iterations. The packet is detailed (four-valued algebra, canonical encoding, identities, budgets, exact output formats), and the author must verify its own work against its own tests. A capable coding model would be needed, and whether one is adequate can only be found by testing it. That is a campaign, and it is not authorized here.

## 4. Options

| Option | What it needs | Information boundary | Status |
|---|---|---|---|
| A. Local generative model, already present | Nothing | Fully local, inside the AppContainer if the runtime is granted | Not available (section 2) |
| B. Local generative model, downloaded | Owner authorization for the download, and a model-selection step | Fully local | Blocked on authorization |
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
2. Choose between option C (a human independent implementer) and option B (download a local model, after owner authorization of the download and of a short selection step). Option B needs a checked, bounded test that the chosen model can pass the author's own tests before its output is trusted.
3. Keep option D as the fallback if option B is chosen and the owner wants a model that is not local to this machine.

HOLD is retained until an author is in place and the three-way reconciliation runs.

## 7. What this document does not decide

- It does not approve any model download, external inference or specification transfer.
- It does not authorize the broker to be built.
- It does not establish that any author is independent. That is a property of the author's actual information boundary, which the author's session record must state.
