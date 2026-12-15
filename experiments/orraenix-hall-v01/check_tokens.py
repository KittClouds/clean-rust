from stage import *
from tokenizers import Tokenizer
tok=Tokenizer.from_file(r'D:\phoenix-models\jina-embeddings-v5-text-nano-retrieval\tokenizer.json')
tok.no_truncation()
tok.no_padding()
sizes=[]
for r in load(d/'selected.json')['domains']['foxglove'][4:]:
 buf=(d/'payload'/r['key']['local_id']).read_bytes()
 texts=[]
 while buf:
    text=buf[:1536].decode('utf8','ignore')
    if len(buf)>1536:
        cut=max((i for i,c in enumerate(text) if c.isspace()),default=0)
        if len(text[:cut].encode())>1200:text=text[:cut]
    buf=buf[len(text.encode()):]
    texts.append('Document: '+text)
 sizes.extend(len(x.ids) for x in tok.encode_batch(texts))
print(len(sizes),max(sizes),sum(n>1024 for n in sizes))
