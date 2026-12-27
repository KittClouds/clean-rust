# CHRONO-DELTA a003 | Long scans and Bolmo byte compatibility

Proposed, HOLD. Windows, Ryzen 7 5800X3D. All prior files remain sealed. Only a003 source and output directories were added.

## Decision

The mathematical token window can be enlarged from 1,024 to 1,048,576 for the Gaussian quarter-turn and translation recurrence. This is an exact scan of a synthetic stream. Model recall, sparse attention, long-document reasoning and nonlinear state updates were outside this measurement.

Quiet host timing is blocked. The original a002 paired executable (SHA-256 6CAC002C0967B0FF128934156B4D7137B0F9CD66D4A92C5890084E26CC3BF020) was run from the new directory with a copy of the frozen input. All 50 preflights exceeded 15% host CPU. All seven long diagnostic windows also failed. No quiet timing is claimed. All numbers below are diagnostic.

## Methods

The first 512 inputs come from the original fixture. A deterministic 64-bit recurrence seeded with 2026122631 generates new turns and two signed 16-bit translations for the rest. Each scan writes every inclusive prefix. Odin checks all prefixes against a separate repeated-turn reference outside timing, even on timed iterations. Independent Python arbitrary precision replay matches the full prefix stream digest 9122037003393280901. The first sweep used 14 lengths and four processes. A second sweep sampled more densely around the apparent crossover with a separate binary and three processes. Both sweeps are preserved in results.json. No pooled estimates across binaries.

- Wide serial and two-lane Blelloch use a002 checked composition with reusable dynamic scratch replacing the fixed arrays. The tree keeps the original power-of-two padding and cross-half synchronization. It lost on paired median at all 27 dense-sweep lengths.
- Bounded serial and six-lane blocked scans use the same integer combine, domain admission and transactional destination contract. Absolute component limit 2^40 and length limit 2^20 imply a worst-case component of 2^60 under signed permutations. A block yields a local inclusive scan and a total. The caller composes the six totals in input order. Each lane applies its incoming prefix to its local results in parallel. This is a fixed-team blocked scan, with work linear in input length. No claim of logarithmic elapsed time.
- The blocked entry requires at least six events. Use serial for shorter inputs. Keep input, scratch and destination disjoint, provide scratch at least as long as the input, and keep a team at a stable address, used by one caller until stop. The tree requires scratch rounded up to a power of two. Workers, allocations and fixture construction are outside timing. Combined pool startup was 227 to 283 microseconds for the dense sweep. Warm reuse matters.
- Two warmups followed by 40 paired rounds per process through 24,576 and 16 above. Order rotates through four arms. CSV fields are length, round, wide serial ns, tree ns, bounded serial ns and blocked ns. Ratios are medians of paired serial time divided by parallel time. A pooled win is a ratio above one. All process medians must win for a consistent cell.

| Events | Bounded serial median us | Six-lane median us | Paired ratio | Parallel wins |
|---:|---:|---:|---:|---:|
| 8192 | 34.65 | 39.70 | 0.83 | 23/120 |
| 11264 | 49.90 | 44.10 | 1.08 | 75/120 |
| 12289 | 56.45 | 49.60 | 0.97 | 58/120 |
| 32768 | 150.25 | 84.35 | 1.59 | 38/48 |
| 65536 | 342.95 | 145.30 | 2.22 | 41/48 |
| 262144 | 1462.20 | 493.05 | 2.84 | 47/48 |
| 1048576 | 6814.60 | 4213.45 | 1.61 | 48/48 |

The first pooled win was 11,264. It reversed at 12,289. From 32,768 onward all sampled lengths won in each process median. Recheck the 8K to 32K region under quiet conditions before adopting a dispatch threshold. The 1M slowdown relative to peak speedup has no established cause. Full medians and p95s are in results.json.

## Byte handoff

Read-only source Orraea-Odin/bolmo_zf/src/blm_kernels.odin SHA-256 61092694459637CC286D586CC60927EF1A868CA11AFDC1AA8EA3060759052ED2. The standalone test extracts the UTF-8 masks, transition and deferred boundary kernels into bytes/bolmo.odin. The raw input includes every byte then a deterministic stream. The illustrative event is (b >> 6, b - 128, (b & 15) - 8). The mapping is synthetic and the byte is recoverable from its individual translation. An aggregate is insufficient to recover the source bytes.

Use features [b - 128, 64], threshold zero and maximum length 16. At byte i a fire closes the previous patch before consuming i. Carry pending state across transport chunks and flush at end. Independent adjacent-feature dot tests and length counts agreed at every cut. For chunk sizes 1, 7, 1024, 4093 and the full stream, all 219,957 patch summaries yielded exact cumulative states at their endpoints. All 1,048,576 uncompressed prefix states matched independent recurrence. Final (q,re,im) = (2,-24497,-53225). Patch folding still reads every byte. Interior states require retaining or replaying local events. No byte-throughput speedup is claimed.

Raw binary allows all byte values. The separate UTF-8 control validates a mixed 1/2/3/4-byte sequence under all ten chunk sizes and rejects overlong, truncated and surrogate examples. Patch boundaries need not align with Unicode scalars. No Bolmo model, sampling or training was run.

The linked paper https://arxiv.org/html/2611.37952v1 reindexes attended tokens in trained sparse attention. Omitting intervening events would change the temporal recurrence here. The block scan retains their full composed action.

## Reproduction and limits

Outputs are in C:/orraea-odin-target/chrono_delta/a003. Preserve the directory before rerunning fixed-name scripts. short.ps1 and quiet.ps1 use the pinned predecessor. dense.ps1 builds the refined harness with bounds checks and runs explicit diagnostics. The earlier long.ps1 uses long.exe built with main-first.odin.txt as main.odin. bytes.ps1 builds the isolated byte check. Run python -B verify.py for the independent long-stream digest and results.json. Individual usage logs report child CPU and sampled working set, excluding some manual builds, shell work and oracle time. The initial wide build included unrelated helper definitions and lacked an allocator argument. The first byte build used an invalid string conversion. Both were fixed before their respective runs. No resource claims about a live model follow from these synthetic tests.
