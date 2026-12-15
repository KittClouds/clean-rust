"""Load once, classify observation/query English. Estimates confer no authority."""
import numpy as np
import torch
from common import *
from extract import load_model,encode
from fit import Head

class TextGrounder:
    def __init__(self):
        torch.backends.cuda.matmul.allow_tf32=False
        self.tokenizer,self.encoder,_=load_model()
        self.head=Head().to('cuda')
        self.head.load_state_dict(torch.load(OUT/'tiny-head.pt',map_location='cuda',weights_only=True)['state'])
        self.head.eval();self.scaler=np.load(OUT/'TRAIN-SCALER.npz')
    def estimate(self,observation,question):
        text='Observation: '+observation+'\nQuestion: '+question
        if len(self.tokenizer(text)['input_ids'])>2048:raise ValueError('Overlength input; no silent truncation')
        v,_=encode(self.tokenizer,self.encoder,[text])
        x=(v-self.scaler['mean'])/self.scaler['std']
        with torch.inference_mode():p=self.head(torch.as_tensor(x,device='cuda')).softmax(-1)[0].cpu().tolist()
        return {'provenance_class':'MODEL_ESTIMATE','estimate.query_truth':LABELS[int(np.argmax(p))],
                'probabilities':dict(zip(LABELS,p)),'model_revision':REVISION,
                'head_sha256':sha(OUT/'tiny-head.pt'),'scope':'synthetic English location/possession/state screen',
                'authority_granted':False}
