from common import *


def main():
    source_dir = OUT / 'source'
    source_dir.mkdir(exist_ok=False)
    records = {}
    for source in sorted(HERE.glob('*.py')):
        destination = source_dir / source.name
        with source.open('rb') as src, destination.open('xb') as dst:
            data = src.read()
            dst.write(data)
        digest = bytes_sha(data)
        assert sha(source) == sha(destination) == digest
        records[source.name] = {'workspace_sha256': digest, 'snapshot_sha256': sha(destination)}
    write(OUT / 'SOURCE-SNAPSHOT.json', {
        'source_directory': 'source/',
        'files': records,
        'all_workspace_sources_equal_snapshot': True,
    })
    print('SOURCE_SNAPSHOT_COMPLETE', len(records), flush=True)


if __name__ == '__main__':
    main()
