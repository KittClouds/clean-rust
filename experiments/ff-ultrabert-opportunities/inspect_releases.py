"""Pin public metadata/code only. Never import Hub code or download weights."""
import hashlib
import json
import subprocess
import sys
import urllib.request
from pathlib import Path

OUT = Path('C:/phoenix-target-overgraph/ultrabert-inspection-20261014-v01')
REPOS = ['dmis-lab/UltraBERT-150M', 'dmis-lab/UltraBERT-380M',
         'dmis-lab/UltraBERT-Embed-150M']

def main():
    OUT.mkdir(parents=True, exist_ok=True)
    results = []
    for repo in REPOS:
        with urllib.request.urlopen('https://huggingface.co/api/models/' + repo, timeout=30) as r:
            metadata = json.load(r)
        revision = metadata['sha']
        folder = OUT / repo.split('/')[1]
        folder.mkdir(exist_ok=True)
        with (folder / 'hub-metadata.json').open('x', encoding='utf-8') as f:
            json.dump(metadata, f, indent=2)
        files = [x['rfilename'] for x in metadata['siblings'] if
                 x['rfilename'].endswith('.py') or
                 Path(x['rfilename']).name in {'README.md', 'config.json',
                 'requirements.txt', 'modules.json', 'sentence_bert_config.json',
                 'config_sentence_transformers.json'}]
        command = [str(Path(sys.executable).parent / 'Scripts/hf.exe'), 'download',
                   repo, *files, '--revision', revision, '--local-dir', str(folder)]
        subprocess.run(command, check=True)
        hashes = {name: hashlib.sha256((folder / name).read_bytes()).hexdigest()
                  for name in files}
        config = json.loads((folder / 'config.json').read_text())
        record = {'repo_id': repo, 'revision': revision, 'files': hashes,
                  'config': config, 'hub_tensor_counts': metadata.get('safetensors'),
                  'weights_downloaded': False, 'remote_code_executed': False}
        results.append(record)
        print(json.dumps(record), flush=True)
    with (OUT / 'RELEASE-INSPECTION.json').open('x', encoding='utf-8') as f:
        json.dump({'client_date': '2026-10-14', 'repos': results}, f, indent=2)

if __name__ == '__main__':
    main()
