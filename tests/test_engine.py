"""Exercise the real planner, journals and apply with an isolated, stateful Atlas boundary."""

import copy
import tempfile
import unittest
from pathlib import Path
from uuid import uuid4

from atlas_inbox.engine import Busy, run
from atlas_inbox.review.core import (
    ReviewError,
    collection_map,
    identity,
    load_policy,
    memberships,
    protected,
    read_json,
    write_json,
)
from atlas_inbox.sources import sha
from tests.fakes import A, B, FakeAtlas, native
from tests.test_decisions import policy
from tests.test_sources import CARD, Feed, photo


class Library(FakeAtlas):
    def __init__(self, base):
        super().__init__()
        self.base = base
        self.interrupt = None
        self.inject = False
        self.items[A]['path'] = str(base / 'own.jpg')
        Path(self.items[A]['path']).write_bytes(b'owner file')
        self.items[A]['content_hash'] = sha(self.items[A]['path'])
        self.items[A]['original_available'] = True

    def call(self, tool, arguments=None):
        args = arguments or {}
        if tool == 'import_files':
            self.writes.append((tool, copy.deepcopy(args)))
            p = Path(args['paths'][0])
            digest = sha(p)
            prior = next((r for r in self.items.values() if r.get('content_hash') == digest), None)
            if prior:
                return {'items': [], 'duplicates': [{'item_id': prior['id']}]}
            key = str(uuid4()).upper()
            original = self.base / (key + p.suffix)
            original.write_bytes(p.read_bytes())
            self.items[key] = dict(
                id=key,
                kind='image',
                collections=[{'id': 'inbox', 'name': 'Inbox'}],
                tags=[],
                path=str(original),
                name=p.name,
                content_hash=digest,
                original_available=True,
                bytes=original.stat().st_size,
            )
            v = {'items': [{'id': key, 'path': str(p)}], 'failed': [], 'duplicates': []}
        elif tool == 'set_metadata':
            self.writes.append((tool, copy.deepcopy(args)))
            self.items[args['item_id']].update({k: v for k, v in args.items() if k != 'item_id'})
            v = {'acknowledged': True}
        else:
            v = super().call(tool, arguments)
        if self.interrupt == tool:
            self.interrupt = None
            raise ReviewError('simulated dropped reply')
        if self.inject and tool == 'add_tags':
            self.inject = False
            self.items[B] = native(B)
        return v


class Camera:
    def inspect(self, row, work, **kwargs):
        return {
            'paths': [str(row['path'])],
            'observations': ['Projekt strony.'],
            'scores': {'references': 0.98, 'website': 0.89, 'ui': 0.9, 'layout': 0.87},
            'signatures': [],
            'changed': False,
            'text': '',
        }


class Media(Feed):
    def __init__(self):
        super().__init__(
            {
                'id_str': '222',
                'user': {'screen_name': 'example'},
                'mediaDetails': [photo('keyNumber001'), photo('keyNumber002')],
            }
        )

    def read(self, url, limit, **kwargs):
        if 'pbs.twimg.com/' in url:
            return b'\xff\xd8\xff' + url.split('?')[0].encode(), url, 'image/jpeg'
        return super().read(url, limit, **kwargs)


class Engine(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        base = Path(temp.name)
        self.directory = base / 'private'
        write_json(base / 'policy.json', policy()['data'])
        self.p = load_policy(base / 'policy.json')
        self.c = Library(base)
        self.binding = {
            'library': identity(self.c.library),
            'policy': self.p['sha256'],
            'boards': collection_map(self.c.call('list_collections'), self.p),
            'views': {},
        }
        self.camera, self.net = Camera(), Media()

    def start(self):
        return run(self.c, self.p, self.binding, self.directory, self.camera, self.net)

    def card(self):
        self.c.items[B] = dict(
            CARD, id=B, name='Wpis', tags=[], collections=[{'id': 'inbox', 'name': 'Inbox'}]
        )
        return self.c.items[B]

    def test_empty_inbox_needs_no_model_and_no_network(self):
        self.c.items.clear()
        self.camera = self.net = None
        self.assertEqual(self.start()['status'], 'empty')
        self.assertFalse(self.c.writes)

    def test_inbox_only_reentrant_no_manual_tag_or_metadata_removed(self):
        self.c.items[A]['tags'].append('concept')
        before = copy.deepcopy(self.c.items[A])
        result = self.start()
        self.assertEqual(result['remaining'], 0)
        self.assertEqual(result['incoming'], 1)
        self.assertEqual(set(memberships(self.c.items[A])), {'old', 'ref'})
        self.assertEqual(protected(self.c.items[A]), protected(before))
        self.assertTrue({'concept', 'ui', 'layout', 'website'} <= set(self.c.items[A]['tags']))
        count = len(self.c.writes)
        self.assertEqual(self.start()['status'], 'empty')
        self.assertEqual(count, len(self.c.writes))

    def test_double_launch_excludes_other_writer(self):
        import fcntl

        self.directory.mkdir()
        with (self.directory / 'run.lock').open('a') as lock:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            with self.assertRaises(Busy):
                self.start()
            self.assertFalse(self.c.writes)

    def test_legacy_and_conflicting_tags_are_reviewed_without_removing_anything(self):
        for tags in (['odd-tag', 'ui'], ['website', 'mobile-app', 'ui']):
            self.c.items[A].update(tags=tags[:], collections=[{'id': 'inbox', 'name': 'Inbox'}])
            self.assertEqual(self.start()['review'], 1)
            self.assertEqual(set(self.c.items[A]['tags']), set(tags + ['review']))
            self.assertEqual(set(memberships(self.c.items[A])), {'review'})

    def test_missing_original_is_not_accepted_as_evidence(self):
        Path(self.c.items[A]['path']).unlink()
        result = self.start()
        self.assertEqual((result['review'], result['remaining']), (1, 0))

    def test_refuses_wrong_library_or_board_before_any_mutation(self):
        self.c.library['path'] += '-different'
        with self.assertRaises(ReviewError):
            self.start()
        self.c.library.update(self.binding['library'])
        self.c.collections[0]['id'] += 'other'
        with self.assertRaises(ReviewError):
            self.start()
        self.assertFalse(self.c.writes)

    def test_later_upload_waits_until_the_next_click(self):
        self.c.inject = True
        self.assertEqual(self.start()['remaining'], 1)
        self.assertEqual(self.c.items[B], native(B))

    def test_only_missing_slide_is_imported_with_link_and_caption(self):
        card = copy.deepcopy(self.card())
        self.c.items[A].update(name='keyNumber001.jpg', source_url=CARD['url'])
        result = self.start()
        self.assertEqual((result['imported'], result['duplicates'], result['remaining']), (1, 1, 0))
        self.assertEqual(protected(self.c.items[B]), protected(card))
        (new,) = [r for k, r in self.c.items.items() if k not in (A, B)]
        self.assertEqual(new['context'], card['link_description'])
        self.assertEqual(new['source_url'], card['url'])
        self.assertEqual(new['author'], card['author'])
        self.assertEqual(new['content_hash'], sha(new['path']))
        self.assertEqual(set(memberships(new)), {'ref'})
        self.assertEqual(self.start()['status'], 'empty')

    def test_failure_after_side_effect_is_reconciled_without_repeating_it(self):
        self.card()
        for tool in ('import_files', 'set_metadata', 'add_tags', 'add_to_collection'):
            self.c.interrupt = tool
            with self.assertRaisesRegex(ReviewError, 'dropped reply'):
                self.start()
        result = self.start()
        self.assertEqual((result['imported'], result['remaining']), (2, 0))
        for tool in ('import_files', 'set_metadata'):
            self.assertEqual(sum(name == tool for name, _ in self.c.writes), 2)
        self.assertEqual(
            len({q['content_hash'] for q in self.c.items.values() if q.get('content_hash')}), 3
        )
        self.assertTrue(all('inbox' not in memberships(q) for q in self.c.items.values()))

    def test_private_or_unreadable_link_gets_review_and_its_text_survives(self):
        card = self.card()
        card['url'] = 'https://127.0.0.1/admin'
        before = copy.deepcopy(card)
        self.net = None
        result = self.start()
        self.assertEqual(result['review'], 1)
        self.assertEqual(protected(card), protected(before))
        self.assertEqual(set(memberships(card)), {'review'})

    def test_public_page_uses_real_cached_atlas_cover_when_image_expired(self):
        from atlas_inbox.sources import SourceError

        base = self.c.base
        self.c.library['path'] = self.binding['library']['path'] = str(base)
        preview = base / 'thumbnails' / (B + '.jpg')
        preview.parent.mkdir()
        preview.write_bytes(b'\xff\xd8\xffpreview')
        self.card().update(url='https://portfolio.example.org/', preview_path=str(preview))

        class MissingImage:
            def read(self, url, limit, **kwargs):
                if url.endswith('.jpg'):
                    raise SourceError('Brak pliku.')
                return b'<meta property="og:image" content="/work.jpg">', url, 'text/html'

        self.net = MissingImage()
        self.camera.one = lambda path: ({'width': 1000, 'height': 500}, [])
        report = self.start()
        self.assertEqual(report['imported'], 1)
        self.assertTrue(preview.is_file())
        self.assertEqual(self.c.items[B]['url'], 'https://portfolio.example.org/')

    def test_shortcut_keeps_last_readable_result_when_next_run_is_empty(self):
        result = self.start()
        report = self.directory / 'Ostatni wynik.txt'
        self.assertEqual(report.read_text(), Path(result['report']).read_text())
        previous = report.read_bytes()
        empty = self.start()
        self.assertEqual(empty['report'], str(report))
        self.assertEqual(previous, report.read_bytes())

    def test_untagged_existing_copy_does_not_block_the_batch(self):
        key = str(uuid4())
        item = copy.deepcopy(self.c.items[A])
        item.update(
            id=key,
            tags=[],
            thumbnail_path=item['path'],
            name='keyNumber001.jpg',
            source_url=CARD['url'],
            collections=[{'id': 'ref', 'name': 'Referencje'}],
        )
        self.c.items[key] = item
        self.card()
        self.net = Feed({'id_str': '222', 'mediaDetails': [photo('keyNumber001')]})
        result = self.start()
        self.assertEqual(result['remaining'], 0)
        self.assertEqual(result['review'], 1)
        self.assertEqual(self.c.items[key]['tags'], [])

    def test_interrupted_batch_uses_small_checkpoint_and_stops_on_receipt_corruption(self):
        for _ in range(25):
            k = str(uuid4())
            self.c.items[k] = dict(copy.deepcopy(self.c.items[A]), id=k)
        self.c.interrupt = 'add_to_collection'
        with self.assertRaises(ReviewError):
            self.start()
        (folder,) = list((self.directory / 'runs').glob('*/receipts'))
        checkpoint = folder / 'checkpoint.json'
        self.assertLess(checkpoint.stat().st_size, 8000)
        before = len(self.c.writes)
        event = folder / 'events' / '00000001.json'
        valid = read_json(event)
        write_json(event, {'sequence': 1})
        with self.assertRaises(ReviewError):
            self.start()
        self.assertEqual(len(self.c.writes), before)
        write_json(event, valid)
        self.assertEqual(self.start()['filed'], 26)
        state = read_json(checkpoint)
        self.assertEqual(len(state['events']), 52)
        self.assertEqual(state['events'], read_json(folder / 'receipts.json')['events'])
        self.assertIsNone(state['pending'])

    def test_partial_run_before_first_write_can_be_retried(self):
        self.c.fail_before_write = True
        with self.assertRaises(ReviewError):
            self.start()
        self.assertEqual(self.start()['remaining'], 0)
        self.assertEqual(sum(name == 'add_tags' for name, _ in self.c.writes), 1)

    def test_drift_after_interruption_stops_further_writes(self):
        self.c.interrupt = 'add_tags'
        with self.assertRaises(ReviewError):
            self.start()
        count = len(self.c.writes)
        self.c.items[A]['annotation'] = 'Manual edit'
        with self.assertRaises(ReviewError):
            self.start()
        self.assertEqual(len(self.c.writes), count)
        self.assertIn('inbox', memberships(self.c.items[A]))
