# GEN-04 H2 v02 — derivation and implementation review notes

This note is a compact independent-review target for the candidate described
in `REPORT.md`. It is not a prospective protocol amendment.

## 1. Estimand and RU direction

The synthetic outcomes are utilities, so `CVaR_0.20` denotes the mean of the
lowest 20% of utility, including the required fractional mass at a boundary.
For `X in [0,1]`, define

`psi(x,t) = t - (t-x)_+ / alpha`, with `alpha=0.20`.

The lower-tail reward form is

`C(X) = sup_{t in [0,1]} E[psi(X,t)]`.

With the development-fixed `eta_G=0.30`, let

`m(t) = E[psi(G,eta_G) - psi(P,t)]`.

Then

`inf_t m(t) = E[psi(G,eta_G)] - sup_t E[psi(P,t)] <= C(G)-C(P) = Delta`.

For any null boundary `d`, `Delta<=d` therefore implies there exists at least
one fixed `t0` with `m(t0)<=d`. If `L(t)` is a valid one-sided lower confidence
bound for `m(t)` at level `1-alpha_test`, the rule

`reject H0: Delta<=d iff inf_{t in [0,1]} L(t)>d`

has type-I error at most `alpha_test`: under the null, rejection implies
`L(t0)>d>=m(t0)` for that fixed witness. This is the variational IUT. There is
no threshold-family Bonferroni step. Dependence among threshold tests is
irrelevant to this subset argument.

Reverse the arms and fix `eta_P=0.30` to bound `-Delta` from below, yielding an
upper bound on `Delta`. The reported 95% interval uses one-sided level `.025`
on each end. H1/H2 co-primary multiplicity remains the existing Holm procedure;
it is not absorbed into the threshold IUT.

The representation follows Rockafellar–Uryasev. The IUT level argument is the
standard union-null/intersection-alternative result: if every component null
must be rejected, testing each component at level alpha preserves level alpha.

## 2. Exact SEBB specialization

There are `K=18` cells, fixed target weights `tau_i=1/18`, independent samples
with replacement within each cell, and at least two world clusters per cell.
For cell sample count `n_i`, with replacement gives `Omega_i=Psi_i=1/n_i`.
Let `D` be the support width shared by cells and `s_i^2` the biased within-cell
sample variance. Define

```text
c1   = sum_i tau_i^2 / n_i
c2   = sum_i tau_i^2 / n_i^2
cmax = max_i tau_i^2 / n_i^2
Vhat = sum_i tau_i^2 / n_i * s_i^2
```

For one-sided error probability `p`, Theorem 4.5's radius specializes to

```text
A = (4/17) * D^2 * c1
B = log(3/p) * D^2 * cmax
C = 2*Vhat + log(6*K/p)*D^2*c2 + log(3/p)*D^2*cmax
r = sqrt(log(6/p)) * sqrt(A + (sqrt(B) + sqrt(C))^2)
```

and `weighted_sample_mean - r` is a one-sided lower confidence bound. The
implementation uses exactly these sufficient sums in `RadiusSpec`. For H1,
one paired world difference lies in `[-1,1]`, so `D=2`. For H2 at threshold t,
`psi(X,t)` has range width `t/alpha=5t`; the fixed arm at eta has width
`eta/alpha=5eta`. Their paired difference therefore has range width no more
than `D(t)=5*(eta+t)`, without assuming independence within a G/P world pair.

The SEBB source states the with-replacement specialization and uses the biased
sample variance. This candidate does not use a sign-flip null and therefore
does not assume pair-difference symmetry to obtain its weak-mean-null bound.

## 3. Continuum enclosure

For a fixed dataset, `psi(x,t)` is piecewise affine in t with its kink at the
observed x. Thus the empirical mean of the paired contrast is affine between
all varying-arm observations. On each such interval, each cell's biased
variance is a convex quadratic in t; their positive weighted sum is also
convex, so its maximum is attained at an endpoint. The support width
`5*(eta+t)` is increasing. The SEBB radius is monotone in both the support
width and nonnegative variance.

The implementation partitions at every observed varying-arm knot and at
deterministic `j/256` cuts. For a segment `[a,b]`, it lower-bounds the mean by
the smaller endpoint mean, upper-bounds variance by the larger endpoint
variance, and uses the right-end width. These choices yield a lower enclosure
for `m(t)-r(t)` over the **entire** segment. The minimum of all segment
enclosures is therefore a lower enclosure for the continuum infimum. The
`1/256` cuts improve tightness only; the proof does not rely on evaluating a
finite grid of threshold tests.

### Floating-point qualification item

The proof above is in real arithmetic. `src/math.rs` uses binary64 polynomial
updates, one-ULP `next_up` calls on selected quantities, and a 64-epsilon
subtractive guard. The current tests compare the enclosure against one dense
20,000-point curve and test reproducibility, but they do not prove that
roundoff in all moment/polynomial accumulations is enclosed for every input.
Before calling this machine-certified, independently bound accumulation error
or use directed-rounding interval arithmetic for the moment coefficients,
variance endpoint evaluation, and final square-root/log evaluation. Such a
change would create a new candidate generation and require fresh qualification.

## 4. Fixed-vs-adaptive nuisance threshold

The threshold eta for the first arm is fixed from development data and then
held constant; it is not optimized on qualification samples. The second-arm
threshold is a nuisance continuum, but inference is simultaneous by the IUT
logic, not by selecting a sample-best threshold and reporting its fixed-t
interval. Replacing the continuum with the empirical CVaR minimizer or a
finite grid would invalidate this argument absent a separate simultaneous
bound.

## 5. Cross-fit / betting decision

No cross-fit or betting extension was added. The current fixed-threshold
bounded-mean inference has an applicable stratified with-replacement theorem,
and the IUT already handles the continuum. A betting process might improve
variance adaptation, but it would require a prospectively defined filtration,
conditional validity under the stratified paired-cluster design, and a valid
way to combine or cover the full threshold continuum. None of those extensions
was derived and independently qualified here. Adding one after seeing this
candidate's low power would be an unqualified change, not a justified repair.

## Review questions

1. Confirm the lower-tail utility convention and the RU inequality directions
   against the locked estimand.
2. Independently derive the SEBB specialization, including `D(t)`, exact cell
   weights, sample-variance convention, and the with-replacement assumption.
3. Decide whether the current floating-point guards meet the implementation
   standard required for the word “certified.”
4. Resolve the N1/N2/N3 target mixture before any prospective sampling; `1/18`
   is only this v02 synthetic candidate's frozen choice.
5. Confirm the existing Holm claim mapping remains the intended co-primary
   operation. No joint H1/H2 Holm qualification run was performed here.

## Primary references

- Rockafellar & Uryasev, *Optimization of Conditional Value-at-Risk*:
  https://sites.math.washington.edu/~rtr/papers/rtr179-CVaR1.pdf
- Burgess & Chapman, *Approximating the Shapley Value Using Stratified
  Empirical Bernstein Sampling*, Theorem 4.5:
  https://www.ijcai.org/proceedings/2021/0011.pdf
- Berger & Hsu, *Bioequivalence Trials, Intersection-Union Tests, and
  Equivalence Confidence Sets*, Theorem 1:
  https://www.public.asu.edu/~rlberge1/papers/statsci96.pdf
