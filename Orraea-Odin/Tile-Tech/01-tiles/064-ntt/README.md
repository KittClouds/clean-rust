# ntt-a001

Exact convolution, polynomial algebra and big-integer multiplication by number-theoretic transform. Integers only, no floating point, no division in `src/`, and nothing outside Odin's own `core` and `base` packages.

Status: proposed, HOLD. Review: AI only, by the author.

## Build and check

```powershell
.\build-ntt.ps1
```

It runs gates NT-G0 to NT-G7, stops at the first failure, and writes `NTT-A001-RECEIPT.json` and `NTT-A001-MANIFEST.sha256`. Output goes to `C:\orraea-odin-target\ntt`.

To check one snapshot (exit 0 if sound, 4 if damaged):

```powershell
C:\orraea-odin-target\ntt\ntt_a001.exe --verify C:\orraea-odin-target\ntt\run1\ntt_snapshot.bin
```

To repeat the deliberate breakages:

```powershell
python -I -B oracles\mutants.py
```

Other modes of the program: `--timing`, `--byte-flip`, `--tamper-sweep`, and no mode at all for the gates.

## Use

```odin
c, ok := ntt.ctx_make(13)              // transforms up to 2^13 points
defer ntt.ctx_destroy(&c)
r := ntt.auto_cyclic_conv_signed(&c, z[:], x[:], y[:])
if !ntt.is_ok(r.status) { /* z is untouched */ }
```

One `Ctx` per thread. After `ctx_make`, only `fir_make` allocates. Every call returns a 64-byte receipt chained to the one before.

| Call | What it computes |
| --- | --- |
| `auto_cyclic_conv_signed`, `auto_linear_conv_signed` | exact signed convolution in `i128`, with one prime or two as needed |
| `negacyclic_conv_signed` | the same modulo x^n + 1, one prime only |
| `fir_make`, `fir_push` | causal filter over a stream; push whole blocks of `f.hop` samples |
| `delay_correlation` | cyclic delay between two signals |
| `hankel_matvec` | Hankel matrix times vector |
| `poly_inv_checked`, `poly_divmod_checked`, `poly_multipoint_eval` | polynomials modulo P1 = 2^64 - 2^32 + 1 |
| `big_mul` | signed big integers |
| `swifft_hash`, `swifft_ring` | the SWIFFT linear hash modulo 12289 |

| Status | Meaning |
| --- | --- |
| `OK_EXACT_GOLDILOCKS`, `OK_EXACT_CRT2` | the true integers, from one prime or two |
| `OK_MODULAR_RING` | exact residues, not integers |
| `OK_DIRECT_FASTPATH` | computed without a transform |
| `REFUSED_...` | nothing was written |

## Speed

Rounded medians on a Ryzen 7 5800X3D. The measured values, with the CPU load around them, are in `NTT-A001-RECEIPT.json`.

| Operation | Time |
| --- | --- |
| 256-point product, cyclic or negacyclic, one prime | 4 us |
| 256-point exact product with two primes, receipt included | 10 us |
| 64-point product modulo 12289 | 0.2 us |
| Division, degree 127 by 63 | 11 us |

Where the transform starts to win:

- **Filter:** direct is faster up to 64 taps. The transform is 1.3 times faster at 128 and twice as fast at 256.
- **Big integers:** about level at 16,384 bits. The transform is twice as fast at 32,768 and almost 4 times at 65,536. The switch is at 32,768 as specified, so a little is lost just below it.
- **Multipoint evaluation:** 1.5 times faster than Horner at 128 points, almost 4 times at 512, 10 times at 2,048. On a busy machine 128 points came out level.

## Files

| File | Contents |
| --- | --- |
| `src/types.odin` | receipt, chain, context |
| `src/field.odin` | arithmetic modulo the three primes, scalar and four at a time |
| `src/ntt_core.odin` | transforms, choice of one or two primes |
| `src/conv_stream.odin` | filter, correlation, Hankel, SWIFFT |
| `src/poly.odin`, `src/bigint.odin` | polynomials, big integers |
| `cold/cold.odin` | snapshot file of receipts |
| `tests/`, `cli/`, `oracles/` | unit tests, gates and timing, Python verifier and breakage runner |

## Limits

- **SWIFFT with 4 blocks does not compress.** 256 bits go in and 896 come out. It takes 15 blocks or more to shrink the input; up to 16 are allowed.
- **SWIFFT is not a MAC and not a general hash.** It is linear. For messages with no bit in common, H(X | Y) = H(X) + H(Y), so anyone can forge the third hash from two. All zeros hash to all zeros. Flipping one bit changes all 64 outputs, but always by the same known amount, so this is not avalanche in the usual sense. The keys are fixed in the source.
- **The choice of primes uses ||x||_1 * ||y||_1.** This is always safe but often far above the largest output, so some inputs use two primes, or are refused, when one would have been enough.
- **The top limit is (P1 P2 - 1) / 2, just under 2^127.** The reconstruction is exact there and wraps one step beyond. The router refuses before that.
- **Filters and negacyclic products use one prime.** Input whose bound passes 2^63 - 2^31 is refused, not split. The bound covers the whole push, so pushing fewer blocks at a time admits louder signals.
- **Correlation finds cyclic delays only.** The Walsh-Hadamard baseline finds the exact peak only for delays 0 and 32 of 64, where shifting and XOR are the same thing. If only the position of its peak counts, it is right more often by luck: about 15 of 64 on random signals.
- **Multipoint evaluation helps only for many points.** At 128 the gain is small; it grows from there.
- **Receipts and snapshots find accidents, not attackers.** The digests are not keyed. A snapshot proves the chain is unbroken; it does not hold the inputs, so it cannot redo the work.
- **`field_muls_u32` is a count from formulas** and holds only the low 32 bits.
- **Not constant time.** Do not use it on secrets.

## Choices made beyond the specification

- Transforms work on four values at a time, and the 12289 transform on all 32 pairs of a stage. Results are bit-identical to the plain form. This made a 256-point product about four times faster and the 12289 product about seven times faster.
- The P1 reduction leaves out the first step the specification describes, reducing the low word. It can never change the result; the reason is written next to the code.
- `INVALID_SIZE` also covers a transform larger than the context allows.
- Kernels of 65 to 127 taps, which the specification left open, use the transform.
- Big integers choose by the narrower factor, so a long number times a short one stays on the direct path.
- `P1` itself counts as 0 wherever a polynomial coefficient is read.
