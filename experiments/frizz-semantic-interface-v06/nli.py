"""Frozen local ONNX NLI. Short pairs, explicit caps, CPU only, no truncation."""
import time
from collections import OrderedDict
from common import NLI
class NLIModel:
    def __init__(self):
        import numpy as np,onnxruntime as ort
        from tokenizers import Tokenizer
        self.np=np;start=time.perf_counter();options=ort.SessionOptions()
        options.intra_op_num_threads=4;options.inter_op_num_threads=1
        options.execution_mode=ort.ExecutionMode.ORT_SEQUENTIAL
        self.session=ort.InferenceSession(str(NLI/'onnx/model.onnx'),sess_options=options,providers=['CPUExecutionProvider'])
        self.tokenizer=Tokenizer.from_file(str(NLI/'tokenizer.json'))
        self.tokenizer.enable_padding(pad_id=0,pad_token='[PAD]')
        self.cache=OrderedDict();self.load_seconds=time.perf_counter()-start;self.seconds=0.;self.pairs=0
    def score(self,pairs):
        missing=list(dict.fromkeys(p for p in pairs if p not in self.cache));start=time.perf_counter()
        for begin in range(0,len(missing),16):
            batch=missing[begin:begin+16];enc=self.tokenizer.encode_batch(batch)
            if any(len(e.ids)>256 for e in enc):raise ValueError('PAIR_TOKEN_CAP_NO_TRUNCATION')
            xs={i.name:self.np.asarray([e.ids if i.name=='input_ids' else e.attention_mask for e in enc],dtype=self.np.int64) for i in self.session.get_inputs()}
            logits=self.session.run(None,xs)[0];probs=self.np.exp(logits-logits.max(axis=1,keepdims=True));probs/=probs.sum(axis=1,keepdims=True)
            for pair,v in zip(batch,probs):self.cache[pair]=list(map(float,v))
            self.pairs+=len(batch)
        result=[self.cache[p] for p in pairs]
        while len(self.cache)>16384:self.cache.popitem(last=False)
        self.seconds+=time.perf_counter()-start
        return result
    def choose(self,text,hypotheses):return self.score([(text,h) for h in hypotheses])
    def stats(self):return dict(model_load_seconds=self.load_seconds,model_seconds=self.seconds,pairs=self.pairs,cache_pairs=len(self.cache),GPU_used=False)
_model=None
def model():
    global _model
    if _model is None:_model=NLIModel()
    return _model
