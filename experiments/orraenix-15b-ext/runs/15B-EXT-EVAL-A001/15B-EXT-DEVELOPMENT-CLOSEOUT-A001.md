# ORRÆNIX 15B-ext Development Closeout A001

**Campaign:** ORRÆNIX external Seam 3 grading  
**Authority:** Owner GO Amendment 01, as supplied in-thread  
**Disposition:** PARTIAL / RESOURCE CAP NOT CERTIFIED / SCIENTIFIC QUALIFICATION HOLD  
**Evaluation and training:** stopped; no further scoring or rerun authorized by this closeout

## Scope and execution record

The locked sources are recorded in results/15B-EXT-SOURCE-MANIFEST-V06.json (55 pinned files; SHA-256 8db6db23d77c5c8225d4cb2fd63fd9057a2c34f488f25906b4fe84e3a52e163e). FraCaS is a pinned 346-ID TSV derivative, not byte-identical canonical Stanford XML. WSC273 is pinned as 273 rows with the verified fields text, pronoun, pronoun_loc, quote, quote_loc, options, label, and source. Five earlier acquisition failures remain preserved as A001–A005.

The clone MCP preflight receipt records the v02 snapshot, its 14 read-only tools, exact search mode, semantic/Jina disabled, and 208 authorized files. It is a tool-surface preflight; it contains no 29-check qualification receipt and is not evidence of upstream benchmark parity. The fitted parser and scores below were produced by local deterministic scripts against the pinned local UD source cache. Therefore they are not evidence that the clone's existing ORRÆNIX lanes implement or passed this parser evaluation. No runtime calls were made to live Workbench, Hall, Liber, or Phoenix services, and no semantic/Jina route was used. This venue/implementation limitation blocks any clone integration or parity claim.

## Measured developmental result

The locally implemented Arc-Hybrid parser is a sparse averaged perceptron with 921,378 learned weights. It received one deterministic pass over 23,858 EWT+GUM TRAIN sentences, with static-oracle updates on the 23,230 projective subset. Fit CPU time was 166.90625 seconds. The scored inputs used gold UD tokenization and gold UPOS to isolate dependency parsing; this is not raw-text parsing or end-to-end language understanding.

| Development partition | Complete parses | Tokens | UAS | LAS | Robust arc rate |
|---|---:|---:|---:|---:|---:|
| English EWT dev | 2,001/2,001 | 25,148 | 0.6944 | 0.6664 | 0.6360 |
| English GUM dev | 1,575/1,575 | 28,119 | 0.6682 | 0.6395 | 0.7135 |

These are single-fit developmental measurements on dev, with no seed variation estimate. No test partition was scored. Complete-parse coverage means the beam returned a complete tree, not that the tree was correct.

The run stopped at its CPU guard during parser evaluation. The subsequent lightweight continuation began morphology scoring but was interrupted after 13.0 observed process CPU seconds; its output was unsealed, exact stage completion is unknown, and no morphology score is claimed. The main script did not emit an exact terminal resource receipt. Given the 350-second main-run guard plus the observed continuation use, the 360-second cap cannot be certified and was likely exceeded. Peak memory recorded by the main result was 498,229,248 bytes (below the 2 GiB cap), with available RAM 8,635,117,568 bytes at that measurement.

FraCaS, MED, WSC273, SyntaxGym, Marvin-Linzen, the A1/A2/B cage rerun, and Luz's 10-seam gauntlet have no sealed scores. SyntaxGym/Marvin official accuracy was not to be claimed from parser scores under the locked contract. No cage result artifact was found; the earlier failed cage smoke remains preserved, so no polychrony-versus-stack conclusion is supported.

## Parallel 15A-v03 gate

experiments/omega-book-v03/run-15a-v03-a002/15A-V03-PRESEAL-RECEIPT-V01.json remains HOLD_NO_RESHUFFLE: 343 shared cross-split 8-grams and 55 shared runs of at least 16 words remain, despite zero family crossings, zero duplicate documents, and a 4,586,365-byte dev lexical image. The pre-seal gate failed. No Omega confirmation evaluation occurred; v01/v02 and 15B-omega remain protected.

## Preserved failures, limits, and disposition

Acquisition failures A001–A005, parser smoke failure A001, cage smoke failure A001, and the interrupted continuation are retained in results/. The parser smoke defect was repaired before the full local fit; the cage harness failure was preserved, but a corrected result was not sealed. The local findings support only that this fitted parser produced complete trees on the two gold-tokenized/gold-UPOS dev partitions at the reported UAS/LAS. They do not qualify the clone, the broader Seam 3 stack, polychronous reasoning, raw-language semantics, or operational usefulness.

Disposition: retain the checkpoint and partial receipts as developmental evidence; scientific_qualification = HOLD; production and protected evaluation remain closed. This closeout authorizes no retry, data reshuffle, new scoring, integration, or promotion.

## Artifact integrity

The accompanying 15B-EXT-CLOSEOUT-MANIFEST-A001.json contains client-computed SHA-256 and byte length for this report and the referenced run, source, preflight, interruption, code, checkpoint, and 15A pre-seal evidence. It does not include corpus payloads.
