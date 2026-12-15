"""Known-solvable synthetic positive control, not a BANK scientific fit."""
from common import *
torch.manual_seed(0);torch.set_num_threads(4)
x=torch.randn(128,12);weight=torch.randn(12,3);target=x@weight
head=torch.nn.Linear(12,3);optimizer=torch.optim.AdamW(head.parameters(),lr=.05,weight_decay=0)
initial=float(torch.nn.functional.mse_loss(head(x),target).detach())
for _ in range(300):
    optimizer.zero_grad(set_to_none=True);loss=torch.nn.functional.mse_loss(head(x),target)
    loss.backward();optimizer.step()
final=float(torch.nn.functional.mse_loss(head(x),target).detach())
if final>initial*.001:raise ValueError('known-solvable optimizer control failed')
receipt(OUT/'TRAINING-INSTRUMENT-CONTROL.json',{'status':'PASS','source_sha256':sha(Path(__file__)),
    'initial_MSE':initial,'final_MSE':final,'steps':300,'BANK_rows_used':0,'scientific_fit':False})
print('KNOWN-SOLVABLE TRAINING CONTROL PASS',initial,final,flush=True)
