"""Make a closed plan before the first Atlas write. Each link keeps its own identity."""

import shutil
from collections import Counter
from pathlib import Path
from urllib.parse import urlsplit

from atlas_inbox.review.core import (
    ROLES,
    ReviewError,
    draft,
    live_item,
    memberships,
    tag_errors,
    write_json,
)

from .classifier import LABELS, PLATFORMS, decide
from .media import VisualError, similar
from .sources import (
    MAX_IMAGE,
    POST_HOSTS,
    SOCIAL_HOSTS,
    Catalog,
    SourceError,
    belongs,
    content_type,
    resolve,
    sha,
    stage_asset,
    x_status,
)


def problem(reason):
    return {'paths': [], 'issue': reason, 'observations': [reason]}


def inspect(row, vision, folder, **options):
    try:
        if not Path(row.get('path') or '').is_file():
            raise VisualError('Brak dostępnego oryginału.')
        return vision.inspect(row, folder, **options)
    except VisualError as exc:
        return problem(str(exc))


def frozen_plan(snap, by_id):
    plan = draft(snap)
    for row in plan['items']:
        row.update(by_id[row['id']])
    return plan


def linked_evidence(decisions, issue, knowledge, paths, observations):
    ref = any(r['roles']['visual_reference'] for r in decisions)
    learn = knowledge or any(r['roles']['knowledge'] for r in decisions)
    if any(r['roles']['needs_review'] for r in decisions):
        issue = issue or 'Co najmniej jeden załącznik wymaga sprawdzenia.'
    counts = Counter(t for r in decisions for t in r['final_tags'] if t in LABELS)
    platforms = set(counts) & PLATFORMS
    if len(platforms) > 1:
        for t in platforms:
            del counts[t]
    chosen = [tag for tag, _ in counts.most_common(6)]
    for decision in decisions:
        paths.extend(decision['evidence']['paths'])
    return {
        'paths': list(dict.fromkeys(paths)),
        'observations': observations,
        'issue': issue,
        'linked_tags': chosen,
        'knowledge': learn,
        'linked_reference': ref,
    }


def existing_decision(native, boards):
    members = memberships(native)
    evidence = next(
        (p for p in (native.get('thumbnail_path'), native.get('path')) if p and Path(p).is_file()), None
    )
    if (
        not evidence
        or not Path(native.get('path') or '').is_file()
        or not native.get('original_available', True)
    ):
        raise SourceError('Kopia istnieje, ale nie można otworzyć jej oryginału.')
    return {
        'roles': {role: boards[board] in members for role, board in ROLES.items()},
        'final_tags': native.get('tags', []),
        'evidence': {'paths': [evidence], 'observations': ['Plik jest już w bibliotece.']},
    }


def possible_copies(row, asset):
    if row.get('kind') != asset.kind or not row.get('source_url'):
        return False
    url = asset.fields['source_url']
    return url == row['source_url'] or bool(x_status(url) and x_status(url) == x_status(row['source_url']))


class Planner:
    def __init__(self, client, policy, boards, vision, net, directory, inventory, progress):
        self.client, self.policy, self.boards = client, policy, boards
        self.vision, self.net, self.folder = vision, net, directory
        self.progress = progress
        self.inventory = inventory
        self.catalog = Catalog(inventory)
        self.by_id, self.assets, self.by_key, self.by_hash = {}, [], {}, {}
        self.signatures, self.external = {}, {}
        self.duplicates = 0

    def prepare(self, snap):
        self.thumbnails = (Path(snap['library_identity']['path']) / 'thumbnails').resolve()
        rows = [r['native'] for r in snap['items']]
        # A link and its pasted original may arrive together, in either order.
        for n, row in enumerate(sorted(rows, key=lambda r: r['kind'] == 'link'), 1):
            self.progress('Sprawdzam materiały', n, len(rows))
            if row['kind'] == 'link':
                ev = self.link(row)
            elif row['kind'] in ('image', 'gif', 'video'):
                ev = inspect(row, self.vision, self.folder / 'frames' / row['id'])
                self.signatures[row['id']] = ev
            else:
                ev = problem('Materiał bez obrazu. Sprawdź treść w Atlasie.')
            self.by_id[row['id']] = decide(row, ev, self.policy, self.boards)
        return {
            'base': snap,
            'decisions': self.by_id,
            'assets': self.assets,
            'duplicates': self.duplicates,
            'reused': self.external,
        }

    def reuse(self, row):
        if row['id'] in self.by_id:
            result = self.by_id[row['id']]
        else:
            native = live_item(self.client, row['id'])
            if row.get('content_hash') and native.get('content_hash') != row.get('content_hash'):
                raise ReviewError('Existing file changed while checking a duplicate.')
            result = existing_decision(native, self.boards)
            self.external[native['id']] = native
        self.duplicates += 1
        return result

    def link(self, card):
        decisions, paths, notes = [], [], []
        issue, knowledge = '', False
        # Card evidence is read locally even when the network is unavailable.
        preview = Path(card.get('preview_path') or '')
        if preview.is_file():
            try:
                meta, _ = self.vision.one(preview)
                paths.append(str(preview))
                notes.append('Odczytano podgląd karty %d × %d.' % (meta['width'], meta['height']))
            except VisualError:
                pass
        try:
            outcome = resolve(card, self.net)
            knowledge, issue = outcome.knowledge, outcome.issue
            if knowledge:
                # A verified long lecture is useful as a link. A text source is not a fake thumbnail.
                proof = self.folder / 'sources' / (card['id'] + '.json')
                write_json(proof, {'id': card['id'], 'url': card['url'], 'description': outcome.text})
                paths.append(str(proof))
                notes.append('Zachowano źródło do nauki bez pobierania pełnego filmu.')
            for asset in outcome.assets:
                try:
                    decision = self.media(card, asset)
                    decisions.append(decision)
                except (SourceError, VisualError) as exc:
                    issue = str(exc)
            if outcome.assets:
                notes.append('Powiązane pliki %d z %d.' % (len(decisions), len(outcome.assets)))
        except SourceError as exc:
            issue = str(exc)
        if issue:
            notes.append(issue)
        return linked_evidence(decisions, issue, knowledge, paths, notes)

    def media(self, card, asset):
        if asset.key in self.by_key:
            self.duplicates += 1
            return self.by_key[asset.key]
        previous = self.catalog.find(asset)
        if previous:
            return self.reuse(previous)
        if shutil.disk_usage(self.folder).free < 512 * 1024**2:
            raise SourceError('Brakuje miejsca na pobranie materiału.')
        using_cached = False
        try:
            path = stage_asset(asset, self.net, self.folder / 'staging')
        except SourceError:
            # Only a well-identified, public web image can use its existing local cover.
            # Never mistake a film poster, private post, avatar or unrelated file for the asset.
            preview = Path(card.get('preview_path') or '')
            host = urlsplit(card['url']).hostname or ''
            if (
                not asset.generic
                or asset.kind != 'image'
                or host in POST_HOSTS
                or belongs(host, SOCIAL_HOSTS)
                or not preview.is_file()
                or preview.resolve().parent != self.thumbnails
                or preview.stem != card['id']
                or preview.is_symlink()
                or preview.stat().st_size > MAX_IMAGE
            ):
                raise
            kind, ext = content_type(preview)
            if kind != 'image':
                raise
            path = self.folder / 'staging' / asset.filename(ext)
            shutil.copyfile(preview, path)
            using_cached = True
        digest = sha(path)
        if digest in self.catalog.hashes:
            path.unlink()
            return self.reuse(self.catalog.hashes[digest])
        if digest in self.by_hash:
            self.duplicates += 1
            path.unlink()
            return self.by_hash[digest]
        kind, _ = content_type(path)
        native = dict(kind=kind, path=str(path), name=path.name, tags=[], collections=[], **asset.fields)
        ev = inspect(
            native, self.vision, self.folder / 'frames' / asset.marker, imported=True, generic=asset.generic
        )
        if using_cached:
            ev['observations'].append(
                'Użyto podglądu strony zapisanego w Atlasie. Pełny obraz był niedostępny.'
            )
        if not ev.get('paths'):
            path.unlink()
            raise SourceError(ev['issue'])
        # Compare small decoded frames when same-source files have been renamed or recompressed.
        candidates = [r for r in self.inventory if possible_copies(r, asset)]
        if len(candidates) > 16:
            raise SourceError('Wiele podobnych materiałów. Sprawdź kopie.')
        for r in candidates:
            if r['id'] not in self.signatures:
                self.signatures[r['id']] = inspect(r, self.vision, self.folder / 'matches' / r['id'])
            check = self.signatures[r['id']]
            if not check.get('paths'):
                raise SourceError('Nie można wykluczyć istniejącej kopii.')
            if similar(ev.get('signatures', []), check.get('signatures', [])):
                if abs(ev.get('duration', 0) - check.get('duration', 0)) <= 0.5:
                    path.unlink()
                    return self.reuse(r)
                raise SourceError('Podobne kadry, ale inna długość filmu.')
        decision = decide(native, ev, self.policy, self.boards)
        if asset.generic and decision['roles']['needs_review']:
            path.unlink()
            raise SourceError('Niepewna okładka strony. Sprawdź link.')
        if tag_errors(decision['final_tags'], self.policy):
            raise ReviewError('Invalid proposal for a new file.')
        self.assets.append(
            {
                'key': asset.marker,
                'card_id': card['id'],
                'path': str(path),
                'kind': kind,
                'sha256': digest,
                'fields': asset.fields,
                'decision': decision,
            }
        )
        self.by_key[asset.key] = self.by_hash[digest] = decision
        return decision
