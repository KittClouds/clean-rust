# Kammi Library handoff for Phoenix WILD

The Kammi Library, also called Kammi Ledger, is our research custody and execution record. Use the project handoff to find the current assignment and use the Library to verify exact artifacts, authorization, and receipts.

## What the Library records

- **Artifact.** The Library stores exact bytes in a content-addressed store. The `sha256:…` ID identifies those bytes. A filename or Git commit alone may leave out untracked source, data, and generated results.
- **Seal.** A seal pins a group of artifact IDs and any declared parent seals. Seal lineage lets an operator verify what belongs to the group. A preservation seal establishes which bytes were captured. Scientific conclusions require their own evidence.
- **Grant.** Chief Kammi or the designated operator binds an actor to an exact operation and set of inputs. A grant may also specify a stage, environment, expiry, resource limit, and output destination. Knowing a seal or artifact ID gives you a reference to ask for.
- **Receipt.** A receipt records what actually happened, including refusals and failures. When a protected artifact is released or opened through the approved path, the Library records the exposure.

## Working from outside Codex

The live Library runs on the owner's Windows host and listens on loopback. A remote agent can use an approved handoff package without direct Library access. Ask the owner or Chief for the smallest bundle needed for your assignment. Give them the seal ID, your role, the exact files or operation you need, and the output you intend to return.

Verify delivered files against their SHA-256 manifest before using them. Work in a separate directory. Return your output files, a hash manifest, and a brief receipt covering the inputs, commands, environment, and outcome. The operator can register and seal that result as a new record linked to its source. Preserve original files and previous failure receipts.

Keep Library administrator credentials, signing keys, and private source files out of chat. Direct remote access, if needed, uses a separately approved authenticated transport and actor grant.

## WILD-01 and WILD-02

- **Verified preservation seal** `sha256:0ff2705c1578cd0d92e4f93fa4fa20532e4e057e05e809c3154ff98f07a9b260`
- **Archive** `sha256:7bdb6ee5ab12bd4fee10f45b56e20baa21bc6904780550e940c9a06ff4bdf2db`
- **File manifest** `sha256:89cd5c9d5c3516565ad7c78515dc543288c688b1983cce41050d3195eb0440a9`

The archive contains 95 files, including the captured experiment source, dependencies, inputs, recorded outputs, and reports. A verified second copy sits on another disk in the same host. Off-host restore remains unverified.

The archive includes historical terminal material. Start with the preservation report and any approved source or summary subset. Request a specifically scoped release if your assignment requires terminal inputs or exact case-level failures. The historical compiler identity, terminal-exposure chronology, decision replay, and scientific handoff remain open. Treat historical terminal material you receive as exposed for your work. WILD-03 requires its own fresh evaluation custody and authorization.

On resumption, record the last verified result, its artifact or seal ID, the next executable action, and any actual blocker in the project handoff. That gives the next researcher a place to start without reconstructing the project from chat history.
