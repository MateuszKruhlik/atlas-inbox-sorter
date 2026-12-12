"""Local image + caption classifier. Runtime uses the standard library only."""

import hashlib
import json
import math
import re
import struct
from itertools import pairwise
from pathlib import Path

from atlas_inbox.review.core import ReviewError, memberships, tag_errors

LABELS = [
    'references',
    'knowledge',
    'ui',
    'motion',
    'website',
    'mobile-app',
    'web-app',
    'desktop-app',
    'hardware',
    'layout',
    'typography',
    '3d',
    'color',
    'data-viz',
    'photography',
    'texture',
    'illustration',
    'graphic-design',
    'branding',
    'ai-tools',
    'learning',
    'ux',
    'architecture',
    'tutorial',
]
PLATFORMS = {'mobile-app', 'web-app', 'website', 'desktop-app'}
MINIMUM = {
    'ui': 0.51,
    'hardware': 0.43,
    'layout': 0.53,
    'typography': 0.46,
    'color': 0.52,
    'data-viz': 0.43,
    'photography': 0.42,
    'texture': 0.50,
    'illustration': 0.40,
    'graphic-design': 0.51,
    'branding': 0.46,
    'ai-tools': 0.50,
    'ux': 0.55,
    'architecture': 0.28,
}
CUES = {
    'typography': r'typograph\w*|typeface\w*|kinetic type|font design|variable font|lettering|typografi\w*|krój pisma',
    'layout': r'layout\w*|grid system|editorial grid|bento grid|siatk[aię] (?:strony|treści)|hierarchia wizualna',
    'hardware': r'hardware|industrial design|physical product|circuit board|smartwatch|mechanical keyboard|urządzeni[ae]|obudow\w*',
    '3d': r'3d (?:render\w*|design|model\w*|animation|art|illustration|print\w*)|cinema ?4d|blender|render 3d|model 3d',
    'data-viz': r'data viz|data visuali[sz]ation|interactive chart|wizualizacja danych|wykres\w*',
    'color': r'colou?r palett\w*|colou?r theor\w*|palet[ay] (?:barw|kolorów)',
    'branding': r'brand identity|visual identity|branding|brand system|rebrand\w*|identyfikacj\w* wizualn\w*',
    'graphic-design': r'poster design|graphic design|projekt plakatu|projekt graficzny',
    'illustration': r'illustration\w*|ilustracj\w*',
    'ai-tools': r'claude code|chatgpt|openai|midjourney|ai (?:tool\w*|agent\w*|workflow\w*)|gemini [0-9]|codex app',
    'learning': r'lecture|course|podcast|lesson|workshop|masterclass|wykład\w*|warsztat\w*|kurs\w*|szkolenie',
    'tutorial': r'step.by.step (?:guide|tutorial)|(?:full|detailed|short|quick|video) tutorial|how to (?:build|make|create|design|animate|use)|in [2-9] steps|w [2-9] krokach|poradnik|krok po kroku|jak (?:zrobić|zbudować|zaprojektować)',
    'motion': r'motion (?:graphics|design|study|exploration)|micro.?interaction\w*|animat(?:ion\w*|ed|ing)|transition\w*|animacj\w*|mikrointerakcj\w*|przejści\w*',
    'website': r'landing page|website|homepage|portfolio (?:site|design)|marketing site|web design|witryn\w*|stron[ayę] (?:www|internetow\w*|główn\w*)',
    'web-app': r'web ?app(?:lication)?s?|browser.based (?:app|editor|tool)|in.browser editor|aplikacj\w* (?:webow\w*|przeglądarkow\w*)',
    'mobile-app': r'(?:mobile|ios|android|iphone|ipad|watchos) app\w*|(?:for|on) (?:ios|android|iphone|ipad)|aplikacj\w* (?:mobiln\w*|na (?:ios|android\w*))|swiftui',
    'desktop-app': r'(?:macos|windows|desktop|mac|menubar|menu bar) app\w*|app for (?:macos|mac|windows)|aplikacj\w* (?:desktopow\w*|na (?:maca|windows))',
}
REGEX = {k: re.compile(r'\b(?:' + pattern + r')\b', re.I) for k, pattern in CUES.items()}
TASK = re.compile(
    r'login|log in|sign ?up|sign in|create (?:your |an )?account|set up your (?:account|workspace)|'
    r'configure ?your|membership|password|logowanie|zarejestruj|reset hasła',
    re.I,
)


def description(row):
    return ' '.join(str(row.get(k) or '') for k in ('context', 'annotation', 'link_description'))[:12000]


def terms(text):
    text = re.sub(r'https?://\S+|@[\w]+', ' ', text.lower())
    words = re.findall(r'[\w+]+', text)[:160]
    ngrams = words + [a + ' ' + b for a, b in pairwise(words)]
    return {
        hashlib.sha256(t.encode()).hexdigest()[:20] for t in ngrams if 2 < len(t) < 40 and not t.isdigit()
    }


def features(row):
    duration = max(0, min(row.get('duration_seconds') or 0, 600))
    aspect = (row.get('width') or 1) / max(1, row.get('height') or 1)
    return [
        0.7 * (row['kind'] in ('video', 'gif')),
        math.log1p(duration) * 0.18,
        math.log(max(0.1, min(10, aspect))) * 0.21,
        1.0,
    ]


class Model:
    def __init__(self, path):
        p = Path(path)
        doc = json.loads((p / 'weights.json').read_text())
        data = (p / 'weights.bin').read_bytes()
        if (
            doc['version'] != 1
            or doc['labels'] != LABELS
            or hashlib.sha256(data).hexdigest() != doc['sha256']
            or len(data) != (772 + len(doc['terms'])) * len(LABELS) * 4
        ):
            raise ReviewError('Local classifier mismatch.')
        self.weights = list(struct.iter_unpack('<%df' % len(LABELS), data))
        self.terms = doc['terms']
        self.scale = doc['scale']

    def score(self, row, vector):
        if len(vector) != 768 or not all(math.isfinite(v) for v in vector):
            raise ReviewError('Invalid image embedding.')
        values = list(enumerate(list(vector) + features(row)))
        text = [self.terms[t] for t in terms(description(row)) if t in self.terms]
        norm = max(2, math.sqrt(sum(w * w for _, w in text)))
        values.extend((772 + i, w * self.scale / norm) for i, w in text)
        scores = [0.0] * len(LABELS)
        for i, x in values:
            for j, weight in enumerate(self.weights[i]):
                scores[j] += weight * x
        return dict(zip(LABELS, scores, strict=True))


def cues(row, ev):
    text = ' '.join([description(row), str(row.get('name') or '')[:250], ev.get('text', '')[:3000]])
    text = re.sub(r'https?://\S+', ' ', text)
    hints = {key for key, pattern in REGEX.items() if pattern.search(text)}
    if 'website' in hints or re.search(r'\b(?:phone|iphone|device) mock.?up\b', text, re.I):
        hints.discard('mobile-app')
    return hints, text


def type_and_layout(boxes, scores):
    """Use normalized text geometry as supporting evidence, never as the only signal."""
    if not boxes:
        return set()
    left = [b[0] for b in boxes]
    aligned = max(sum(abs(x - other) < 0.02 for other in left) for x in left)
    height = max(b[3] for b in boxes)
    area = sum(b[2] * b[3] for b in boxes)
    typography = scores.get('typography', 0)
    layout = scores.get('layout', 0)
    graphic = scores.get('graphic-design', 0)
    tags = set()
    if (
        (typography >= 0.28 and height >= 0.065 and len(boxes) >= 3 and typography + graphic > 0.62)
        or (typography > 0.36 and (area > 0.1 or height > 0.07))
        or (typography > 0.375 and height > 0.04 and aligned >= 5)
    ):
        tags.add('typography')
    if (
        (layout > 0.40 and aligned >= 5)
        or (layout > 0.34 and typography > 0.26 and len(boxes) >= 6)
        or (layout > 0.28 and graphic > 0.35 and aligned >= 4 and len(boxes) >= 5)
    ):
        tags.add('layout')
    return tags


def predicted(row, ev):
    scores = ev.get('scores', {})

    def score(k):
        return scores.get(k, 0)

    hints, text = cues(row, ev)
    visual = row['kind'] in ('image', 'gif', 'video') and bool(ev.get('paths'))
    topics = set()
    if visual:
        candidates = type_and_layout(ev.get('boxes', []), scores)
        for key, minimum in MINIMUM.items():
            if score(key) >= minimum or (key in hints and score(key) >= 0.16):
                candidates.add(key)
        if '3d' in hints and score('3d') >= 0.10:
            candidates.add('3d')
        interaction = bool(
            re.search(
                r'\b(?:control interface|sidebar panels?|purchase flow|'
                r'swipe|drag and drop|interactive slider|scroll effect|gestures?)\b',
                text,
                re.I,
            )
        )
        demo = interaction and score('ui') >= 0.65 and score('motion') >= 0.40
        product_render = (
            '3d' in hints and score('3d') >= 0.32 and score('hardware') >= 0.42 and score('motion') >= 0.50
        )
        if ev.get('changed') and (
            score('motion') >= 0.56
            or demo
            or product_render
            or ('motion' in hints and score('motion') >= 0.23)
        ):
            candidates.add('motion')
        if (
            row['kind'] == 'image'
            and 'motion' in hints
            and re.search(r'storyboard|keyframes|motion study', text, re.I)
        ):
            candidates.add('motion')
        action = TASK.search(text)
        if (
            re.search(r'\bapp store\b', text, re.I)
            and score('mobile-app') > 0.43
            and 'website' not in hints
            and score('ui') > 0.6
        ):
            platform = 'mobile-app'
        elif action and score('ui') >= 0.54:
            platform = 'web-app' if ev.get('browser') or 'web-app' in hints else None
            if score('layout') > 0.34:
                candidates.add('layout')
        elif (
            'website' in hints
            and REGEX['website'].search(description(row) + ' ' + str(row.get('name') or ''))
            and max(score('website'), score('ui')) >= 0.27
        ):
            platform = 'website'
        elif 'website' not in hints and len(PLATFORMS & hints) == 1 and score('ui') >= 0.4:
            platform = next(iter(PLATFORMS & hints))
        elif (
            score('website') >= 0.56
            and not hints & (PLATFORMS - {'website'})
            and not (row['kind'] == 'video' and score('illustration') >= 0.2)
        ):
            platform = 'website'
        elif (
            score('mobile-app') >= 0.52
            and score('ui') >= 0.66
            and score('website') < 0.28
            and not re.search(r'mock.?up|device frame|phone frame|wallpaper|landing page', text, re.I)
        ):
            platform = 'mobile-app'
        elif (
            score('desktop-app') >= 0.34
            and score('ui') >= 0.55
            and re.search(r'macOS|menu bar|menubar', text, re.I)
        ):
            platform = 'desktop-app'
        else:
            platform = None
        if platform:
            topics.update({platform, 'ui'})

        def priority(k):
            return (k in hints, k in {'hardware', 'motion', 'typography', 'layout'}, score(k), k)

        topics.update(sorted(candidates - topics, key=priority, reverse=True)[:4])
        # Plain visual references can live in Referencje without guessing the platform.
        if not topics and score('references') >= 0.82:
            fallback = max(MINIMUM, key=lambda k: score(k))
            if score(fallback) >= 0.34:
                topics.add(fallback)
    if row['kind'] == 'link':
        topics.update(ev.get('linked_tags', []))
    # A product teaser with no instructional content is often a visual reference only.
    knowledge_threshold = 0.56 if score('references') > 0.72 and score('learning') < 0.38 else 0.50
    knowledge = (
        ev.get('knowledge', False)
        or score('knowledge') >= knowledge_threshold
        or 'tutorial' in hints
        or ('learning' in hints and score('knowledge') >= 0.28)
    )
    if knowledge:
        if 'ai-tools' in hints:
            topics.add('ai-tools')
        if 'tutorial' in hints:
            topics.update({'tutorial', 'learning'})
        if 'learning' in hints or score('learning') >= 0.45 or not topics:
            topics.add('learning')
    reference = ev.get('linked_reference', False) or (
        visual and score('references') >= 0.61 and bool(topics - {'learning', 'tutorial', 'ai-tools', 'ux'})
    )
    return topics, reference, bool(knowledge)


def decide(row, ev, policy, boards):
    """Emit an additive plan, keeping all user tags, even when they require manual review."""
    originals = set(row.get('tags', []))
    current = memberships(row)
    data = policy['data']
    available = {k for group in data['groups'].values() for k in group}
    proposal, ref, learn = predicted(row, ev)
    tags = set(originals)
    issue = ev.get('issue') or ''
    if ev.get('paths') and (ref or learn):
        for tag in sorted(proposal & available):
            if not any(
                tag in data['groups'][g] and tags.intersection(data['groups'][g])
                for g in data['exclusive_groups']
            ):
                tags.add(tag)
    for tag in tuple(tags):
        tags.update(data['implications'].get(tag, []))
    if not ev.get('paths'):
        ref, learn = False, False
        issue = issue or 'Brak dostępnego obrazu lub źródła.'
    if not tags and not issue:
        ref, learn = False, False
    if not ref and not learn and not issue:
        issue = 'Za mało danych, żeby wybrać temat.'
    if tags and tag_errors(sorted(tags), policy):
        tags = originals.copy()
        ref, learn = False, False
        issue = 'Zachowano ręczne tagi spoza słownika lub sprzeczne oznaczenia.'
    review = bool(issue or boards['review'] in current or data['review_tag'] in tags)
    if review:
        tags.add(data['review_tag'])
    if 'tutorial' in tags:
        learn = True
    targets = {'visual_reference': bool(ref), 'knowledge': bool(learn), 'needs_review': review}
    observations = list(ev.get('observations') or ['Brak wystarczających danych.'])
    evidence = {'paths': ev.get('paths', []), 'observations': observations}
    if not evidence['paths']:
        evidence['unavailable_reason'] = issue
    reason = issue or ' '.join(observations)
    return {
        'reviewed': True,
        'final_tags': sorted(tags),
        'roles': targets,
        'reason_pl': reason,
        'evidence': evidence,
    }
