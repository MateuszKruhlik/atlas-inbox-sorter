"""Workflow logic. Only tags and collection membership can be mutated."""

import copy
import hashlib
import json
import os
from datetime import date, datetime, timezone
from pathlib import Path
from urllib.parse import urlsplit
from uuid import UUID

from .client import ReviewError

SCHEMA = 1
DEFAULT_POLICY = Path(__file__).resolve().parents[2] / 'config/taxonomy.json'
ROLES = {'visual_reference': 'references', 'knowledge': 'knowledge', 'needs_review': 'review'}


def now():
    return datetime.now(timezone.utc).isoformat()


def digest(value):
    return hashlib.sha256(
        json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(',', ':')).encode()
    ).hexdigest()


def read_json(path):
    try:
        return json.loads(Path(path).read_text())
    except (OSError, ValueError):
        raise ReviewError('Cannot read valid JSON artifact: %s' % path) from None


def write_json(path, value):
    """Atomic durable replacement, mode 0600 for private local artifacts."""
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_name(path.name + '.tmp')
    fd = os.open(temporary, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    try:
        with os.fdopen(fd, 'w') as stream:
            json.dump(value, stream, ensure_ascii=False, indent=2)
            stream.write('\n')
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(temporary, path)
        directory = os.open(path.parent, os.O_RDONLY)
        try:
            os.fsync(directory)
        finally:
            os.close(directory)
    finally:
        if temporary.exists():
            temporary.unlink()


def load_policy(path=DEFAULT_POLICY):
    data = read_json(path)
    required = {'groups', 'definitions', 'exclusive_groups', 'implications', 'collections', 'review_tag'}
    if not isinstance(data, dict) or not required <= data.keys():
        raise ReviewError('Invalid taxonomy policy.')
    collections = data['collections']
    if (
        not isinstance(collections, dict)
        or set(collections) != {'inbox', *ROLES.values()}
        or not strings(list(collections.values()))
        or len(set(collections.values())) != 4
    ):
        raise ReviewError('Each collection must have a distinct name.')
    groups = data['groups']
    if not isinstance(groups, dict) or not all(strings(group) for group in groups.values()):
        raise ReviewError('Expected non-empty tag groups.')
    tags = [t for group in groups.values() for t in group]
    vocab = set(tags)
    if (
        len(tags) != len(vocab)
        or set(data['definitions']) != vocab
        or data['review_tag'] not in vocab
        or not set(data['exclusive_groups']) <= set(groups)
        or any(t not in vocab or not set(rest) <= vocab for t, rest in data['implications'].items())
    ):
        raise ReviewError('Inconsistent tags, groups or implications in the taxonomy.')
    if 'views' in data:
        views = data['views']
        if (
            not isinstance(views, dict)
            or not strings(list(views))
            or not strings(list(views.values()))
            or not set(views.values()) <= vocab
            or len(set(views.values())) != len(views)
        ):
            raise ReviewError('Each smart folder needs a distinct, known tag.')
    return {
        'path': str(Path(path).resolve()),
        'sha256': digest(data),
        'version': data.get('version'),
        'data': data,
    }


def identity(info):
    if not isinstance(info, dict) or not info.get('path') or not info.get('name'):
        raise ReviewError('Atlas did not identify the open library.')
    return {key: info[key] for key in ('name', 'path')}


def memberships(item):
    collections = item.get('collections')
    if not isinstance(collections, list) or any(
        not isinstance(c, dict) or not c.get('id') or not c.get('name') for c in collections
    ):
        raise ReviewError('get_item lacks complete collection memberships.')
    ids = [c['id'] for c in collections]
    if len(ids) != len(set(ids)):
        raise ReviewError('Duplicate collection membership.')
    return {c['id']: c['name'] for c in collections}


def normalized(item):
    value = copy.deepcopy(item)
    value['tags'] = sorted(value.get('tags', []))
    value['collections'] = sorted(value.get('collections', []), key=lambda c: c['id'])
    return value


def protected(item):
    return {key: value for key, value in item.items() if key not in {'tags', 'collections'}}


def paged(client, collection=None):
    result, offset, total = [], 0, None
    while True:
        args = {'verbose': True, 'limit': 200, 'offset': offset, 'sort': 'date_added', 'order': 'asc'}
        if collection is not None:
            args['collection'] = collection
        page = client.call('search_items', args)
        rows = page.get('items')
        found = page.get('total_matches')
        if not isinstance(rows, list) or not isinstance(found, int) or found < 0:
            raise ReviewError('Invalid search_items page.')
        if total is None:
            total = found
        elif total != found:
            raise ReviewError('Search changed while paging; take a fresh snapshot.')
        result.extend(rows)
        offset += len(rows)
        if offset >= total:
            break
        if not rows:
            raise ReviewError('Incomplete search page.')
    ids = [row.get('id') for row in result]
    if len(result) != total or None in ids or len(ids) != len(set(ids)):
        raise ReviewError('Search returned duplicate or incomplete IDs; retry.')
    return result


def collection_map(inventory, policy):
    rows = inventory.get('collections', [])
    output = {}
    for role, name in policy['data']['collections'].items():
        matches = [r for r in rows if r.get('name') == name]
        if len(matches) != 1:
            raise ReviewError('Expected exactly one Atlas collection named %s.' % name)
        key = matches[0].get('id')
        if not isinstance(key, str) or not key or key in output.values():
            raise ReviewError('Each Atlas collection needs its own ID.')
        output[role] = key
    return output


def snapshot(client, policy, scope='inbox', *, expected_library=None):
    if scope not in {'inbox', 'all'}:
        raise ReviewError('Snapshot scope must be inbox or all.')
    info = client.call('library_info')
    library = identity(info)
    if expected_library is not None and library != expected_library:
        raise ReviewError('Open library changed before snapshot.')
    inventory = {name: client.call('list_' + name) for name in ('tags', 'collections', 'smart_folders')}
    boards = collection_map(inventory['collections'], policy)
    listed = paged(client, boards['inbox'] if scope == 'inbox' else None)
    ids = sorted(row['id'] for row in listed)
    items = []
    for item_id in ids:
        item = client.call('get_item', {'item_id': item_id})
        if item.get('id') != item_id:
            raise ReviewError('get_item returned an unexpected ID.')
        member = memberships(item)
        if scope == 'inbox' and boards['inbox'] not in member:
            raise ReviewError('Inbox changed while snapshotting; retry.')
        items.append(
            {
                'id': item_id,
                'native': item,
                'visual_path': item.get('thumbnail_path') or item.get('preview_path'),
            }
        )
    if identity(client.call('library_info')) != library:
        raise ReviewError('Open library changed during snapshot.')
    return {
        'schema_version': SCHEMA,
        'created_at': now(),
        'scope': scope,
        'library_identity': library,
        'library_info': info,
        'policy': {k: v for k, v in policy.items() if k != 'data'},
        'inventory': inventory,
        'ids': ids,
        'items': items,
    }


def draft(snap):
    return {
        'schema_version': SCHEMA,
        'snapshot_sha256': digest(snap),
        'policy_sha256': snap['policy']['sha256'],
        'library_identity': snap['library_identity'],
        'items': [
            {
                'id': row['id'],
                'reviewed': False,
                'final_tags': [],
                'roles': {role: False for role in ROLES},
                'reason_pl': '',
                'evidence': {
                    'paths': [],
                    'observations': [],
                    'production_source': {'url': '', 'checked_at': ''},
                },
            }
            for row in snap['items']
        ],
    }


def tag_errors(tags, policy):
    data = policy['data']
    if not isinstance(tags, list) or any(not isinstance(t, str) for t in tags):
        return ['tags must be a list of strings']
    errors = []
    chosen = set(tags)
    vocabulary = {t for group in data['groups'].values() for t in group}
    if not tags:
        errors.append('final_tags must not be empty')
    if len(tags) != len(chosen):
        errors.append('duplicate tags')
    if chosen - vocabulary:
        errors.append('unknown tags: ' + ', '.join(sorted(chosen - vocabulary)))
    for group in data['exclusive_groups']:
        if len(chosen & set(data['groups'][group])) > 1:
            errors.append('multiple tags in exclusive group: ' + group)
    for tag, implied in data['implications'].items():
        if tag in chosen and not set(implied) <= chosen:
            errors.append(tag + ' requires ' + ', '.join(implied))
    if (
        'max_patterns' in data
        and len(chosen & set(data['groups'].get('Patterns', []))) > data['max_patterns']
    ):
        errors.append('too many UX patterns')
    return errors


def strings(value):
    return (
        isinstance(value, list)
        and bool(value)
        and all(isinstance(s, str) and bool(s.strip()) for s in value)
    )


def evidence_errors(evidence, roles):
    if not isinstance(evidence, dict) or not strings(evidence.get('observations')):
        return ['evidence requires nonempty observations']
    paths = evidence.get('paths')
    unavailable = evidence.get('unavailable_reason')
    if (
        paths == []
        and isinstance(roles, dict)
        and roles.get('needs_review') is True
        and isinstance(unavailable, str)
        and unavailable.strip()
    ):
        return []
    if not strings(paths):
        return [
            'evidence requires existing local files; empty paths allowed only for needs_review with unavailable_reason'
        ]
    try:
        if not all(Path(path).is_file() for path in paths):
            return ['evidence paths must all identify existing local files']
    except (OSError, ValueError):
        return ['evidence paths must all identify existing local files']
    return []


def source_valid(evidence):
    if not isinstance(evidence, dict):
        return False
    source = evidence.get('production_source', {})
    if not isinstance(source, dict):
        return False
    try:
        url = urlsplit(source.get('url', ''))
        checked = date.fromisoformat(source.get('checked_at', ''))
        return (
            url.scheme in {'http', 'https'}
            and bool(url.hostname)
            and not url.username
            and checked <= date.today()
        )
    except (ValueError, TypeError):
        return False


def validate(snap, plan, policy, *, preserve_for_review=False):
    """Structural evidence checks only: never claims a visual observation is true."""
    errors = []
    if not isinstance(snap, dict) or not isinstance(plan, dict):
        return ['snapshot and plan must be JSON objects']
    if snap.get('schema_version') != SCHEMA or plan.get('schema_version') != SCHEMA:
        errors.append('unsupported artifact schema_version')
    if snap.get('scope') != 'inbox':
        errors.append('apply/check accepts only a frozen Inbox snapshot')
    if plan.get('snapshot_sha256') != digest(snap):
        errors.append('snapshot hash mismatch')
    if (
        snap.get('policy', {}).get('sha256') != policy['sha256']
        or plan.get('policy_sha256') != policy['sha256']
    ):
        errors.append('taxonomy policy hash mismatch')
    if plan.get('library_identity') != snap.get('library_identity'):
        errors.append('library identity mismatch')
    rows = plan.get('items', [])
    originals = snap.get('items', [])
    if not isinstance(rows, list) or any(not isinstance(r, dict) for r in rows):
        return errors + ['invalid plan items']
    if not isinstance(originals, list) or any(not isinstance(r, dict) for r in originals):
        return errors + ['invalid snapshot items']
    ids = [r.get('id') for r in rows]
    frozen = snap.get('ids', [])
    original_ids = [r.get('id') for r in originals]
    try:
        for item_id in frozen:
            UUID(item_id)
        if (
            len(set(frozen)) != len(frozen)
            or set(original_ids) != set(frozen)
            or len(original_ids) != len(frozen)
        ):
            errors.append('invalid snapshot ID coverage')
        if len(set(ids)) != len(ids) or set(ids) != set(frozen):
            errors.append('plan must cover each frozen ID exactly once; no foreign IDs')
    except (ValueError, TypeError, AttributeError):
        return errors + ['invalid UUID or ID coverage']
    baseline = {r['id']: r.get('native', {}) for r in originals}
    try:
        boards = collection_map(snap['inventory']['collections'], policy)
    except (KeyError, ReviewError):
        return errors + ['snapshot lacks the required collection identities']
    for original in originals:
        item = original.get('native', {})
        if item.get('id') != original.get('id'):
            errors.append('snapshot native ID mismatch')
        try:
            if boards['inbox'] not in memberships(item):
                errors.append('snapshot item was not in Inbox')
        except ReviewError as error:
            errors.append(str(error))
    allowed = {'id', 'reviewed', 'final_tags', 'roles', 'reason_pl', 'evidence'}
    for row in rows:
        label = str(row.get('id')) + ': '
        local = []
        if set(row) - allowed:
            local.append('unknown plan fields; metadata cannot be edited')
        if row.get('reviewed') is not True:
            local.append('explicit reviewed=true is required')
        tags = row.get('final_tags')
        roles = row.get('roles')
        # A manual Inbox run may quarantine an already inconsistent user tag set.
        # The sole permitted tag change is adding the policy review tag. Validation stays
        # strict by default for all other filing destinations.
        existing = baseline.get(row.get('id'), {}).get('tags', [])
        if isinstance(tags, list) and any(t not in tags for t in existing):
            local.append('existing tags cannot be removed')
        quarantine = (
            preserve_for_review
            and isinstance(tags, list)
            and all(isinstance(t, str) for t in tags)
            and sorted(tags) == sorted(set(existing) | {policy['data']['review_tag']})
            and roles
            == {'visual_reference': False, 'knowledge': 'tutorial' in existing, 'needs_review': True}
        )
        if not quarantine:
            local += tag_errors(tags, policy)
        if (
            not isinstance(roles, dict)
            or set(roles) != set(ROLES)
            or any(type(v) is not bool for v in roles.values())
        ):
            local.append('roles must contain all three explicit booleans')
        else:
            if not any(roles.values()):
                local.append('at least one filing role is required')
            if isinstance(tags, list) and roles['needs_review'] != (policy['data']['review_tag'] in tags):
                local.append('needs_review and review tag must agree')
            if isinstance(tags, list) and 'tutorial' in tags and not roles['knowledge']:
                local.append('tutorial requires knowledge filing role')
            if not roles['needs_review'] and any(
                c.get('id') == boards['review']
                for c in baseline.get(row.get('id'), {}).get('collections', [])
            ):
                local.append(
                    'existing review membership must be preserved; keep needs_review or resolve separately'
                )
        if not isinstance(row.get('reason_pl'), str) or not row['reason_pl'].strip():
            local.append('reason_pl is required')
        evidence = row.get('evidence')
        local += evidence_errors(evidence, roles)
        if (
            isinstance(tags, list)
            and 'production' in tags
            and 'production' not in baseline.get(row.get('id'), {}).get('tags', [])
            and not source_valid(evidence)
        ):
            local.append('new production requires production_source.url and checked_at YYYY-MM-DD')
        errors.extend(label + error for error in local)
    return errors


def require_valid(snap, plan, policy, *, preserve_for_review=False):
    errors = validate(snap, plan, policy, preserve_for_review=preserve_for_review)
    if errors:
        raise ReviewError('Plan rejected:\n' + '\n'.join(errors))


def require_library(client, snap):
    info = client.call('library_info')
    if identity(info) != snap['library_identity']:
        raise ReviewError('Wrong open Atlas library; no further writes.')
    if info.get('read_only'):
        raise ReviewError('Open Atlas library is read-only.')


def live_item(client, item_id):
    item = client.call('get_item', {'item_id': item_id})
    if item.get('id') != item_id:
        raise ReviewError('Unexpected get_item ID.')
    memberships(item)
    return item


def check(client, policy, snap, plan, *, preserve_for_review=False):
    errors = validate(snap, plan, policy, preserve_for_review=preserve_for_review)
    live_checked = False
    if not errors:
        try:
            require_library(client, snap)
            boards = collection_map(snap['inventory']['collections'], policy)
            if collection_map(client.call('list_collections'), policy) != boards:
                raise ReviewError('Required collection identity changed.')
            for row in snap['items']:
                if normalized(live_item(client, row['id'])) != normalized(row['native']):
                    errors.append('Frozen item changed since snapshot: ' + row['id'])
            require_library(client, snap)
            live_checked = True
        except ReviewError as error:
            errors.append(str(error))
    return {
        'valid': not errors,
        'errors': errors,
        'snapshot_sha256': digest(snap),
        'plan_sha256': digest(plan),
        'policy_sha256': policy['sha256'],
        'checked_batch_count': len(snap.get('ids', [])),
        'live_drift_checked': live_checked,
        'limits': 'Checks structure and live drift, not the truth of visual/source observations.',
    }


def target_collections(row, boards):
    return {boards[board] for role, board in ROLES.items() if row['roles'][role]}


def expected_states(before, tool, args, boards, names):
    after = copy.deepcopy(before)
    if tool == 'add_tags':
        after['tags'] = sorted(set(before.get('tags', [])) | set(args['tags']))
    elif tool == 'add_to_collection':
        member = memberships(before)
        member[args['collection']] = names[args['collection']]
        after['collections'] = [{'id': key, 'name': name} for key, name in member.items()]
        auto = copy.deepcopy(after)
        auto['collections'] = [c for c in auto['collections'] if c['id'] != boards['inbox']]
        return [after, auto]
    elif tool == 'remove_from_collection':
        after['collections'] = [c for c in before['collections'] if c['id'] != args['collection']]
    return [after]


def reconcile_pending(client, state, path, save=write_json):
    pending = state.get('pending')
    if pending is None:
        return
    actual = live_item(client, pending['id'])
    before = state['states'][pending['id']]
    alternatives = pending['expected_after']
    if any(normalized(actual) == normalized(expected) for expected in alternatives):
        state['states'][pending['id']] = actual
        state['events'].append(
            {
                'sequence': len(state['events']) + 1,
                'at': now(),
                'id': pending['id'],
                'tool': pending['tool'],
                'arguments': pending['arguments'],
                'before': before,
                'after': actual,
            }
        )
    elif normalized(actual) != normalized(before):
        raise ReviewError('Frozen item drift during pending operation: ' + pending['id'])
    # If still at before, the interrupted operation is safe to retry from fresh readback.
    state['pending'] = None
    save(path, state)


def apply(client, policy, snap, plan, receipts, *, preserve_for_review=False, journal=None, progress=None):
    require_valid(snap, plan, policy, preserve_for_review=preserve_for_review)
    receipts = Path(receipts)
    receipts.mkdir(parents=True, exist_ok=True)
    # A second apply process must never race the intent journal. Advisory lock is local only.
    import fcntl

    with (receipts / 'apply.lock').open('a') as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise ReviewError('Another apply is using this receipts directory.') from None
        return _apply(client, policy, snap, plan, receipts, journal, progress)


def _apply(client, policy, snap, plan, receipts, journal=None, progress=None):
    state_path = receipts / 'checkpoint.json'
    load = journal.load if journal else read_json
    save = journal.save if journal else write_json
    binding = {
        'snapshot_sha256': digest(snap),
        'plan_sha256': digest(plan),
        'policy_sha256': policy['sha256'],
        'library_identity': snap['library_identity'],
    }
    require_library(client, snap)
    boards = collection_map(snap['inventory']['collections'], policy)
    live_boards = collection_map(client.call('list_collections'), policy)
    if live_boards != boards:
        raise ReviewError('Required collection identity changed; no writes.')
    names = {c['id']: c['name'] for c in snap['inventory']['collections']['collections']}
    baseline = {row['id']: row['native'] for row in snap['items']}
    if state_path.exists():
        state = load(state_path)
        if state.get('binding') != binding:
            raise ReviewError('Checkpoint belongs to another exact snapshot/plan/policy.')
        if set(state.get('states', {})) != set(snap['ids']):
            raise ReviewError('Checkpoint ID bounds mismatch.')
    else:
        state = {
            'schema_version': SCHEMA,
            'binding': binding,
            'states': copy.deepcopy(baseline),
            'pending': None,
            'events': [],
        }
    # Validate every frozen item before the first possible write, even after a partial run.
    for item_id in snap['ids']:
        actual = live_item(client, item_id)
        pending = state.get('pending')
        expected = [state['states'][item_id]]
        if pending and pending['id'] == item_id:
            expected += pending['expected_after']
        if not any(normalized(actual) == normalized(value) for value in expected):
            raise ReviewError('Frozen item changed since snapshot/checkpoint: ' + item_id)
        if protected(actual) != protected(baseline[item_id]):
            raise ReviewError('Protected metadata changed: ' + item_id)
    if not state_path.exists():
        save(state_path, state)
    reconcile_pending(client, state, state_path, save)

    def operation(item_id, tool, args):
        require_library(client, snap)
        before = live_item(client, item_id)
        if normalized(before) != normalized(state['states'][item_id]):
            raise ReviewError('Frozen item changed immediately before operation: ' + item_id)
        state['pending'] = {
            'id': item_id,
            'tool': tool,
            'arguments': args,
            'expected_after': expected_states(before, tool, args, boards, names),
        }
        save(state_path, state)
        client.call(tool, args)
        reconcile_pending(client, state, state_path, save)
        if normalized(state['states'][item_id]) == normalized(before):
            raise ReviewError('Atlas operation did not reach its intended state: ' + item_id)
        if not journal:
            write_json(
                receipts / 'receipts.json',
                {'schema_version': SCHEMA, 'binding': binding, 'events': state['events']},
            )

    for index, row in enumerate(plan['items'], 1):
        if progress:
            progress(index, len(plan['items']))
        item_id = row['id']
        current = state['states'][item_id]
        add = sorted(set(row['final_tags']) - set(current.get('tags', [])))
        if add:
            operation(item_id, 'add_tags', {'item_ids': [item_id], 'tags': add})
        target = target_collections(row, boards)
        for board in sorted(target):
            if board not in memberships(state['states'][item_id]):
                operation(
                    item_id,
                    'add_to_collection',
                    {'item_ids': [item_id], 'collection': board, 'move': False},
                )
        # Atlas normally clears Inbox itself. Fallback only after targets exist in a fresh read.
        current = live_item(client, item_id)
        member = memberships(current)
        if normalized(current) != normalized(state['states'][item_id]):
            raise ReviewError('Item drift before Inbox guard: ' + item_id)
        if boards['inbox'] in member:
            if not target or not target <= set(member):
                raise ReviewError('Refusing Inbox removal before target filing.')
            operation(
                item_id, 'remove_from_collection', {'item_ids': [item_id], 'collection': boards['inbox']}
            )
    require_library(client, snap)
    readback = []
    for row in plan['items']:
        item_id = row['id']
        actual = live_item(client, item_id)
        member = memberships(actual)
        old = set(memberships(baseline[item_id])) - {boards['inbox']}
        wanted = old | target_collections(row, boards)
        if (
            protected(actual) != protected(baseline[item_id])
            or set(actual.get('tags', [])) != set(row['final_tags'])
            or set(member) != wanted
            or normalized(actual) != normalized(state['states'][item_id])
        ):
            raise ReviewError('Final readback failed: ' + item_id)
        readback.append(actual)
    inbox_ids = sorted(row['id'] for row in paged(client, boards['inbox']))
    report = {
        'schema_version': SCHEMA,
        'completed_at': now(),
        'binding': binding,
        'completed_batch_count': len(readback),
        'batch_ids': snap['ids'],
        'remaining_batch_inbox_ids': sorted(set(inbox_ids) & set(snap['ids'])),
        'new_inbox_ids': sorted(set(inbox_ids) - set(snap['ids'])),
        'remaining_inbox_count': len(inbox_ids),
        'metadata_preserved': True,
        'readback': readback,
        'receipts': str(receipts / 'receipts.json'),
        'rollback': {
            'automatic': False,
            'items': [
                {
                    'id': item_id,
                    'original_tags': baseline[item_id].get('tags', []),
                    'original_collections': baseline[item_id]['collections'],
                    'added_collection_ids': sorted(
                        set(memberships(state['states'][item_id])) - set(memberships(baseline[item_id]))
                    ),
                }
                for item_id in snap['ids']
            ],
            'note': 'Restore tags and remove only added boards after inspecting current state. Inbox restore needs attention: Atlas auto-filing may clear it; never remove original boards or Likes.',
        },
    }
    write_json(
        receipts / 'receipts.json',
        {'schema_version': SCHEMA, 'binding': binding, 'events': state['events']},
    )
    write_json(receipts / 'report.json', report)
    if journal:
        journal.finish(state_path, state)
    return report


def audit(client, policy, scope='all'):
    snap = snapshot(client, policy, scope)
    data = policy['data']
    violations = []
    warnings = []
    inventory = snap['inventory']['tags']
    vocabulary = {tag: group for group, tags in data['groups'].items() for tag in tags}
    actual = {row['tag']: row for row in inventory.get('tags', [])}
    for tag, row in actual.items():
        if tag not in vocabulary:
            violations.append({'rule': 'unknown_vocabulary', 'tag': tag})
        elif row.get('folder') != vocabulary[tag]:
            violations.append(
                {'rule': 'tag_folder', 'tag': tag, 'expected': vocabulary[tag], 'actual': row.get('folder')}
            )
    for tag in vocabulary.keys() - actual.keys():
        violations.append({'rule': 'missing_vocabulary', 'tag': tag})
    folder_names = {f.get('name') for f in inventory.get('tag_folders', [])}
    for group in set(data['groups']) - folder_names:
        violations.append({'rule': 'missing_tag_folder', 'folder': group})
    for group in folder_names - set(data['groups']):
        violations.append({'rule': 'unknown_tag_folder', 'folder': group})
    boards = collection_map(snap['inventory']['collections'], policy)
    counts = {
        'items': len(snap['items']),
        'tags': len(actual),
        'tag_folders': len(folder_names),
        'by_kind': {},
        'review_tag': 0,
        'review_collection': 0,
        'untagged': 0,
        'untagged_inbox': 0,
        'untagged_outside_inbox': 0,
    }
    for row in snap['items']:
        item = row['native']
        in_inbox = boards['inbox'] in memberships(item)
        if not item.get('tags') and in_inbox:
            warnings.append(
                {'id': row['id'], 'rule': 'untagged_inbox', 'detail': 'Pending review in Inbox.'}
            )
            counts['untagged_inbox'] += 1
        else:
            for error in tag_errors(item.get('tags', []), policy):
                violations.append({'id': row['id'], 'rule': 'tags', 'detail': error})
            if not item.get('tags'):
                counts['untagged_outside_inbox'] += 1
        tagged = data['review_tag'] in item.get('tags', [])
        filed = boards['review'] in memberships(item)
        counts['review_tag'] += int(tagged)
        counts['review_collection'] += int(filed)
        counts['untagged'] += int(not item.get('tags'))
        kind = item.get('kind', 'unknown')
        counts['by_kind'][kind] = counts['by_kind'].get(kind, 0) + 1
        if tagged != filed:
            violations.append(
                {'id': row['id'], 'rule': 'review_tag_collection', 'tag': tagged, 'collection': filed}
            )
        if 'tutorial' in item.get('tags', []) and boards['knowledge'] not in memberships(item):
            violations.append({'id': row['id'], 'rule': 'tutorial_knowledge_collection'})
    return {
        'schema_version': SCHEMA,
        'created_at': now(),
        'scope': scope,
        'library_identity': snap['library_identity'],
        'policy': snap['policy'],
        'inventory': snap['inventory'],
        'counts': counts,
        'violations': violations,
        'warnings': warnings,
        'structural_pass': not violations,
        'limits': [
            'Read-only structural audit. Does not prove visual truth, source status, current UI, or complete video coverage.',
            'Trash excluded; counts reflect this read, not a fixed expected library size.',
        ],
    }
