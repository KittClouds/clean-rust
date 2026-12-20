# GR-00 · Authority boundary (v01)

## 1. What the kernel may claim

- Evidence produced by this kernel is **proposed evidence**. A RESULT line is an answer of the
  kernel over a stated fixture. It is not a verified fact, a promotion, an execution grant, or
  authority for production use.
- The kernel holds no authority over any other project. It does not write to, read from, or
  promote into Phoenix, Pharos, Dragonfly, Reality, Zipper, BABEL, Alpine Ettin, Frozen Fabrique,
  JEV or Fly.
- Assertions in a fixture are inputs. They do not become admitted facts elsewhere.

## 2. Namespaces

- Each context is an isolated namespace. An assertion in one context has no effect in another.
- The kernel never writes to `custody:` or `phoenix:` namespaces, never issues grants, and never
  promotes authority.

## 3. Credentials

- No credential, token or secret is read, stored, printed or logged by this folder.
- The Library registration step (if run) uses the local authorised CLI from the owner's Windows
  session. This folder contains no secret file.

## 4. Retention

- Fixtures are synthetic development data generated from a fixed seed. They contain no user
  data and no source text from other projects.
- Library registration is metadata-only: identifiers, paths, sizes, hashes, status and
  provenance. Source text, parsed payloads and model outputs are not uploaded.
- Review label is `ai_only`. Nothing in this folder is described as human-adjudicated.

## 5. Failure handling

- Failed runs, failed attempts and superseded outputs are kept. A later run receives a new
  identity; no earlier receipt is overwritten.
- No gate is weakened after an observation. A failing gate is reported as failing.

## 6. Exposure

- No network access is required to build, test or run the kernel.
- The folder exposes no service, port or endpoint.
