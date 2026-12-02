"""Build K0's fixed lexical-token and deterministic-position feature stream."""
from __future__ import annotations
import hashlib,json,sys
from pathlib import Path
import numpy as np

ROOT=Path(__file__).resolve().parents[1]; PILOT=ROOT/"pilot"; DATA=PILOT/"dataset-r13-unique-train-full-dev"
SOURCE=ROOT.parents[1]; sys.path.insert(0,str(SOURCE/"vendor"/"transformers-5.16.1"))
from transformers import GPT2Tokenizer,GPT2TokenizerFast
SNAPSHOT=Path(r"C:\Users\shuga\.cache\huggingface\hub\models--dmis-lab--UltraBERT-150M\snapshots\f821af159246ab4ac84669d42533281366bc55ab")
TOKENIZER_HASHES={"tokenizer.json":"38734bb17ef19f84c67b5eb5692bea19801ffd02cb5c5ffc11429e76b0242e08",
                  "tokenizer_config.json":"3a612a73deb56eb875a917534a2436ee1934e0c6b9458e28b326cb3bfb4661a9"}

def sha(p:Path):return hashlib.sha256(p.read_bytes()).hexdigest()
def main():
    out=PILOT/"features"/"k0-static"
    if out.exists():raise SystemExit(f"refusing to overwrite {out}")
    for name,expected in TOKENIZER_HASHES.items():
        if sha(SNAPSHOT/name)!=expected:raise SystemExit(f"pinned tokenizer hash mismatch: {name}")
    fast=GPT2TokenizerFast.from_pretrained(str(SNAPSHOT),local_files_only=True)
    slow=GPT2Tokenizer.from_pretrained(str(SNAPSHOT),local_files_only=True)
    if fast.vocab_size!=slow.vocab_size:raise SystemExit("vocabulary mismatch")
    out.mkdir(parents=True)
    rng=np.random.default_rng(1701)
    table=rng.standard_normal((fast.vocab_size,768),dtype=np.float32)*np.float32(0.02)
    table_path=out/"lexical_lookup.f32.npy"
    np.save(table_path,table,allow_pickle=False)
    rows={}; total=0
    for split in ("train","dev"):
        inputs=[json.loads(x) for x in (DATA/split/"input.jsonl").read_text(encoding="utf-8").splitlines()]
        meta=[]
        for row in inputs:
            enc=fast(row["text"],add_special_tokens=True,truncation=False,return_offsets_mapping=True)
            ids=slow(row["text"],add_special_tokens=True,truncation=False)["input_ids"]
            if ids!=enc["input_ids"]:raise SystemExit(f"tokenizer ID mismatch: {row['document_id']}")
            start=total; total+=len(ids)
            meta.append({"document_id":row["document_id"],"start":start,"length":len(ids),"input_ids":ids,
                         "offsets_char":enc["offset_mapping"],"text_sha256":hashlib.sha256(row["text"].encode()).hexdigest()})
        rows[split]=meta
    arr_path=out/"features.f32.npy"
    arr=np.lib.format.open_memmap(arr_path,mode="w+",dtype=np.float32,shape=(1,total,768))
    inv=np.arange(768,dtype=np.float32)
    denom=np.power(10000.0,(2*(inv//2))/768.0,dtype=np.float32)
    for split,meta in rows.items():
        for row in meta:
            ids=np.asarray(row["input_ids"],dtype=np.int64)
            pos=np.arange(row["length"],dtype=np.float32)[:,None]
            phase=pos/denom[None,:]
            pe=np.where((np.arange(768)%2)[None,:]==0,np.sin(phase),np.cos(phase)).astype(np.float32)*np.float32(0.02)
            a=row["start"];b=a+row["length"]
            arr[0,a:b,:]=table[ids]+pe
        (out/f"{split}-index.json").write_text(json.dumps(meta,ensure_ascii=False,separators=(",",":"))+"\n",encoding="utf-8")
    arr.flush()
    rec={"schema":"ff-kestrel-00n.r13-feature-cache.v1","lane":"k0-static","encoder_parameters":0,
         "random_seed":1701,"random_source":"NumPy default_rng(1701), fixed token-ID table; no pretrained model; no contextual mixing",
         "position_features":"sinusoidal, 768 dims, fixed amplitude 0.02", "layers_saved":1,"hidden_size":768,
         "dtype":"float32","forward_passes":0,"tokens_processed":total,
         "lexical_lookup_sha256":sha(table_path),"feature_file_bytes":arr_path.stat().st_size,
         "feature_file_sha256":sha(arr_path),"splits":{s:{"examples":len(m),"index_sha256":sha(out/f"{s}-index.json")} for s,m in rows.items()},
         "numpy":np.__version__}
    (out/"FEATURE_CACHE_RECEIPT.json").write_text(json.dumps(rec,sort_keys=True,indent=2)+"\n",encoding="utf-8")
    print(json.dumps(rec,sort_keys=True))
if __name__=="__main__":main()
