"""TRAIN-only overfit check of the instrument (no DEV contact): can each arm memorise a tiny TRAIN subset under the REAL loss/sampler?

If the Relation Network cannot, the instrument is debugged before anything is interpreted. Uses the real pair tables and stratified
loss on the first 67 eligible TRAIN roots, lr 3e-3 cosine, 800 epochs. Writes OVERFIT-CHECK.json (create-only).
"""
import math

import torch

from common import ALL_ARMS, OUT, receipt
import data as dd
import pairs as P
import tournament as TN
from model import build
from train import configure, eligible_subset, load_everything, to_dev, BATCH

EPOCHS, LR = 800, 3e-3


def main():
    configure()
    Dtr_cpu, _, stats = load_everything()
    sub = dd.subset(Dtr_cpu, torch.arange(67))
    stats = {k: v.to('cuda') for k, v in stats.items()}
    D = to_dev(sub)
    pools = P.root_pools(sub)
    result = {}
    for arm in ALL_ARMS:
        model = build(arm, 0).to('cuda')
        opt = torch.optim.AdamW(model.parameters(), lr=LR, weight_decay=0.0)
        steps, st = EPOCHS * 3, 0
        for epoch in range(1, EPOCHS + 1):
            tables = P.epoch_tables(pools, 0, epoch)
            order = torch.randperm(sub['R'], generator=torch.Generator().manual_seed(epoch))
            for i in range(0, sub['R'], BATCH):
                idx = order[i:i + BATCH]
                x, _, _ = dd.tokens(D, idx.to('cuda'), stats)
                b, w, l, s = (v.to('cuda') for v in P.assemble(tables, idx))
                for g in opt.param_groups:
                    g['lr'] = 0.5 * LR * (1 + math.cos(math.pi * st / steps))
                loss, _, _ = P.stratified_pair_loss(model.pair_logits(x, b, w, l), b, s, len(idx))
                opt.zero_grad(); loss.backward(); opt.step(); st += 1
        m = TN.evaluate(model, sub, stats, D, chunk=8)[0]
        result[arm] = {'TRAIN_subset_roots': sub['R'], **TN.compact(m), 'final_loss': float(loss)}
        print(arm, {k: round(v, 3) for k, v in result[arm].items() if isinstance(v, float)}, flush=True)
    ok = all(result['relation_net'][s] >= 0.95 for s in ('S1', 'S2', 'S3', 'S4'))
    receipt(OUT / 'OVERFIT-CHECK.json', {'status': 'PASS' if ok else 'FAIL', 'epochs': EPOCHS, 'lr': LR, 'subset': 'first 67 eligible TRAIN roots', 'results': result,
                                         'criterion': 'relation_net root-mean pair accuracy >= 0.95 in every stratum on the subset it trained on',
                                         'dev_contact': False})
    print('OVERFIT', 'PASS' if ok else 'FAIL')
    raise SystemExit(0 if ok else 1)


if __name__ == '__main__':
    main()
