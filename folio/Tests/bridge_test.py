"""Integration test using an isolated Calibre profile and a temporary library."""
import base64
from contextlib import ExitStack
import json
import os
from pathlib import Path
import subprocess
import tempfile

bin_dir = Path(os.getenv('CALIBRE_APP', '/Applications/calibre.app')) / 'Contents/MacOS'
runner = [bin_dir / 'calibre-debug', '--run-without-debug']
bridge = Path(__file__).resolve().parents[1] / 'Resources/bridge.py'


def call(op, failure=False, **payload):
    request = dict(payload, op=op, path=str(library), libraryID=library_id)
    worker.stdin.write(json.dumps(request) + '\n')
    worker.stdin.flush()
    line = worker.stdout.readline()
    assert line.startswith('FOLIO:'), line[:100]
    data = json.loads(line[6:])
    assert failure == ('error' in data), data.get('error', 'Unexpected success')
    return data


def ref(book):
    return {k: book[k] for k in ('id', 'uuid', 'modified')}


with tempfile.TemporaryDirectory() as work, ExitStack() as stack:
    library = Path(work) / 'Library'
    library.mkdir()
    profile = Path(work) / 'Profile'
    profile.mkdir()
    os.environ['CALIBRE_CONFIG_DIRECTORY'] = str(profile)
    subprocess.run([bin_dir / 'calibredb', 'add', '--with-library', library, '--empty', '--title', 'Empty', '--tags', 'fiction,other'], check=True)
    scratch = Path(work) / 'Calibre temporary files'
    scratch.mkdir()
    os.environ['CALIBRE_TEMP_DIR'] = str(scratch)
    worker = stack.enter_context(subprocess.Popen(
        [*runner, '-e', bridge], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True))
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
    subprocess.run([*runner, '-c', """
from calibre.library import db
import sys
library = db(sys.argv[-1])
library.new_api.set_pref('user_categories', {
    'A': [['fiction', 'tags', 0], ['fiction', 'publisher', 0], ['other', 'tags', 0]],
    'B': [['fiction', 'tags', 0]]})
library.close()
""", '--', library], check=True)
    uuids = [b['uuid'] for b in changed['books']]
    for name in ('', 'one,two', 'OTHER', 'fiction'):
        call('renameTag', failure=True, old='fiction', new=name, bookUUIDs=uuids)
    call('renameTag', failure=True, old='fiction', new='Stories', bookUUIDs=uuids[:1])
    renamed = call('renameTag', old='fiction', new=' Fiction ', bookUUIDs=uuids)
    assert all('Fiction' in b['tags'] for b in renamed['books'])
    call('renameTag', old='Fiction', new='Stories', bookUUIDs=uuids)
    call('renameTag', failure=True, old='Fiction', new='Old', bookUUIDs=uuids)
    saved = call('list')
    assert saved['groups'] == {'A': ['Stories', 'other'], 'B': ['Stories']}, saved['groups']
    assert sorted(b['tags'] for b in saved['books']) == [['Stories'], ['other', 'Stories']]
    book = next(b for b in saved['books'] if b['files'])
    print('Library-wide tag rename, groups, case changes, collisions and stale tags passed.')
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
    # Read through the same worker while a separate Calibre process holds the write lock.
    # This also proves the preceding restore released it.
    with subprocess.Popen([*runner, '-c', """
from calibre.utils.lock import singleinstance
import sys
if not singleinstance('db'):
    raise RuntimeError('Worker retained the write lock')
print('ready', flush=True)
sys.stdin.readline()
"""], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True) as holder:
        assert holder.stdout.readline().strip() == 'ready'
        assert len(call('list')['books']) == 2
        assert 'Quit Calibre' in call('restore', id=-1, failure=True)['error']
    assert not list(scratch.rglob('*_metadata_ro.db')), 'Temporary catalog copies accumulated'
    worker.stdin.close()
    assert worker.wait(timeout=10) == 0
    print('Worker reuse, lock release, contention and clean shutdown passed.')
    print('Import, duplicate detection, metadata, conversion, stale IDs, trash and restore passed.')
