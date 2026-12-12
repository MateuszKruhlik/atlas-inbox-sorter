"""Receipt-backed media imports. Only a proven new, unchanged original can receive metadata."""

import copy
import unicodedata
from pathlib import Path

from atlas_inbox.review.core import (
    ReviewError,
    collection_map,
    digest,
    live_item,
    memberships,
    normalized,
    now,
    paged,
    read_json,
    require_library,
    write_json,
)

from .sources import sha


def matches_name(native, asset):
    return unicodedata.normalize('NFC', native.get('name', '')) == unicodedata.normalize(
        'NFC', Path(asset['path']).name
    )


def confirm_file(row, asset):
    dest = Path(row.get('path') or '')
    if (
        row.get('kind') != asset['kind']
        or not row.get('original_available')
        or row.get('content_hash') != asset['sha256']
        or not dest.is_file()
        or sha(dest) != asset['sha256']
    ):
        raise ReviewError('Cannot verify imported original.')


def guard_original(client, expected):
    if normalized(live_item(client, expected['id'])) != normalized(expected):
        raise ReviewError('Frozen source or matched copy changed.')


class Importer:
    def __init__(self, client, policy, boards, work, batch):
        self.client, self.policy, self.boards = client, policy, boards
        self.batch = batch
        self.originals = {r['id']: r['native'] for r in batch['base']['items']}
        self.path = work / 'imports.json'
        self.state = (
            read_json(self.path)
            if self.path.is_file()
            else {'binding': digest(batch), 'outcomes': {}, 'pending': None, 'events': []}
        )
        if self.state['binding'] != digest(batch):
            raise ReviewError('Import checkpoint mismatch.')

    def save(self):
        write_json(self.path, self.state)

    def guard(self, asset):
        require_library(self.client, self.batch['base'])
        if collection_map(self.client.call('list_collections'), self.policy) != self.boards:
            raise ReviewError('Collection identities changed.')
        guard_original(self.client, self.originals[asset['card_id']])
        if sha(asset['path']) != asset['sha256']:
            raise ReviewError('Staged file changed.')

    def resolve(self, asset, event):
        # If the reply was lost, require the exact staged filename, bytes, a new ID and Inbox.
        response = event.get('reply', {})
        items = response.get('items') or []
        if len(items) == 1 and not response.get('duplicates') and not response.get('failed'):
            key = items[0].get('id') or items[0].get('item_id')
            if not key:
                raise ReviewError('Import reply lacks an ID.')
            native = live_item(self.client, key)
        else:
            matches = [r for r in paged(self.client) if r.get('content_hash') == asset['sha256']]
            if len(matches) > 1:
                raise ReviewError('Ambiguous import after interruption.')
            if not matches:
                if response.get('failed') or response.get('skipped_unsupported'):
                    return {'status': 'failed'}
                if not response:
                    return None
                raise ReviewError('Cannot verify import or duplicate.')
            native = live_item(self.client, matches[0]['id'])
            if (
                response.get('duplicates')
                or response.get('skipped_duplicate')
                or native['id'] in self.batch['known_ids']
                or not matches_name(native, asset)
            ):
                confirm_file(native, asset)
                return {'status': 'duplicate', 'native': native}
        confirm_file(native, asset)
        if (
            native['id'] in self.batch['known_ids']
            or not matches_name(native, asset)
            or native.get('tags')
            or set(memberships(native)) != {self.boards['inbox']}
            or any(native.get(k) for k in asset['fields'])
        ):
            raise ReviewError('Unexpected state after import. No metadata overwritten.')
        return {'status': 'imported', 'native': native}

    def import_one(self, asset):
        key = asset['key']
        outcomes = self.state['outcomes']
        event = self.state['pending']
        if event and event['key'] != key:
            raise ReviewError('Pending operation belongs to a different file.')
        self.guard(asset)
        if key not in outcomes:
            result = None
            if event:
                if event['action'] != 'import_files':
                    raise ReviewError('Unmatched import receipt.')
                result = self.resolve(asset, event)
            if result is None:
                args = {'paths': [asset['path']], 'collection': self.boards['inbox'], 'duplicates': 'skip'}
                event = {'key': key, 'action': 'import_files', 'args': args, 'at': now()}
                self.state['pending'] = event
                self.save()
                event['reply'] = self.client.call('import_files', args)
                self.save()
                result = self.resolve(asset, event)
                if result is None:
                    raise ReviewError('Import did not reach a verified state.')
            outcomes[key] = result
            self.state['events'].append(dict(event, result=result['status'], verified=now()))
            self.state['pending'] = None
            self.save()
        entry = outcomes[key]
        if entry['status'] != 'imported' or entry.get('complete'):
            return
        before = entry['native']
        target = {**before, **asset['fields']}
        self.guard(asset)
        actual = live_item(self.client, before['id'])
        pending = self.state['pending']
        if normalized(actual) == normalized(before):
            args = {'item_id': before['id'], **asset['fields']}
            if pending and (pending['action'] != 'set_metadata' or pending['args'] != args):
                raise ReviewError('Invalid metadata intention.')
            self.state['pending'] = {'key': key, 'action': 'set_metadata', 'args': args, 'at': now()}
            self.save()
            self.client.call('set_metadata', args)
            actual = live_item(self.client, before['id'])
        elif not pending or pending['action'] != 'set_metadata':
            raise ReviewError('Imported file changed before caption could be saved.')
        if normalized(actual) != normalized(target):
            raise ReviewError('Caption or author readback failed.')
        confirm_file(actual, asset)
        self.state['events'].append(dict(self.state['pending'], verified=now()))
        entry['native'], entry['complete'] = actual, True
        self.state['pending'] = None
        self.save()

    def prepare_apply(self, progress):
        original = self.batch['base']
        for row in original['items']:
            guard_original(self.client, row['native'])
        for row in self.batch['reused'].values():
            guard_original(self.client, row)
        assets = self.batch['assets']
        for n, asset in enumerate(assets, 1):
            entry = self.state['outcomes'].get(asset['key'])
            if entry and (entry.get('complete') or entry['status'] != 'imported'):
                if 'native' in entry:
                    guard_original(self.client, entry['native'])
                continue
            progress('Dodaję brakujące pliki', n, len(assets))
            self.import_one(asset)
        if self.state['pending']:
            raise ReviewError('Unresolved import checkpoint.')
        snap = copy.deepcopy(original)
        decisions = copy.deepcopy(self.batch['decisions'])
        replacements, failed, duplicates = {}, set(), self.batch['duplicates']
        for asset in assets:
            entry = self.state['outcomes'][asset['key']]
            if entry['status'] == 'failed':
                failed.add(asset['path'])
                continue
            new = entry['native']
            replacements[asset['path']] = new['path']
            if entry['status'] == 'duplicate':
                duplicates += 1
                continue
            snap['items'].append(
                {'id': new['id'], 'native': new, 'visual_path': new.get('thumbnail_path') or new['path']}
            )
            snap['ids'].append(new['id'])
            decisions[new['id']] = copy.deepcopy(asset['decision'])
        for item, row in decisions.items():
            paths = row['evidence']['paths']
            if failed.intersection(paths) or any(
                a['path'] in failed and a['card_id'] == item for a in assets
            ):
                row['roles']['needs_review'] = True
                row['final_tags'] = sorted(set(row['final_tags']) | {self.policy['data']['review_tag']})
                row['reason_pl'] = 'Atlas nie przyjął załącznika. Sprawdź źródło.'
                row['evidence']['unavailable_reason'] = row['reason_pl']
                if not any(p not in failed for p in paths):
                    row['roles']['visual_reference'] = False
            row['evidence']['paths'] = [replacements.get(p, p) for p in paths if p not in failed]
        return snap, decisions, duplicates
