"""Integration test using an isolated Calibre profile and a temporary library."""
import base64
import json
import os
from pathlib import Path
import subprocess
import tempfile

bin_dir = Path(os.getenv('CALIBRE_APP', '/Applications/calibre.app')) / 'Contents/MacOS'
bridge = Path(__file__).resolve().parents[1] / 'Resources/bridge.py'


def call(op, failure=False, **payload):
    request = dict(payload, op=op, path=str(library), libraryID=library_id)
    result = subprocess.run([bin_dir / 'calibre-debug', '-e', bridge], input=json.dumps(request),
                            text=True, capture_output=True, check=True)
    data = json.loads(result.stdout.split('FOLIO:')[-1])
    assert failure == ('error' in data), data.get('error', 'Unexpected success')
    return data


def ref(book):
    return {k: book[k] for k in ('id', 'uuid', 'modified')}


with tempfile.TemporaryDirectory() as work:
    library = Path(work) / 'Library'
    library.mkdir()
    profile = Path(work) / 'Profile'
    profile.mkdir()
    os.environ['CALIBRE_CONFIG_DIRECTORY'] = str(profile)
    subprocess.run([bin_dir / 'calibredb', 'add', '--with-library', library, '--empty', '--title', 'Empty'], check=True)
    library_id = ''
    first = call('list')
    library_id = first['libraryID']
    assert len(first['books']) == 1
    source = Path(work) / 'A sample.txt'
    source.write_text('The quick brown fox.\n' * 40)
    added = call('add', paths=[str(source), str(source)])
    assert len(added['books']) == 2 and 'Skipped' in added['message']
    book = next(b for b in added['books'] if b['files'])
    cover = Path(work) / 'cover.png'
    cover.write_bytes(base64.b64decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII='))
    changed = call('edit', newCover=str(cover), **ref(book), title='Test Book', authors=['Test Writer'], tags=['fiction'],
                   rating=8, series='Volumes', index=2, isbn='1234567890', publisher='Example')
    book = next(b for b in changed['books'] if b['files'])
    assert book['title'] == 'Test Book' and book['rating'] == 8 and book['tags'] == ['fiction']
    assert Path(book['files']['TXT']).is_file()
    assert Path(book['cover']).read_bytes().startswith(b'\xff\xd8')
    assert set(book['files']) == {'TXT'}
    assert book['isbn'] == '1234567890' and book['index'] == 2
    assert book['publisher'] == 'Example' and book['series'] == 'Volumes'
    reread = next(b for b in call('list')['books'] if b['files'])
    assert reread['uuid'] == book['uuid'] and reread['title'] == 'Test Book'
    call('trash', failure=True, **dict(ref(book), uuid='stale'))
    converted = call('convert', **ref(book), source='TXT', target='EPUB')
    book = next(b for b in converted['books'] if b['files'])
    assert set(book['files']) == {'EPUB', 'TXT'}
    call('convert', failure=True, **ref(book), source='TXT', target='EPUB')
    trash = call('trash', **ref(book))
    assert len(trash['books']) == 1 and len(trash['trash']) == 1
    restored = call('restore', id=book['id'])
    assert len(restored['books']) == 2 and not restored['trash']
    assert source.is_file()
    print('Import, duplicate detection, metadata, conversion, stale IDs, trash and restore passed.')
