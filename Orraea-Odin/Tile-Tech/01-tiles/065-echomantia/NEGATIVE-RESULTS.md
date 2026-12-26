# Negative results and limits: echomantia-a001

1. **Waves on 2D and 3D lattices ring on.** After the front has passed, the centre of a 9x9 and of a 9x9x9 lattice stays
   nonzero on every tick from 3 to 9, before any wall can answer. Exact whole numbers with no rounding give the same, so
   the lattice causes it, not the arithmetic. The clean silence of the continuous 3D wave equation does not carry over.
2. **The coded pulse wins only when the peak is limited.** At equal energy the single pulse is as good or better: 113
   against 53, and 500 against 491, of 500. Its edge comes from the noise having a hard limit. With bell-shaped noise of
   the same spread the two tie (66 against 67), as theory says.
3. **Rounding destroys the recurrence.** The rounded wave on a 16-port torus, damped or not, shows more independent rows
   (48) than any linear world of that size could (32). Use the Walsh-Hadamard features or the coded pulse there instead.
4. **Four of the six apertures cannot separate rook from Shrikhande:** one-point, two-point, squared, and uniform wave
   behind the wall.
5. **The 4x4x4 torus is the 6-cube.** No probe can tell them apart, and the library refuses to name one.
6. **Most graphs have no cube labels.** Rook is refused for its odd cycles and K(2,3) for failing the distance check. A
   dense two-colourable graph such as K(32,32) is refused as too large, because its edges split the ports in more than 64
   different ways; the distance check is never reached.
7. **Revision can miss a change and report `OK_EXACT`.** It hears only the walks that return to the origin within 15 ticks.
   Three demonstrated cases leave a wrong chart after one probe:
   - rook silently replaced by Shrikhande;
   - a leaf moved from one parent to a matching one;
   - a cut more than seven steps away.

   In all three the walk counts it hears are identical, so more primes would not help. Two primes can in principle also hide a
   difference divisible by 67,591. The checker compared them with exact counts at every step of all 3,778 trials and
   never saw that happen.
   Parts of the world the origin cannot reach are never heard at all. If this matters, map the world again.
8. **The bottleneck search is not a proof.** With two open 4x8 grids it found the bridge in 48 of 50 trials; twice it
   returned a cut of three edges. 128 rounds from two starts are not always enough, so its status is `OK_ESTIMATED`.
9. **The recurrence certificate is evidence, not proof.** `2L + 1 <= samples` rules out short lucky fits. Only
   `samples >= 2N` proves the recurrence for a world of N ports.
10. **The receipt chain is not a signature.** It exposes accidental or partial damage. Anyone who recomputes the whole chain
    and the SHA-256 can forge a file.
11. **Two of the first 36 deliberate faults went unnoticed** (34 of 36). Both were harmless: `<=` for `<` where the two are
    never equal, and leaving the mean in the bottleneck vector, which shifts all ports alike. They were replaced. The
    second also shows that removing the mean does not affect the result on these worlds.
12. **The timings include the simulated world** wherever an operation sends probes.
