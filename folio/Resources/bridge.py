"""Serve one JSON line at a time until Folio closes the input pipe."""
from contextlib import ExitStack
from datetime import timezone
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unicodedata

from calibre.library import db
from calibre.ptempfile import base_dir, override_base_dir
from calibre.utils.config import prefs
from calibre.utils.lock import create_single_instance_mutex


def key(text):
    return ''.join(ch for ch in unicodedata.normalize('NFKD', text).casefold() if ch.isalnum())


def modified(api, i):
    stamp = api.field_for('last_modified', i)
    return stamp.astimezone(timezone.utc).isoformat(timespec='seconds') if stamp else ''


def book(api, root, i):
    def field(name, fallback=''):
        return api.field_for(name, i) or fallback

    directory = root / field('path')
    files = {}
    for fmt in api.formats(i):
        path = api.format_abspath(i, fmt)
        if path and Path(path).resolve().is_relative_to(root):
            files[fmt] = path
    cover = directory / 'cover.jpg'
    return dict(id=i, uuid=field('uuid'), title=field('title'), authors=field('authors', []),
                tags=sorted(field('tags', []), key=str.casefold), series=field('series'),
                index=field('series_index', 1), publisher=field('publisher'),
                isbn=field('identifiers', {}).get('isbn', ''), rating=field('rating', 0),
                notes=field('comments'), modified=modified(api, i),
                added=str(field('timestamp')), published=str(field('pubdate')),
                files=files, cover=str(cover) if field('cover', 0) and cover.is_file()
                and cover.resolve().is_relative_to(root) else None)


def snapshot(api, root):
    groups = {name: [entry[0] for entry in entries if entry[1] == 'tags']
              for name, entries in api.pref('user_categories', {}).items()}
    trash = [dict(id=t.book_id, title=t.title, author=t.author)
             for t in api.list_trash_entries()[0] if t.restorable]
    return dict(path=str(root), libraryID=api.library_id, groups=groups, trash=trash,
                books=[book(api, root, i) for i in api.all_book_ids()])


def rename_tag(api, data):
    old, new = data['old'], data['new'].strip()
    if not new or new == old or ',' in new or not new.isprintable():
        raise ValueError('Enter a different tag name without commas or control characters.')
    item = api.get_item_id('tags', old, case_sensitive=True)
    if item is None:
        raise ValueError('This tag changed. Refresh the library before renaming it.')
    books = api.books_for_field('tags', item)
    if not books or {api.field_for('uuid', i) for i in books} != set(data['bookUUIDs']):
        raise ValueError('The books with this tag changed. Refresh before renaming it.')
    if api.get_item_id('tags', new) not in (None, item):
        raise ValueError('That tag already exists. Choose a different name.')

    # Calibre stores User Category entries by name, independently of tag IDs.
    groups = api.pref('user_categories', {})
    updated = {}
    for group, entries in groups.items():
        rows = []
        included = False
        for entry in entries:
            if entry[1] == 'tags' and (entry[0] == new or api.get_item_id('tags', entry[0]) == item):
                if included:
                    continue
                entry = [new, *entry[1:]]
                included = True
            rows.append(entry)
        updated[group] = rows
    changed, _ = api.rename_items('tags', {item: new})
    if updated != groups:
        api.set_pref('user_categories', updated)
    return changed


def edit(api, i, data):
    from calibre.utils.img import image_from_data, image_to_data

    if not data['title'].strip() or not data['authors']:
        raise ValueError('Enter a title and at least one author.')
    cover = data.get('newCover')
    if cover:
        cover = image_to_data(image_from_data(Path(cover).read_bytes()))
    for name in ('title', 'authors', 'publisher', 'series', 'tags', 'rating'):
        value = data[name]
        old = api.field_for(name, i)
        if name == 'tags' and set(old or ()) == set(value):
            continue
        if isinstance(old, tuple):
            old = list(old)
        if (old or '') != (value or ''):
            api.set_field(name, {i: value}, allow_case_change=False)
    if data['series'] and api.field_for('series_index', i) != data['index']:
        api.set_field('series_index', {i: data['index']})
    ids = dict(api.field_for('identifiers', i) or {})
    if ids.get('isbn', '') != data['isbn']:
        if data['isbn']:
            ids['isbn'] = data['isbn']
        else:
            ids.pop('isbn', None)
        api.set_field('identifiers', {i: ids})
    if cover:
        api.set_cover({i: cover})


def add(api, paths):
    from calibre.ebooks.metadata.meta import metadata_from_formats

    skipped, failures, added = [], [], []
    existing = {key(api.field_for('title', i)) for i in api.all_book_ids()}
    for path in paths:
        file = Path(path)
        try:
            if not file.is_file() or file.stat().st_size == 0:
                raise ValueError('Missing or empty file')
            mi = metadata_from_formats([path], force_read_metadata=True)
            title = key(mi.title or file.stem)
            if title in existing:
                skipped.append(file.name)
                continue
            ids, duplicates = api.add_books([(mi, {file.suffix[1:].upper(): path})], add_duplicates=False)
            if duplicates or not ids:
                skipped.append(file.name)
                continue
            added.extend(ids)
            existing.add(title)
        except Exception as error:
            failures.append(f'{file.name} — {error}')
    report = [f'Added {len(added)}. Original files kept.']
    if skipped:
        report.append('Skipped possible duplicates\n' + '\n'.join(skipped))
    if failures:
        report.append('Could not import\n' + '\n'.join(failures))
    return added, '\n\n'.join(report)


def convert(api, i, data):
    fmt = data['target']
    if fmt not in {'EPUB', 'PDF', 'MOBI', 'AZW3', 'TXT', 'DOCX'} or fmt in api.formats(i):
        raise ValueError('Choose a new output format. Existing files are never overwritten.')
    if data['source'] not in api.formats(i):
        raise ValueError('The selected source format is missing.')
    source = api.format_abspath(i, data['source'])
    with tempfile.TemporaryDirectory() as work:
        dest = str(Path(work) / ('converted.' + fmt.lower()))
        command = Path(sys.executable).with_name('ebook-convert')
        result = subprocess.run([str(command), source, dest], stdin=subprocess.DEVNULL,
                                stdout=subprocess.PIPE,
                                stderr=subprocess.STDOUT, timeout=600)
        if result.returncode or not Path(dest).is_file():
            raise ValueError('Conversion failed. ' + result.stdout.decode(errors='replace')[-600:])
        if not api.add_format(i, fmt, dest, replace=False):
            raise ValueError('Calibre could not store the converted file.')


def handle(req):
    op = req['op']
    root = Path(req.get('path') or prefs['library_path'] or '').expanduser().resolve()
    if not (root / 'metadata.db').is_file():
        raise ValueError('Choose a Calibre library folder containing metadata.db.')
    write = op != 'list'
    with ExitStack() as stack:
        if write:
            # singleinstance() would keep this mutex until the worker exits.
            release = create_single_instance_mutex('db')
            if release is None:
                raise ValueError('Quit Calibre and its content server before making changes. You can keep browsing in Folio.')
            stack.callback(release)
        else:
            # Calibre normally keeps its read-only catalog copy until process exit.
            scratch = stack.enter_context(tempfile.TemporaryDirectory(dir=base_dir()))
            stack.enter_context(override_base_dir(scratch))
        library = db(str(root), read_only=not write)
        stack.callback(library.close)
        api = library.new_api
        if not write:
            return snapshot(api, root)
        if req.get('libraryID') != api.library_id:
            raise ValueError('This library changed. Refresh before editing.')
        message = None
        if op == 'renameTag':
            changed = rename_tag(api, req)
        elif op == 'add':
            changed, message = add(api, req['paths'])
        elif op == 'restore':
            api.move_book_from_trash(req['id'])
        else:
            i = req['id']
            if (i not in api.all_book_ids() or api.field_for('uuid', i) != req['uuid']
                    or modified(api, i) != req['modified']):
                raise ValueError('This book changed. Refresh the library before editing.')
            if op == 'edit':
                edit(api, i, req)
            elif op == 'trash':
                api.remove_books({i}, permanent=False)
            elif op == 'convert':
                convert(api, i, req)
            else:
                raise ValueError('Unknown command')
        if op != 'trash':
            api.dump_metadata(changed if op in ('add', 'renameTag') else [req['id']])
        return dict(snapshot(api, root), message=message)


def reply(line):
    try:
        return json.dumps(handle(json.loads(line)), ensure_ascii=False).encode('utf-8')
    except Exception as exc:
        return json.dumps({'error': str(exc) or type(exc).__name__}).encode('utf-8')


if __name__ == '__main__':
    # Reserve the original stdout pipe for replies. Calibre and plugins can print diagnostics.
    with os.fdopen(os.dup(sys.stdout.fileno()), 'wb') as replies:
        os.dup2(sys.stderr.fileno(), sys.stdout.fileno())
        for line in sys.stdin.buffer:
            try:
                replies.write(b'FOLIO:' + reply(line) + b'\n')
                replies.flush()
            except BrokenPipeError:
                break
