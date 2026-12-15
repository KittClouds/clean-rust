from common import *
lock()
sources={n:sha(HERE/n) for n in ('extract.py','spans.py','freeze_extraction.py')}
receipt(OUT/'EXTRACTION-SPECIFICATION.json',{'sources':sources,'ABI':'full supplied text, final-depth mean for each observable JSON item, candidate, goal, entity binding and global',
    'Qwen_revision':REVISION,'root_chunk':32,'forward_microbatch':1,'qualification_padding_microbatch':2,
    'dtype':'BF16','attention':'SDPA','old_E_reused':False,'hidden_state_depth':24,
    'context_semantics':'complete original text; no redundant text+structured copy, no semantic cap',
    'masked_teacher_inputs':False,'protected_evaluation_opened':False})
import shutil
folder=OUT/'extraction-source-v01';folder.mkdir()
for n in sources:shutil.copy2(HERE/n,folder/n)
print('EXTRACTION DESIGN FROZEN, NO MODEL FORWARD YET',flush=True)
