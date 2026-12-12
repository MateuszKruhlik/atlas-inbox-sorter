import contextlib
import io
import unittest
from unittest.mock import patch

from examples.stamp_album import SOURCES, main, simulate


class StampAlbumExample(unittest.TestCase):
    def test_real_sorter_keeps_sources_and_reuses_one_file_offline(self):
        forbidden = AssertionError('The offline example crossed a real-world boundary.')
        with (
            patch('socket.socket', side_effect=forbidden),
            patch('socket.getaddrinfo', side_effect=forbidden),
            patch('subprocess.Popen', side_effect=forbidden),
            patch('atlas_inbox.review.client.AtlasClient.call', side_effect=forbidden),
            patch('atlas_inbox.sources.PublicHTTP.read', side_effect=forbidden),
        ):
            result = simulate()
        self.assertEqual(
            result['sources'],
            [(f'https://x.com/i/web/status/{post_id}', description) for post_id, description in SOURCES],
        )
        self.assertEqual(len({url for url, _ in result['sources']}), 3)
        self.assertEqual(len({description for _, description in result['sources']}), 3)
        self.assertEqual(result['matched_links'], 3)
        self.assertEqual(result['motion_files'], 1)
        self.assertEqual(result['new_imports'], 0)
        self.assertEqual(result['remaining_inbox'], 0)
        self.assertTrue(result['existing_file_unchanged'])
        self.assertEqual(result['repeat_status'], 'empty')
        self.assertEqual(result['repeat_library_writes'], 0)

    def test_output_is_explicit_about_the_simulation_and_measured_result(self):
        output = io.StringIO()
        with contextlib.redirect_stdout(output):
            main()
        text = output.getvalue()
        self.assertTrue(text.startswith('Offline simulation:'))
        for line in (
            'Sources and descriptions kept: 3',
            'Files in Motion: 1',
            'New imports: 0',
            'Second run: 0 library writes.',
        ):
            self.assertIn(line, text)


if __name__ == '__main__':
    unittest.main()
