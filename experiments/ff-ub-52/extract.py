"""Pinned FP32 runtime configuration; no extraction campaign or fitting entry point."""
import torch

def configure():
    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32=False
    torch.backends.cudnn.allow_tf32=False
