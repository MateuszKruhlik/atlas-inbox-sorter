"""An offline scene using the real sorter and an in-memory Atlas boundary."""

import copy
import json
from pathlib import Path
from tempfile import TemporaryDirectory
from urllib.parse import parse_qs, urlsplit

from atlas_inbox.engine import run, view_binding
from atlas_inbox.review.core import collection_map, identity, load_policy
from tests.fakes import A, ConfiguredAtlas, video

SOURCES = (
    ('222', 'How the cover opens'),
    ('777', 'The timing of the reveal'),
    ('888', 'How the stamps fan out'),
)


class OfflineSources:
    """Return invented post responses; never fetch a page or a video."""

    def read(self, url, limit, **kwargs):
        parts = urlsplit(url)
        post_id = parse_qs(parts.query).get('id', [None])[0]
        if (
            parts.hostname != 'cdn.syndication.twimg.com'
            or parts.path != '/tweet-result'
            or post_id not in {key for key, _ in SOURCES}
        ):
            raise AssertionError('This scene only reads its three invented posts.')
        body = json.dumps({'id_str': post_id, 'mediaDetails': [video()]}).encode()
        return body, url, 'application/json'


def simulate():
    """Run twice in disposable storage and return measured library outcomes."""
    with TemporaryDirectory(prefix='stamp-album-') as temporary:
        base = Path(temporary)
        # Plain text, deliberately not a playable video or a generated visual.
        placeholder = base / 'video-placeholder.txt'
        placeholder.write_text('Offline stand-in for an existing stamp album animation.\n')
        policy = load_policy()
        client = ConfiguredAtlas(policy)
        client.library.update(name='Offline example', path=str(base))
        existing = {
            'id': A,
            'kind': 'video',
            'name': 'bestExample.mp4',
            'path': str(placeholder),
            'original_available': True,
            'tags': ['motion'],
            'collections': [{'id': 'ref', 'name': policy['data']['collections']['references']}],
        }
        client.items = {A: copy.deepcopy(existing)}
        for index, (post_id, description) in enumerate(SOURCES, 2):
            key = f'00000000-0000-4000-8000-{index:012d}'
            client.items[key] = {
                'id': key,
                'kind': 'link',
                'name': 'Stamp album animation',
                'url': f'https://x.com/i/web/status/{post_id}',
                'link_description': description,
                'tags': [],
                'collections': [{'id': 'inbox', 'name': policy['data']['collections']['inbox']}],
            }
        boards = collection_map(client.call('list_collections'), policy)
        binding = {
            'library': identity(client.library),
            'policy': policy['sha256'],
            'boards': boards,
            'views': view_binding(client.call('list_smart_folders'), boards, policy),
        }
        # Existing classification is reused, so no visual inspection is needed.
        first = run(client, policy, binding, base / 'runs', None, OfflineSources())
        writes_before_repeat = len(client.writes)
        second = run(client, policy, binding, base / 'runs', None, OfflineSources())
        links = [row for row in client.items.values() if row['kind'] == 'link']
        motion_files = client.call('search_items', {'smart_folder': binding['views']['motion']})['items']
        return {
            'sources': [(row['url'], row['link_description']) for row in links],
            'matched_links': first['duplicates'],
            'motion_files': len(motion_files),
            'new_imports': first['imported'],
            'remaining_inbox': first['remaining'],
            'existing_file_unchanged': client.items[A] == existing,
            'repeat_status': second['status'],
            'repeat_library_writes': len(client.writes) - writes_before_repeat,
        }


def main():
    result = simulate()
    print('Offline simulation: a stamp album animation')
    print('Three invented links point to a video already in Motion.')
    print(f'Sources and descriptions kept: {len(result["sources"])}')
    for index, (_, description) in enumerate(result['sources'], 1):
        print(f'  {index}. {description}')
    print(f'Links matched to the existing video: {result["matched_links"]}')
    print(f'Files in Motion: {result["motion_files"]}')
    print(f'New imports: {result["new_imports"]}')
    print(f'Links left in Inbox: {result["remaining_inbox"]}')
    print(f'Second run: {result["repeat_library_writes"]} library writes.')
    print('No real Atlas library, network requests or playable media used.')


if __name__ == '__main__':
    main()
