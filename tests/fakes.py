"""Synthetic Atlas records and responses shared by tests and the offline example."""

import copy

from atlas_inbox.review.client import ReviewError

A = '00000000-0000-4000-8000-000000000001'
B = '00000000-0000-4000-8000-000000000002'


def native(item_id=A):
    return {
        'id': item_id,
        'name': 'sample.png',
        'kind': 'image',
        'tags': ['ui'],
        'annotation': 'original note',
        'author': '@author',
        'source_url': 'https://example.org/source',
        'content_hash': 'a' * 64,
        'bytes': 123,
        'liked': True,
        'path': '/original.png',
        'thumbnail_path': '/thumbnail.jpg',
        'collections': [{'id': 'inbox', 'name': 'Inbox'}, {'id': 'old', 'name': 'Old'}],
    }


class FakeAtlas:
    """In-memory boundary for Atlas; implements actual flat get_item and automatic Inbox filing."""

    def __init__(self):
        self.items = {A: native()}
        self.library = {'name': 'Test library', 'path': '/atlas/test', 'read_only': False}
        self.collections = [
            {'id': k, 'name': v}
            for k, v in [
                ('inbox', 'Inbox'),
                ('ref', 'Referencje'),
                ('learn', 'Nauka i narzędzia'),
                ('review', 'Do przejrzenia'),
                ('old', 'Old'),
            ]
        ]
        self.writes = []
        self.fail_after_write = False
        self.fail_before_write = False
        self.auto_inbox = True

    def call(self, tool, arguments=None):
        args = arguments or {}
        if tool == 'library_info':
            return copy.deepcopy(self.library)
        if tool == 'list_collections':
            return {'collections': copy.deepcopy(self.collections)}
        if tool == 'list_tags':
            return {'tags': [], 'tag_folders': []}
        if tool == 'list_smart_folders':
            return {'smart_folders': []}
        if tool == 'get_item':
            return copy.deepcopy(self.items[args['item_id']])
        if tool == 'search_items':
            values = list(self.items.values())
            if args.get('collection'):
                values = [
                    v
                    for v in values
                    if any(
                        c['id'] == args['collection'] or c['name'] == args['collection']
                        for c in v['collections']
                    )
                ]
            return {
                'total_matches': len(values),
                'items': copy.deepcopy(
                    values[args.get('offset', 0) : args.get('offset', 0) + args.get('limit', 200)]
                ),
            }
        if self.fail_before_write:
            self.fail_before_write = False
            raise ReviewError('simulated connection loss before server wrote')
        self.writes.append((tool, copy.deepcopy(args)))
        for item_id in args['item_ids']:
            item = self.items[item_id]
            if tool == 'add_tags':
                item['tags'] = sorted(set(item.get('tags', [])) | set(args['tags']))
            elif tool == 'add_to_collection':
                assert args['move'] is False
                target = next(c for c in self.collections if c['id'] == args['collection'])
                if target not in item['collections']:
                    item['collections'].append(copy.deepcopy(target))
                if self.auto_inbox:
                    item['collections'] = [c for c in item['collections'] if c['id'] != 'inbox']
            elif tool == 'remove_from_collection':
                assert any(c['id'] == args['collection'] for c in item['collections'])
                item['collections'] = [c for c in item['collections'] if c['id'] != args['collection']]
            else:
                raise AssertionError(tool)
        if self.fail_after_write:
            self.fail_after_write = False
            raise ReviewError('simulated connection loss after server wrote')
        return {'ok': True}


def video(duration=4500):
    return {
        'type': 'video',
        'video_info': {
            'duration_millis': duration,
            'variants': [
                {
                    'content_type': 'application/x-mpegURL',
                    'url': 'https://video.twimg.com/ext_tw_video/123/abc.m3u8',
                },
                *[
                    {
                        'content_type': 'video/mp4',
                        'bitrate': rate,
                        'url': 'https://video.twimg.com/ext_tw_video/123/vid/avc1/'
                        + dim
                        + '/'
                        + name
                        + '.mp4',
                    }
                    for rate, dim, name in [
                        (200, '320x240', 'lowResExample'),
                        (1500, '1280x720', 'bestExample'),
                        (4000, '4096x2160', 'hugeExample'),
                    ]
                ],
            ],
        },
    }


class ConfiguredAtlas(FakeAtlas):
    """Match the named collections and smart folders in a supplied configuration."""

    def __init__(self, policy):
        super().__init__()
        ids = {'inbox': 'inbox', 'references': 'ref', 'knowledge': 'learn', 'review': 'review'}
        self.collections = [
            {'id': ids[role], 'name': name} for role, name in policy['data']['collections'].items()
        ]
        self.items = {}
        self.folders = [
            {
                'id': 'view-' + tag,
                'name': name,
                'definition': {
                    'match': 'all',
                    'expect': True,
                    'rules': [
                        {'field': 'collection', 'op': 'isIn', 'refID': 'ref'},
                        {'field': 'tag', 'op': 'contains', 'text': tag},
                        {'field': 'type', 'op': 'isNot', 'text': 'link'},
                    ],
                },
            }
            for name, tag in policy['data']['views'].items()
        ]

    def call(self, tool, arguments=None):
        args = arguments or {}
        if tool == 'list_smart_folders':
            return {'smart_folders': copy.deepcopy(self.folders)}
        if tool == 'search_items' and 'smart_folder' in args:
            folder = next(f for f in self.folders if f['id'] == args['smart_folder'])
            tag = folder['definition']['rules'][1]['text']
            items = [
                item
                for item in self.items.values()
                if item['kind'] != 'link'
                and tag in item.get('tags', [])
                and any(board['id'] == 'ref' for board in item['collections'])
            ]
            start = args.get('offset', 0)
            return {
                'total_matches': len(items),
                'items': copy.deepcopy(items[start : start + args.get('limit', 200)]),
            }
        return super().call(tool, arguments)
