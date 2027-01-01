"""Simulate worker errors without opening a library or performing writes."""
from calibre.constants import DEBUG
import json
import os
from pathlib import Path
import sys

for line in sys.stdin:
    action = json.loads(line)['op']
    if action in ('readCrash', 'writeCrash'):
        # Exit on the first attempt only. A replay will return a successful reply.
        marker = Path(os.environ['HOME']) / action
        if not marker.exists():
            marker.touch()
            os._exit(1)
    if action == 'error':
        result = {'error': 'Locked'}
    else:
        result = dict(path='', libraryID=str(os.getpid()), books=[], groups={}, trash=[],
                      message='debug' if DEBUG else 'normal')
        if action == 'large':
            result['message'] = '文' * 250000
    print('FOLIO:' + json.dumps(result, ensure_ascii=False), flush=True)
