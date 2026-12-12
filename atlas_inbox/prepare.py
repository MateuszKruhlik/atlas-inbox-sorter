"""Read one explicitly selected Atlas library into a new private training folder."""

import argparse
import os
from pathlib import Path

from .engine import view_binding
from .review.client import AtlasClient, ReviewError
from .review.core import DEFAULT_POLICY, collection_map, identity, load_policy, snapshot, write_json


class ReadOnlyAtlas(AtlasClient):
    ALLOWED = frozenset(
        {
            'library_info',
            'list_tags',
            'list_collections',
            'list_smart_folders',
            'search_items',
            'get_item',
        }
    )


def prepare(client, policy, library, output):
    """Refuse unexpected library paths before listing any assets. Never select one automatically."""
    root = Path(__file__).resolve().parents[1]
    if not library.is_absolute() or not library.is_dir():
        raise ReviewError('Provide the absolute path of an existing local Atlas library.')
    destination = output.expanduser().resolve()
    if destination.is_relative_to(root) or destination.is_relative_to(library.resolve()):
        raise ReviewError('Choose a private location outside the checkout and the Atlas library.')
    if destination.exists() or output.is_symlink():
        raise ReviewError('Choose a new directory. No existing profile is overwritten.')
    selected = identity(client.call('library_info'))
    if Path(selected['path']).resolve() != library.resolve():
        raise ReviewError('The open library is different from the one requested.')
    boards = collection_map(client.call('list_collections'), policy)
    views = view_binding(client.call('list_smart_folders'), boards, policy)
    snap = snapshot(client, policy, 'all', expected_library=selected)
    if (
        collection_map(snap['inventory']['collections'], policy) != boards
        or view_binding(snap['inventory']['smart_folders'], boards, policy) != views
    ):
        raise ReviewError('Collection or smart folder changed while reading. Try again.')
    binding = {'library': selected, 'policy': policy['sha256'], 'boards': boards, 'views': views}
    destination.mkdir(mode=0o700, parents=True, exist_ok=False)
    write_json(destination / 'taxonomy.json', policy['data'])
    write_json(destination / 'snapshot.json', snap)
    write_json(destination / 'binding.json', binding)
    return len(snap['items'])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--library', type=Path, required=True, help='Full path to the open Atlas library')
    parser.add_argument(
        '--output', type=Path, required=True, help='New directory outside the clone and library'
    )
    parser.add_argument('--policy', type=Path, default=DEFAULT_POLICY)
    args = parser.parse_args()
    os.umask(0o077)
    try:
        count = prepare(ReadOnlyAtlas(), load_policy(args.policy), args.library.expanduser(), args.output)
    except (OSError, ReviewError) as exc:
        parser.error(str(exc))
    print(f'Saved a private snapshot of {count} items. No Atlas changes made.')


if __name__ == '__main__':
    main()
