"""AD-DF-04 learner and execution arm: every task enters on its renaming-class canonical form.

Learner4.step(t) learns from canon(t); Answerer.answer(t) normalises canon(t) and maps the answer back to t's own atom
names with the inverse map. Two tasks that differ only by an atom renaming therefore produce the same learner state,
the same answers up to that renaming, and the same sizes. The learner's internal sorting by atom name is then a
function of canonical labels only, so it cannot make two renamed streams diverge.

Everything else (laws, census bootstrap, gap construction, candidate generalisation, adoption, the local-support
lookup) is the AD-DF-03 code, imported unchanged.
"""
import pathlib
import sys

HERE = pathlib.Path(__file__).resolve().parents[1]
for sub in ("ad", "ad2", "ad3"):
    p = str(HERE / sub)
    if p not in sys.path:
        sys.path.insert(0, p)

import canon4  # noqa: E402
from canon4 import back, to_canonical  # noqa: E402
from learner3 import M3, Learner3  # noqa: E402
from pattern import Cost, normalize2  # noqa: E402


class Learner4(Learner3):
    def step(self, t):
        ct, _inv = to_canonical(t)
        return super().step(ct)


class Answerer:
    """Execution arm on canonical inputs. inference=True spends the local improver at inference (up to four rounds)."""

    def __init__(self, learner, support, inference=False, name=None):
        self.learner, self.support, self.inference = learner, support, inference
        self.name = name or learner.name
        self.cost = Cost()
        self.cpu = 0.0

    def answer(self, t):
        ct, inv = to_canonical(t)
        a = normalize2(ct, self.learner.idx, self.cost)
        if self.inference:
            for _ in range(4):
                b = self.support.improve(a, self.cost)
                if b is None:
                    break
                a = normalize2(b, self.learner.idx, self.cost)
        return back(a, inv)


def census_learner(support):
    return Learner4(M3["census"], support)


__all__ = ["Learner4", "Answerer", "census_learner", "canon4", "M3"]
