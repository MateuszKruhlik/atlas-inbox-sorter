import subprocess
import tempfile
import unittest
from pathlib import Path

from atlas_inbox.media import VisualError, frames, probe


@unittest.skipUnless(Path('/opt/homebrew/bin/ffmpeg').exists(), 'Mac ffmpeg unavailable')
class LocalFrames(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)

    def test_decoded_end_really_includes_the_last_colour_change(self):
        movie = self.root / 'clip.mp4'
        subprocess.run(
            [
                '/opt/homebrew/bin/ffmpeg',
                '-v',
                'error',
                '-nostdin',
                '-f',
                'lavfi',
                '-i',
                'color=blue:s=180x120:d=1:r=10',
                '-vf',
                "drawbox=x=0:y=0:w=iw:h=ih:color=red:t=fill:enable='gte(n,9)'",
                '-c:v',
                'libx264',
                '-threads',
                '1',
                str(movie),
            ],
            check=True,
        )
        meta = probe(movie)
        self.assertAlmostEqual(meta['duration_seconds'], 1.0, places=1)
        shots = frames(movie, meta['duration_seconds'], self.root / 'frames')
        self.assertGreaterEqual(len(shots), 3)

        def rgb(p):
            return subprocess.check_output(
                [
                    '/opt/homebrew/bin/ffmpeg',
                    '-v',
                    'error',
                    '-i',
                    str(p),
                    '-vf',
                    'scale=1:1',
                    '-pix_fmt',
                    'rgb24',
                    '-f',
                    'rawvideo',
                    '-',
                ]
            )

        self.assertGreater(rgb(shots[0][1])[2], 180)
        self.assertGreater(rgb(shots[-1][1])[0], 180)

    def test_broken_movie_cannot_pass_as_a_real_import(self):
        file = self.root / 'broken.mp4'
        file.write_bytes(b'\x00\x00\x00 ft ypbad')
        with self.assertRaises(VisualError):
            probe(file)
