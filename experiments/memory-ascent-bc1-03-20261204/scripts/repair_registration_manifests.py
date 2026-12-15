from pathlib import Path
root=Path(__file__).resolve().parents[1]
for p in root.glob('BC1-03-LIBRARY-RUN-MANIFEST*.json'):
 data=p.read_bytes()
 if data.endswith(bytes((92,110))): data=data[:-2]+b'\n'
 p.write_bytes(data)
 print(p.name, 'json_parse_pending', len(data))