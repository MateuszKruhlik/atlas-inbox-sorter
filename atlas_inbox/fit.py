"""Build-time only. Fit a small local statistical model on the owner's reviewed media."""

import argparse
import base64
import hashlib
import json
import math
import os
import subprocess
from collections import Counter
from pathlib import Path

import numpy as np

from atlas_inbox.review.core import DEFAULT_POLICY, collection_map, load_policy, read_json, write_json

from .classifier import LABELS, description, features, terms
from .sources import x_status

SCALE = math.sqrt(0.35)
REGULARIZATION = 1.65


def rows_for(snapshot):
    return [r['native'] for r in snapshot['items'] if r['native']['kind'] in ('video', 'image')]


def extract(rows, helper):
    vectors = []
    with subprocess.Popen(
        [str(helper.resolve())], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True
    ) as proc:
        for i, row in enumerate(rows):
            print(json.dumps({'path': row['thumbnail_path']}), file=proc.stdin, flush=True)
            data = json.loads(proc.stdout.readline())
            if not data:
                raise ValueError('Missing reviewed thumbnail at index %d' % i)
            vectors.append(np.frombuffer(base64.b64decode(data['vector']), dtype='<f4'))
        proc.stdin.close()
    if proc.returncode:
        raise ValueError('Local image helper exited early.')
    return np.array(vectors)


def source_group(row):
    url = row.get('source_url') or ''
    return x_status(url) or url.split('?')[0] or row.get('content_hash') or row['id']


def design(rows, vectors, words=None):
    if vectors.shape != (len(rows), 768) or not np.isfinite(vectors).all():
        raise ValueError('Missing feature vectors.')
    tokens = [terms(description(r)) for r in rows]
    if words is None:
        counts = Counter(w for terms_for_row in tokens for w in terms_for_row)
        selected = sorted(w for w, n in counts.items() if n >= 4)
        words = {w: (i, math.sqrt(math.log(len(rows) / counts[w]))) for i, w in enumerate(selected)}
    x = np.zeros((len(rows), 772 + len(words)), dtype='float32')
    x[:, :768] = vectors
    x[:, 768:772] = [features(r) for r in rows]
    for i, tokens_for_row in enumerate(tokens):
        for word in tokens_for_row & words.keys():
            idx, weight = words[word]
            x[i, 772 + idx] = weight
        x[i, 772:] *= SCALE / max(2, np.linalg.norm(x[i, 772:]))
    return x, words


def targets(rows, boards):
    output = []
    for row in rows:
        present = {c['id'] for c in row['collections']}
        labels = set(row.get('tags', [])) | {k for k in ('knowledge', 'references') if boards[k] in present}
        output.append([k in labels for k in LABELS])
    return np.asarray(output, dtype=np.float64)


def fit(x, y):
    kernel = x @ x.T
    penalty = np.eye(len(x)) * REGULARIZATION
    return (x.T @ np.linalg.solve(kernel + penalty, y)).astype('<f4')


def save_model(output, rows, vectors, boards, policy):
    x, vocab = design(rows, vectors)
    weights = fit(x, targets(rows, boards)).tobytes()
    output.mkdir(mode=0o700, parents=True, exist_ok=False)
    (output / 'weights.bin').write_bytes(weights)
    write_json(
        output / 'weights.json',
        {
            'version': 1,
            'labels': LABELS,
            'terms': vocab,
            'scale': SCALE,
            'policy': policy['sha256'],
            'rows': len(rows),
            'sha256': hashlib.sha256(weights).hexdigest(),
        },
    )


def cross_validate(rows, vectors, boards):
    """Refit both vocabulary and regression inside each fold. A thread stays on one side."""
    groups = [source_group(r) for r in rows]
    fold = np.array([int(hashlib.sha256(g.encode()).hexdigest()[:10], 16) % 5 for g in groups])
    y = targets(rows, boards)
    pred = np.zeros_like(y)
    for i in range(5):
        training = fold != i
        x, vocab = design([r for r, keep in zip(rows, training, strict=True) if keep], vectors[training])
        model = fit(x, y[training])
        test, _ = design(
            [r for r, keep in zip(rows, training, strict=True) if not keep], vectors[~training], vocab
        )
        pred[~training] = test @ model
    return pred, y


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('snapshot', type=Path)
    parser.add_argument('output', type=Path)
    parser.add_argument('--policy', type=Path, default=DEFAULT_POLICY)
    required = parser.add_mutually_exclusive_group(required=True)
    required.add_argument('--helper', type=Path)
    required.add_argument(
        '--vectors', type=Path, help='Private ordered development cache for this exact snapshot'
    )
    parser.add_argument('--exclude', type=Path, action='append', default=[])
    parser.add_argument('--cv', action='store_true')
    args = parser.parse_args()
    os.umask(0o077)
    policy, snap = load_policy(args.policy), read_json(args.snapshot)
    if snap['scope'] != 'all' or snap['policy']['sha256'] != policy['sha256']:
        raise ValueError('Expected the complete approved library snapshot and matching taxonomy.')
    if args.output.exists() or args.output.is_symlink():
        parser.error('Choose a new private directory for weights.')
    rows = rows_for(snap)
    if not rows:
        parser.error('No reviewed images or videos in this snapshot.')
    boards = collection_map(snap['inventory']['collections'], policy)
    excluded = {source_group(r['native']) for p in args.exclude for r in read_json(p)['items']}
    keep = [
        source_group(r) not in excluded
        and not any(c['id'] in (boards['review'], boards['inbox']) for c in r['collections'])
        for r in rows
    ]
    data = [r for r, flag in zip(rows, keep, strict=True) if flag]
    if not data:
        parser.error('There are no reviewed training examples outside the Inbox and review queue.')
    if args.helper:
        if any(not row.get('thumbnail_path') for row in data):
            parser.error('Some training examples lack a local thumbnail.')
        vectors = extract(data, args.helper)
    else:
        raw = np.load(args.vectors, allow_pickle=False)
        if len(raw) != len(rows):
            raise ValueError('Wrong vector count.')
        vectors = raw[keep]
    save_model(args.output, data, vectors, boards, policy)
    print('training files', len(data), 'held out or skipped', len(rows) - len(data))
    if args.cv:
        scores, actual = cross_validate(data, vectors, boards)
        np.savez(args.output / 'validation.npz', scores=scores, actual=actual, indices=np.flatnonzero(keep))


if __name__ == '__main__':
    main()
