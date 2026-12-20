# Omega Book source and license decisions

Snapshot and acquisition campaign: 2026-12-16, `OMEGA-BOOK-V01`.

| Register | Admitted source | Item-level evidence and treatment | Decision |
|---|---|---|---|
| Physical science | OpenStax University Physics, Volume 1, repository commit `db44eb99e9aa1d918fd8cf182f82ccdece9c7b11` | Every module is pinned to its raw CNXML URL and SHA-256. The exact commit's `LICENSE` file is hashed and states CC BY 4.0. Third-party visual and callout material is excluded by the extraction policy. | Admitted as 13 text-only modules. Current later OpenStax editions are not substituted. |
| Encyclopedia/reference | Simple English Wikipedia and English Wikipedia | Each item binds to a specific revision ID, timestamp, contributor and history URL. CC BY-SA attribution is retained. Tables, templates, references and media markup are excluded. | Admitted as pinned page revisions; category groups are split apart. |
| Technical/procedural | Python 3.13.15 standard library; RFC Editor RFC 8446, 9000, 9110–9114 and 9293 | Python source hashes must match the C14 source manifest. Each RFC is stored as exact RFC Editor plaintext with its own hash and copyright notice. RFC numbers are split as whole documents under IETF Trust Legal Provisions. | Admitted. The C14 Python file assignment is inherited exactly. |
| Contemporary sentence fragments | Tatoeba English detailed export | The compressed export hash, response metadata, sentence ID, contributor and dates are recorded. The attributed English sentence field is sampled deterministically. Contributor assignment is split at author level under CC BY 2.0 France. | Admitted as sentence-level prose. It is not represented as multi-turn dialogue. |
| Historical literature | Project Gutenberg items 21, 1342, 1661 and 84 | Each source file is hashed and linked to its individual item record, which identifies US public-domain status. Author and translator attribution is retained. | Admitted with `HISTORICAL_LITERARY` label; entire author groups are split together. |
| Holdout/contamination control | Source-group splits plus exact 8-token overlap audit | Python files, textbook chapters, Wikipedia categories, RFC numbers, Tatoeba contributors and literary authors are assigned by whole group. The audit reports all exact overlap rather than silently deleting it. | Admitted as a separate confirmation population. |

## Exclusions and unresolved rights checks

- **OpenStax Chemistry 2e and College Physics 2e:** excluded pending item-specific written permission for the proposed ingestion use. Current OpenStax licensing information is CC BY-NC-SA 4.0; the College Physics material additionally states restrictions on LLM/generative-AI ingestion.
- **Supreme Court oral-argument transcripts:** excluded because the Court identifies a contractor as transcript preparer; government hosting alone does not establish transcript authorship or public-domain status.
- **Congressional transcripts:** not admitted by blanket reliance on 17 U.S.C. §105. Each item needs an authorship and third-party material review.
- **D:\\1Download:** banned and not accessed.
- **C14's 1917 Jubilees text:** not copied into Omega Book. It remains in the frozen C14 baseline, avoiding inherited split semantics.

## Source references

- [Pinned OpenStax source revision](https://github.com/openstax/osbooks-university-physics-bundle/tree/db44eb99e9aa1d918fd8cf182f82ccdece9c7b11) and [its license file](https://raw.githubusercontent.com/openstax/osbooks-university-physics-bundle/db44eb99e9aa1d918fd8cf182f82ccdece9c7b11/LICENSE). Later OpenStax editions can use different terms; see [current OpenStax licensing information](https://help.openstax.org/s/article/Licensing-information-of-OpenStax-textbooks).
- [IETF RFC access](https://www.ietf.org/process/rfcs/) and [IETF Trust Legal Provisions](https://trustee.ietf.org/documents/trust-legal-provisions/).
- [Tatoeba downloads and attribution fields](https://tatoeba.org/en/downloads).
- [Wikipedia copyright and reuse terms](https://en.wikipedia.org/wiki/Wikipedia:Copyrights).
- [Project Gutenberg license](https://www.gutenberg.org/policy/license.html) and item-specific records in the source manifest.
- [17 U.S.C. §105](https://uscode.house.gov/view.xhtml?req=granuleid:USC-prelim-title17-section105&num=0&edition=prelim).

These are item-specific engineering admission records, not legal advice. Sources with unresolved rights remain outside the raw corpus and lexical fit.
