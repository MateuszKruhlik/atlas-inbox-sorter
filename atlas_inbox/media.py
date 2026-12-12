"""Small local previews. No media or descriptions go to external inference services."""

import base64
import contextlib
import json
import math
import re
import select
import struct
import subprocess
from pathlib import Path

from atlas_inbox.review.core import ReviewError

from .classifier import REGEX, TASK, Model

FFMPEG = '/opt/homebrew/bin/ffmpeg'
FFPROBE = '/opt/homebrew/bin/ffprobe'
LOCAL = [
    '-protocol_whitelist',
    'file',
    '-format_whitelist',
    'mov,matroska,webm,gif,avi,mpeg,mpegts,apng,webp_pipe,heif',
]


class VisualError(Exception):
    pass


def execute(command, timeout=16):
    try:
        return subprocess.run(
            command,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            timeout=timeout,
            check=True,
        ).stdout
    except (subprocess.CalledProcessError, subprocess.TimeoutExpired):
        raise VisualError('Nie udało się odczytać całego filmu.') from None
    except OSError:
        raise ReviewError('Local video tools missing.') from None


def probe(path):
    raw = execute(
        [
            FFPROBE,
            '-v',
            'error',
            *LOCAL,
            '-select_streams',
            'v:0',
            '-show_entries',
            'stream=width,height,codec_name,duration:format=duration',
            '-of',
            'json',
            '-i',
            str(path.resolve()),
        ]
    )
    try:
        data = json.loads(raw)
        video = data['streams'][0]
        seconds = float(data['format'].get('duration') or video['duration'])
        if not (0 < seconds <= 86400 and 0 < video['width'] * video['height'] <= 45000000):
            raise ValueError()
        return dict(
            width=video['width'],
            height=video['height'],
            duration_seconds=seconds,
            codec=video['codec_name'],
        )
    except (KeyError, IndexError, TypeError, ValueError):
        raise VisualError('Nie można ustalić wymiarów lub czasu filmu.') from None


def frames(path, seconds, directory):
    directory.mkdir(mode=0o700, parents=True, exist_ok=True)
    times = [0, seconds / 2, 'end']
    if seconds > 5:
        times = [0, seconds * 0.25, seconds * 0.5, seconds * 0.75, 'end']
    output = []
    for i, t in enumerate(times):
        dest = directory / ('frame-%02d.jpg' % i)
        dest.unlink(missing_ok=True)
        args = [FFMPEG, '-v', 'error', '-nostdin', '-threads', '2', '-filter_threads', '1', *LOCAL]
        # Decode through EOF, overwriting the same small JPEG. A seek alone is not the final frame.
        if t == 'end':
            if seconds > 1:
                args.extend(['-sseof', '-1'])
        elif t:
            args.extend(['-ss', '%.6f' % t])
        args.extend(
            [
                '-i',
                str(path.resolve()),
                '-map',
                '0:v:0',
                '-an',
                '-sn',
                '-dn',
                '-vf',
                "scale=w='min(672,iw)':h='min(672,ih)':force_original_aspect_ratio=decrease",
                '-threads',
                '1',
                '-q:v',
                '3',
                '-fps_mode',
                'passthrough',
            ]
        )
        if t != 'end':
            args.extend(['-frames:v', '1'])
        args.extend(['-update', '1', '-y', str(dest)])
        execute(args)
        if not dest.is_file() or dest.stat().st_size < 60:
            raise VisualError('Brak jednej z wymaganych klatek.')
        output.append(('koniec' if t == 'end' else '%.2f s' % t, dest))
    return output


def difference(left, right):
    a, b = base64.b64decode(left), base64.b64decode(right)
    if len(a) != 1024 or len(b) != 1024:
        raise VisualError('Nie udało się porównać obrazów.')
    diff = [abs(x - y) for x, y in zip(a, b, strict=True)]
    return sum(diff) / len(diff), sum(v > 18 for v in diff) / len(diff)


def similar(a, b):
    if len(a) != len(b) or not a:
        return False
    return all(
        mean < 4 and changed < 0.05
        for mean, changed in (difference(x, y) for x, y in zip(a, b, strict=True))
    )


class Vision:
    def __init__(self, binary, model_path):
        self.binary = str(binary)
        self.model_path = model_path
        self.proc = None
        self.model = None

    def close(self):
        if self.proc:
            self.proc.stdin.close()
            try:
                self.proc.wait(timeout=2)
            except subprocess.TimeoutExpired:
                self.proc.kill()
                self.proc.wait()
            self.proc.stdout.close()
            self.proc = None

    def one(self, path, ocr=False):
        if self.proc is None:
            self.model = Model(self.model_path)
            self.proc = subprocess.Popen(
                [self.binary],
                stdin=subprocess.PIPE,
                stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,
                text=True,
            )
        try:
            print(json.dumps({'path': str(path), 'ocr': ocr}), file=self.proc.stdin, flush=True)
            if not select.select([self.proc.stdout], [], [], 25)[0]:
                raise ReviewError('Image helper timed out.')
            line = self.proc.stdout.readline()
            if not line:
                raise ReviewError('Local Atlas image model unavailable.')
            result = json.loads(line)
            if not result:
                raise VisualError('Nieczytelny obraz.')
            vector = struct.unpack('<768f', base64.b64decode(result['vector']))
            return result, vector
        except (BrokenPipeError, OSError, ValueError, struct.error, KeyError):
            raise ReviewError('Local Atlas image model unavailable.') from None

    def inspect(self, row, work, *, imported=False, generic=False):
        movie = row.get('kind') in ('video', 'gif')
        path = Path(row.get('path') or '')
        thumb = Path(row.get('thumbnail_path') or row.get('preview_path') or '')
        if row.get('original_available') is False or not path.is_file():
            raise VisualError('Brak oryginału na Macu.')
        meta = dict(row)
        if movie:
            meta.update(probe(path))
            if imported and (
                meta['duration_seconds'] > 600 or meta['codec'] not in ('h264', 'hevc', 'gif')
            ):
                raise VisualError('Sprawdź długość lub format filmu.')
            samples = frames(path, meta['duration_seconds'], work)
        else:
            samples = [('obraz', path)]
        values, paths, signatures, ocr_hints, moments = [], [], [], set(), []
        browser, boxes = False, []
        for i, (moment, sample) in enumerate(samples):
            try:
                result, vector = self.one(sample, ocr=(i == len(samples) // 2))
            except VisualError:
                if movie or imported or not thumb.is_file():
                    raise
                result, vector = self.one(thumb, ocr=True)
                sample = thumb
                moment = 'miniatura'
            if imported and (
                min(result['width'], result['height']) < (96 if generic else 16)
                or (generic and max(result['width'], result['height']) < 320)
            ):
                raise VisualError('Podgląd jest za mały na wiarygodną okładkę.')
            if not meta.get('width') or not meta.get('height'):
                meta.update(width=result['width'], height=result['height'])
            paths.append(str(sample.resolve()))
            signatures.append(result['fingerprint'])
            moments.append(moment)
            values.append(vector)
            if result.get('text'):
                # Keep only useful short phrases in the receipt, never the OCR transcript.
                browser = bool(re.search(r'\bhttps?\W{1,5}', result['text'][:90], re.I))
                boxes = result.get('boxes', [])
                for pattern in [*REGEX.values(), TASK]:
                    if match := pattern.search(result['text']):
                        ocr_hints.add(match[0][:48])
        changed = any(
            delta > 1.8 or ratio > 0.016
            for delta, ratio in (difference(signatures[0], sig) for sig in signatures[1:])
        )
        # Keep the first view comparable to Atlas thumbnails, retaining later screen states.
        vector = [
            first * 0.42 + 0.58 * sum(channel) / len(values)
            for first, channel in zip(values[0], zip(*values, strict=True), strict=True)
        ]
        norm = math.sqrt(sum(x * x for x in vector))
        if norm < 0.01:
            raise VisualError('Nieczytelna reprezentacja obrazu.')
        scores = self.model.score(meta, [v / norm for v in vector])
        ranked = sorted(
            ((k, v) for k, v in scores.items() if k not in ('references', 'knowledge') and v >= 0.20),
            key=lambda t: -t[1],
        )
        summary = ', '.join('%s %.2f' % (k, v) for k, v in ranked[:4]) or 'bez wyraźnego tematu'
        desc = (
            'Klatki ' + ', '.join(moments) + ('. Zmiana obrazu.' if changed else '. Podobne kadry.')
            if movie
            else 'Obraz %d × %d.' % (meta['width'], meta['height'])
        )
        return {
            'scores': scores,
            'paths': paths,
            'text': ' '.join(sorted(ocr_hints)),
            'observations': [desc, 'Wskazania modelu (skala umowna) ' + summary + '.'],
            'changed': changed,
            'signatures': signatures,
            'browser': browser,
            'boxes': boxes,
            'duration': meta.get('duration_seconds', 0),
        }


@contextlib.contextmanager
def local_vision(binary, directory):
    vision = Vision(binary, directory)
    try:
        yield vision
    finally:
        vision.close()
