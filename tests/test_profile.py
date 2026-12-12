"""Use only synthetic configuration and an in-memory library."""

import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from atlas_inbox.engine import guard
from atlas_inbox.prepare import ReadOnlyAtlas, prepare
from atlas_inbox.review.core import ReviewError, load_policy, read_json
from tests.fakes import A, ConfiguredAtlas, native


class ProfileTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()
        self.library = self.root / 'Sample Library'
        self.library.mkdir()
        self.output = self.root / 'private'
        self.policy = load_policy()
        self.client = ConfiguredAtlas(self.policy)
        self.client.library['path'] = str(self.library)
        self.client.items[A] = native()

    def prepare(self):
        return prepare(self.client, self.policy, self.library, self.output)

    def test_profile_is_local_and_checked_against_the_current_library(self):
        self.assertEqual(self.prepare(), 1)
        binding = read_json(self.output / 'binding.json')
        self.assertEqual(read_json(self.output / 'snapshot.json')['ids'], [A])
        self.assertEqual(load_policy(self.output / 'taxonomy.json')['sha256'], self.policy['sha256'])
        self.assertEqual(len(binding['views']), 7)
        self.assertEqual(self.output.stat().st_mode & 0o777, 0o700)
        for file in self.output.iterdir():
            self.assertEqual(file.stat().st_mode & 0o777, 0o600)
        guard(self.client, self.policy, binding, views=True)
        self.client.folders[0]['definition']['rules'].pop()
        with self.assertRaises(ReviewError):
            guard(self.client, self.policy, binding, views=True)
        self.assertFalse(self.client.writes)

    def test_custom_names_and_subset_of_views(self):
        data = self.policy['data']
        data['collections']['references'] = 'Design shelf'
        data['views'] = {'Timing': 'motion', 'Type': 'typography'}
        path = self.root / 'other.json'
        path.write_text(json.dumps(data))
        self.policy = load_policy(path)
        self.client = ConfiguredAtlas(self.policy)
        self.client.library['path'] = str(self.library)
        self.prepare()
        binding = read_json(self.output / 'binding.json')
        self.assertEqual(set(binding['views']), {'motion', 'typography'})
        guard(self.client, self.policy, binding, views=True)
        self.assertFalse(self.client.writes)

    def test_cannot_read_records_from_another_library(self):
        with patch.object(self.client, 'call', wraps=self.client.call) as call:
            self.client.library['path'] = str(self.root / 'another')
            with self.assertRaises(ReviewError):
                self.prepare()
            call.assert_called_once_with('library_info')
        self.assertFalse(self.output.exists())

    def test_rejects_library_switch_before_inventory_or_items(self):
        original = self.client.call
        calls = []

        def switch(tool, arguments=None):
            calls.append(tool)
            if tool == 'library_info' and calls.count(tool) == 2:
                self.client.library['path'] = str(self.root / 'another')
            return original(tool, arguments)

        self.client.call = switch
        with self.assertRaises(ReviewError):
            self.prepare()
        self.assertNotIn('search_items', calls)
        self.assertFalse(self.output.exists())

    def test_refuses_overwrites_or_writing_private_snapshots_inside_project(self):
        for folder in (self.root, self.library / 'profile', Path(__file__).resolve().parent / 'profile'):
            with self.subTest(folder=folder), self.assertRaises(ReviewError):
                prepare(self.client, self.policy, self.library, folder)
        self.assertFalse(self.client.writes)

    def test_only_read_calls_on_the_preparation_client(self):
        client = ReadOnlyAtlas(token_file=self.root / 'absent')
        for action in (
            'import_files',
            'set_metadata',
            'add_tags',
            'remove_tags',
            'add_to_collection',
            'remove_from_collection',
        ):
            with self.subTest(action=action), self.assertRaisesRegex(ReviewError, 'Unsupported'):
                client.call(action)

    def test_bad_configuration_never_reaches_a_library(self):
        for root, key, value in (
            ('views', 'New folder', 'unknown-tag'),
            ('views', 'Hardware', 'motion'),
            ('collections', 'review', 'Inbox'),
        ):
            data = load_policy()['data']
            data[root][key] = value
            path = self.root / 'invalid.json'
            path.write_text(json.dumps(data))
            with self.subTest(key=key), self.assertRaises(ReviewError):
                load_policy(path)


if __name__ == '__main__':
    unittest.main()
