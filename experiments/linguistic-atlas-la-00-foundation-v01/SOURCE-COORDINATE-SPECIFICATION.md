# Source-Coordinate Specification (`SOURCE-COORDINATE-SPECIFICATION`)

## 1. Canonical Interval Convention

All normalized observations in THE LINGUISTIC ATLAS use **half-open UTF-8 byte intervals** `[start_byte, end_byte)` over the document's UTF-8 `text` field (`offset_encoding = "utf8_bytes"`).

- Valid intervals satisfy `0 <= start_byte < end_byte <= len(text.encode("utf-8"))`.
- Both `start_byte` and `end_byte` must lie on valid UTF-8 codepoint boundaries (`doc_bytes[start_byte:end_byte].decode("utf-8")` succeeds).
- Exact slice parity is enforced (`doc_bytes[start_byte:end_byte].decode("utf-8") == surface_text`).

## 2. Coordinate Origins by Corpus

| Corpus | `coordinate_origin` | Source Format & Grounding Rule |
|---|---|---|
| **GUM V12.2.0** | `ORIGINAL_SOURCE_BYTES` | Original `# text = ...` sentence lines joined by `\n`; exact token & MWT (`SpaceAfter=No`) byte spans aligned verbatim against `# text` (`0` mismatches across `227` files). |
| **LitBank** | `SOURCE_CHARACTER_COORDINATES` | Distributed `entities/brat/*.ann` Unicode character offsets converted deterministically to UTF-8 byte offsets over `entities/brat/*.txt` (`0` slice mismatches across `100` files). |
| **Few-NERD** | `RECONSTRUCTED_TOKEN_BYTES` | Tokenized sentences (`tokens` list) reconstructed deterministically via `space_join_v1` (single ASCII space `' '` join) with reversible `token_to_byte_map` (`io_toks=i..j`). |
| **WNUT 2017** | `RECONSTRUCTED_TOKEN_BYTES` | CoNLL tokenized tweets/posts reconstructed via `space_join_v1` with reversible token indices. |
| **CrossNER** | `RECONSTRUCTED_TOKEN_BYTES` | CoNLL tokenized domain sentences reconstructed via `space_join_v1` with reversible token indices. |
| **MultiCoNER V2 EN** | `RECONSTRUCTED_TOKEN_BYTES` | CoNLL tokenized sentences reconstructed via `space_join_v1` with reversible token indices. |

## 3. Non-Conflation Guarantee

Reconstructed byte offsets (`RECONSTRUCTED_TOKEN_BYTES`) are explicitly tagged and never represented as `ORIGINAL_SOURCE_BYTES`.
