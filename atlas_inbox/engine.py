"""One explicit local run. No watcher, scheduler, polling service or external model."""

import fcntl
import re
import shutil
import time
from datetime import datetime
from pathlib import Path
from uuid import uuid4

from atlas_inbox.review.client import AtlasClient, ReviewError
from atlas_inbox.review.core import (
    apply,
    check,
    collection_map,
    digest,
    identity,
    memberships,
    now,
    paged,
    read_json,
    snapshot,
    write_json,
)

from .imports import Importer, confirm_file, guard_original
from .journal import Journal
from .planning import Planner, frozen_plan
from .sources import sha


class Busy(ReviewError):
    pass


class InboxClient(AtlasClient):
    ALLOWED = AtlasClient.ALLOWED | {'import_files', 'set_metadata'}
    ACKNOWLEDGED = AtlasClient.ACKNOWLEDGED | {'set_metadata'}

    def __init__(self, boards):
        super().__init__(token_file=Path.home() / 'Library/Application Support/Atlas/.mcp-token')
        self.boards = boards

    def call(self, name, arguments=None):
        args = arguments or {}
        if name == 'remove_from_collection' and args.get('collection') != self.boards['inbox']:
            raise ReviewError('Only Inbox may be cleared.')
        if name == 'add_to_collection' and (
            args.get('move') is not False
            or args.get('collection') not in {self.boards[k] for k in ('references', 'review', 'knowledge')}
        ):
            raise ReviewError('Unapproved collection.')
        if name == 'set_metadata' and (
            not args.get('item_id')
            or set(args) - {'item_id', 'source_url', 'source_urls', 'author', 'context'}
        ):
            raise ReviewError('Unexpected metadata fields.')
        if name == 'import_files' and (
            args.get('collection') != self.boards['inbox']
            or args.get('duplicates') != 'skip'
            or len(args['paths']) != 1
        ):
            raise ReviewError('Unexpected import target.')
        return super().call(name, arguments)


def view_binding(folder_list, boards, policy):
    output = {}
    if not policy['data'].get('views'):
        raise ReviewError('Missing smart folder settings.')
    for name, tag in policy['data']['views'].items():
        matches = [f for f in folder_list['smart_folders'] if f['name'] == name]
        if len(matches) != 1:
            raise ReviewError('Smart folder missing or renamed.')
        entry = matches[0]
        definition = entry['definition']
        rules = [{k: v for k, v in rule.items() if k != 'id'} for rule in definition['rules']]
        expected = [
            {'field': 'collection', 'op': 'isIn', 'refID': boards['references']},
            {'field': 'tag', 'op': 'contains', 'text': tag},
            {'field': 'type', 'op': 'isNot', 'text': 'link'},
        ]
        if (
            definition.get('match') != 'all'
            or definition.get('expect') is not True
            or len(rules) != 3
            or any(r not in rules for r in expected)
        ):
            raise ReviewError('Smart folder definition changed.')
        if not entry.get('id') or entry['id'] in output.values():
            raise ReviewError('Invalid smart folder identity.')
        output[tag] = entry['id']
    return output


def guard(client, policy, binding, *, views=False):
    info = client.call('library_info')
    if identity(info) != binding['library'] or info.get('read_only'):
        raise ReviewError('Wrong open Atlas library or read-only library.')
    if policy['sha256'] != binding['policy']:
        raise ReviewError('Taxonomy changed.')
    if collection_map(client.call('list_collections'), policy) != binding['boards']:
        raise ReviewError('Collection identities changed.')
    if (
        views
        and binding['views']
        and view_binding(client.call('list_smart_folders'), binding['boards'], policy) != binding['views']
    ):
        raise ReviewError('Smart folder identities changed.')


def guard_snapshot(snap, binding, policy):
    if (
        snap['library_identity'] != binding['library']
        or snap['scope'] != 'inbox'
        or snap['policy']['sha256'] != binding['policy']
        or collection_map(snap['inventory']['collections'], policy) != binding['boards']
    ):
        raise ReviewError('Wrong frozen Inbox.')
    if (
        binding['views']
        and view_binding(snap['inventory']['smart_folders'], binding['boards'], policy) != binding['views']
    ):
        raise ReviewError('Smart folder identities changed.')


def preflight(client, policy, snap, plan):
    before = {x['id']: x['native'] for x in snap['items']}
    for row in plan['items']:
        if not set(before[row['id']].get('tags', [])) <= set(row['final_tags']):
            raise ReviewError('Manual tags are protected.')
    check_result = check(client, policy, snap, plan, preserve_for_review=True)
    if not check_result['valid']:
        raise ReviewError('Frozen Inbox preflight failed.')
    return check_result


def view_readback(client, binding, items):
    """Check actual membership in saved smart folders, including exclusion of original links."""
    result = {}
    for tag, folder in binding['views'].items():
        expected = {
            r['id']
            for r in items
            if tag in r.get('tags', [])
            and r['kind'] != 'link'
            and binding['boards']['references'] in memberships(r)
        }
        touched = {r['id'] for r in items if tag in r.get('tags', []) or r['kind'] == 'link'}
        if not touched:
            continue
        seen, total, count = set(), None, 0
        while True:
            page = client.call(
                'search_items',
                {
                    'smart_folder': folder,
                    'limit': 200,
                    'offset': count,
                    'sort': 'date_added',
                    'order': 'asc',
                },
            )
            if total is None:
                total = page['total_matches']
            rows = page['items']
            count += len(rows)
            seen.update(q['id'] for q in rows)
            if count >= total or not rows:
                break
        if len(seen) != total or (seen & touched) != expected:
            raise ReviewError('Smart folder readback failed.')
        result[tag] = sorted(expected)
    return result


def summarize(work, batch, plan, report, duplicates, views):
    native = {i['id']: i for i in report['readback']}
    roles = {r['id']: r['roles'] for r in plan['items']}
    old_ids = set(batch['base']['ids'])
    summary = {
        'status': 'done',
        'incoming': len(old_ids),
        'filed': len(native),
        'imported': len(native) - len(old_ids),
        'duplicates': duplicates,
        'remaining': report['remaining_inbox_count'],
        'time': now(),
        'review': sum(v['needs_review'] for v in roles.values()),
        'references': sum(v['visual_reference'] for v in roles.values()),
        'knowledge': sum(v['knowledge'] for v in roles.values()),
        'views': views,
        'run': work.name,
        'report': str(work / 'Wynik.txt'),
    }
    lines = [
        'Atlas Inbox Sorter    ' + datetime.now().strftime('%d.%m.%Y %H:%M'),
        '',
        'Z Inboxu  {incoming}     Nowe pliki  {imported}     Pominięte kopie  {duplicates}'.format(
            **summary
        ),
        'Referencje  {references}     Nauka i narzędzia  {knowledge}     Do przejrzenia  {review}'.format(
            **summary
        ),
        'Pozostało w Inboxie  {remaining}'.format(**summary),
        '',
        'Jedna pozycja może być w kilku kolekcjach. Oryginały i opisy pozostały w Atlasie.',
    ]
    for review, title in ((True, 'Do przejrzenia'), (False, 'Uporządkowane')):
        rows = [r for r in plan['items'] if r['roles']['needs_review'] == review]
        if rows:
            lines += ['', title, '']
        for row in rows:
            item = native[row['id']]
            name = ' '.join((item.get('name') or item['kind']).split())[:110]
            prefix = 'Nowy plik · ' if item['id'] not in old_ids else ''
            lines += [
                prefix + name,
                '   ' + ' · '.join(memberships(item).values()) + '   /   ' + ', '.join(row['final_tags']),
            ]
            if review:
                lines += ['   ' + row['reason_pl']]
            lines += ['   atlas://item/' + item['id'], '']
    (work / 'Wynik.txt').write_text('\n'.join(lines) + '\n')
    write_json(work / 'summary.json', summary)
    return summary


def save_status(directory, result, start):
    latest = directory / 'Ostatni wynik.txt'
    if result['status'] == 'done':
        tmp = directory / 'wynik.tmp'
        shutil.copyfile(result['report'], tmp)
        tmp.replace(latest)
    elif result['status'] == 'empty' and latest.is_file():
        result['report'] = str(latest)
    result['seconds'] = round(time.monotonic() - start, 3)
    write_json(directory / 'last.json', result)
    return result


def run(client, policy, binding, directory, vision, net, progress=lambda *_: None):
    directory = Path(directory)
    directory.mkdir(mode=0o700, parents=True, exist_ok=True)
    with (directory / 'run.lock').open('a') as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise Busy('Another manual review is in progress.') from None
        return _run(client, policy, binding, directory, vision, net, progress)


def _run(client, policy, binding, directory, vision, net, progress):
    start = time.monotonic()
    boards = binding['boards']
    active = directory / 'active.json'
    guard(client, policy, binding)
    if active.is_file():
        pointer = read_json(active)
        if not re.fullmatch(r'[0-9a-f]{32}', pointer['run']):
            raise ReviewError('Invalid receipt reference.')
        work = directory / 'runs' / pointer['run']
        batch = read_json(work / 'batch.json')
        if digest(batch) != pointer['batch'] or pointer['binding'] != digest(binding):
            raise ReviewError('Manual review receipt mismatch.')
        guard_snapshot(batch['base'], binding, policy)
        guard(client, policy, binding, views=True)
        progress('Wznawiam porządkowanie', 0, 0)
    else:
        listed = paged(client, boards['inbox'])
        snap = snapshot(client, policy) if listed else None
        if not snap or not snap['ids']:
            return save_status(
                directory,
                {
                    'status': 'empty',
                    'incoming': 0,
                    'remaining': 0,
                    'imported': 0,
                    'duplicates': 0,
                    'review': 0,
                    'time': now(),
                },
                start,
            )
        guard_snapshot(snap, binding, policy)
        work = directory / 'runs' / uuid4().hex
        work.mkdir(parents=True, mode=0o700)
        try:
            has_links = any(r['native']['kind'] == 'link' for r in snap['items'])
            inventory = paged(client) if has_links else []
            planner = Planner(client, policy, boards, vision, net, work, inventory, progress)
            batch = planner.prepare(snap)
            batch['known_ids'] = sorted(r['id'] for r in inventory) if batch['assets'] else []
            guard(client, policy, binding, views=True)
            preflight(client, policy, snap, frozen_plan(snap, batch['decisions']))
            for asset in batch['assets']:
                if asset['card_id'] not in snap['ids'] or sha(asset['path']) != asset['sha256']:
                    raise ReviewError('Unverified import proposal.')
            pointer = {'run': work.name, 'batch': digest(batch), 'binding': digest(binding)}
            write_json(work / 'batch.json', batch)
            write_json(active, pointer)
        except Exception:
            if not active.exists():
                shutil.rmtree(work, ignore_errors=True)
            raise
    receipts = work / 'receipts'
    if 'application' in pointer:
        prepared = read_json(work / 'apply.json')
        if digest(prepared) != pointer['application']:
            raise ReviewError('Prepared Inbox plan mismatch.')
    else:
        importer = Importer(client, policy, boards, work, batch)
        snap, decisions, duplicates = importer.prepare_apply(progress)
        guard(client, policy, binding, views=True)
        plan = frozen_plan(snap, decisions)
        prepared = {
            'snap': snap,
            'plan': plan,
            'duplicates': duplicates,
            'preflight': preflight(client, policy, snap, plan),
        }
        write_json(work / 'apply.json', prepared)
        pointer['application'] = digest(prepared)
        write_json(active, pointer)
    snap = prepared['snap']
    plan = prepared['plan']
    guard_snapshot(snap, binding, policy)
    for native in batch['reused'].values():
        guard_original(client, native)
    progress('Porządkuję w Atlasie', 0, len(plan['items']))
    report = apply(
        client,
        policy,
        snap,
        plan,
        receipts,
        preserve_for_review=True,
        journal=Journal(snap),
        progress=lambda i, total: progress('Porządkuję w Atlasie', i, total),
    )
    if report['remaining_batch_inbox_ids']:
        raise ReviewError('Atlas did not file the whole batch.')
    progress('Sprawdzam wynik', 0, 0)
    guard(client, policy, binding, views=True)
    for item in report['readback']:
        if item['id'] not in batch['base']['ids']:
            exact = next((a for a in batch['assets'] if a['sha256'] == item.get('content_hash')), None)
            if not exact:
                raise ReviewError('Original file identity changed.')
            confirm_file(item, exact)
    views = view_readback(client, binding, report['readback'])
    guard(client, policy, binding)
    summary = summarize(work, batch, plan, report, prepared['duplicates'], views)
    save_status(directory, summary, start)
    active.unlink()
    # Only delete locally staged copies after originals, metadata and folders are verified.
    for child in ('staging', 'matches'):
        shutil.rmtree(work / child, ignore_errors=True)
    return summary
