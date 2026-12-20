from core import *
from train import run

if __name__=='__main__':
 torch.set_num_threads(4);torch.backends.cuda.matmul.allow_tf32=True
 write(OUT/'OPTIMIZATION-REPAIR-v02.json',{'reason':'All initial attention runs still underfit on TRAIN. Rehearsal strongest TRAIN signal (sample accuracy .8656) but only .1549 exact DEV roots. Do not confuse underfit with inaccessible capability.',
  'parent':'F-structured-rehearsal','child':'G-rehearsal-continued','intervention':'continue unchanged one-layer architecture over full mixed bank 24 epochs, AdamW lr3e-4','targets_inputs_unchanged':True,'selection':'fixed terminal checkpoint','no_DEV_threshold_search':True})
 run('G-rehearsal-continued','attention','mixed',24,1,'F-structured-rehearsal',.0003)
