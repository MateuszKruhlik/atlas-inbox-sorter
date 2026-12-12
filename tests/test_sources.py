import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from atlas_inbox.sources import (
    Catalog,
    PublicHTTP,
    SourceError,
    resolve,
    safe_target,
    stage_asset,
    x_status,
)
from tests.fakes import video


def photo(key):
    return {'type': 'photo', 'media_url_https': 'https://pbs.twimg.com/media/' + key + '.jpg'}


CARD = {
    'kind': 'link',
    'url': 'https://x.com/example/status/222?ref=x',
    'link_description': 'Warto obejrzeć',
    'author': '@example',
}


class Feed:
    def __init__(self, value):
        self.body = json.dumps(value).encode() if isinstance(value, dict) else value

    def read(self, url, limit, **kwargs):
        return self.body, url, 'text/html'


class Sources(unittest.TestCase):
    def test_quote_retains_description_credit_and_video_identity(self):
        quote = {
            'user': {'screen_name': 'original'},
            'text': 'Original caption',
            'id_str': '333',
            'mediaDetails': [video()],
        }
        result = resolve(CARD, Feed({'id_str': '222', 'quoted_tweet': quote}))
        (asset,) = result.assets
        self.assertIn('bestExample.mp4', asset.urls[0])
        self.assertEqual(asset.fields['author'], '@original')
        self.assertEqual(x_status(asset.fields['source_url']), '333')
        self.assertEqual(asset.fields['source_urls'][0]['url'], CARD['url'])
        for text in ('Original caption', CARD['link_description']):
            self.assertIn(text, asset.fields['context'])
        cat = Catalog(
            [
                {
                    'kind': 'video',
                    'id': 'old',
                    'name': 'lowResExample.mp4',
                    'source_url': 'https://x.com/else/status/111',
                }
            ]
        )
        self.assertEqual(cat.find(asset)['id'], 'old')

    def test_a_partial_carousel_is_not_a_complete_duplicate(self):
        docs = {'id_str': '222', 'mediaDetails': [photo('keyNumber001'), photo('keyNumber002')]}
        a, b = resolve(CARD, Feed(docs)).assets
        cat = Catalog(
            [{'kind': 'image', 'id': 'old', 'name': 'keyNumber001.jpg', 'source_url': CARD['url']}]
        )
        self.assertEqual(cat.find(a)['id'], 'old')
        self.assertIsNone(cat.find(b))
        self.assertIn('name=orig', b.urls[0])

    def test_distinct_source_post_same_asset(self):
        (a,) = resolve(CARD, Feed({'id_str': '222', 'mediaDetails': [video()]})).assets
        (b,) = resolve(
            dict(CARD, url='https://twitter.com/v/status/777'),
            Feed({'id_str': '777', 'mediaDetails': [video()]}),
        ).assets
        self.assertEqual(a.key, b.key)

    def test_unrelated_or_private_document_is_not_a_file(self):
        for value in (
            {'id_str': '333', 'mediaDetails': [photo('p')]},
            {'id_str': '222', 'text': 'x'},
            {'id_str': '222', 'mediaDetails': [photo('p') | {'media_url_https': 'https://evil.org/a.jpg'}]},
        ):
            with self.subTest(value=value), self.assertRaises(SourceError):
                resolve(CARD, Feed(value))

    def test_lecture_is_a_link_without_fetching_the_movie(self):
        item = resolve(
            CARD,
            Feed(
                {
                    'id_str': '222',
                    'mediaDetails': [video(3600000)],
                    'text': 'Design workshop. A full lecture and Q&A',
                }
            ),
        )
        self.assertTrue(item.knowledge)
        self.assertFalse(item.assets)

    def test_long_described_talk_stays_a_source_and_not_a_large_file(self):
        doc = {
            'id_str': '222',
            'text': 'A long recording on how design decisions shaped our team',
            'mediaDetails': [video(2000000)],
        }
        result = resolve(CARD, Feed(doc))
        self.assertTrue(result.knowledge)
        self.assertEqual(result.assets, [])
        doc['text'] = ''
        with self.assertRaises(SourceError):
            resolve({'url': CARD['url']}, Feed(doc))

    def test_x_broadcast_with_material_stays_a_link(self):
        doc = {
            'id_str': '222',
            'text': 'Live workshop about typography and visual design',
            'card': {'binding_values': {'broadcast_id': {'string_value': 'w'}}},
        }
        self.assertTrue(resolve(CARD, Feed(doc)).knowledge)

    def test_no_avatar_or_website_logo_for_locked_post(self):
        for data in (
            b'<meta property="og:image" content="https://example.org/logo.png">',
            b'<meta property="og:image" content="https://example.org/avatar.png">Please log in to continue',
        ):
            with self.subTest(data=data), self.assertRaises(SourceError):
                resolve({'url': 'https://www.instagram.com/p/my-post/'}, Feed(data))

    def test_public_page_keeps_one_actual_mp4_before_og_image(self):
        data = (
            b'<meta property="og:image" content="/cover.jpg"><video><source src="/media/demo.mp4"></video>'
        )
        (asset,) = resolve({'url': 'https://site.example.org/'}, Feed(data)).assets
        self.assertEqual(asset.urls[0], 'https://site.example.org/media/demo.mp4')

    def test_public_portfolio_can_supply_an_og_photo_but_no_brand_icon(self):
        card = {'url': 'https://example.org/', 'name': 'My portfolio'}
        data = b'<meta property="og:image" content="/work/portfolio.jpg">'
        (a,) = resolve(card, Feed(data)).assets
        self.assertTrue(a.generic)
        self.assertEqual(a.urls[0], 'https://example.org/work/portfolio.jpg')
        with self.assertRaises(SourceError):
            resolve(card, Feed(data.replace(b'portfolio.jpg', b'logo.png')))

    def test_public_page_cannot_make_us_visit_a_different_login(self):
        for url in ('https://example.org/logout', 'https://example.org/a?do=remove'):
            with self.subTest(url=url), self.assertRaises(SourceError):
                resolve({'url': url}, Feed(b'<video src="/video.mp4">'))

    def test_sensitive_addresses_and_rebinding(self):
        for url in (
            'file:///file.jpg',
            'http://x.com/',
            'https://127.0.0.1/',
            'https://admin:pw@example.org/',
            'https://my.domain:9000/',
            'https://z.local/',
            'https://[::1]/',
            'https://a.com/?token=abc',
            'https://x.com.evil.org:8090',
            'https://evil.org\\@example.org/path',
        ):
            with self.subTest(url=url), self.assertRaises(SourceError):
                safe_target(url)
        with patch('socket.getaddrinfo', return_value=[(2, 1, 6, '', ('10.0.0.1', 443))]):
            with self.assertRaises(SourceError):
                PublicHTTP().read('https://example.org/demo.mp4', 1000)

    def test_file_name_is_readable_and_dedupe_key_survives_unicode(self):
        doc = {
            'id_str': '222',
            'text': 'Zmień / kolor: przycisku? https://t.co/x',
            'user': {'screen_name': 'design'},
            'mediaDetails': [photo('keyNumber003')],
        }
        (asset,) = resolve(CARD, Feed(doc)).assets
        with tempfile.TemporaryDirectory() as td:
            p = stage_asset(asset, Feed(b'\xff\xd8\xffimage'), Path(td))
            self.assertEqual(p.parent, Path(td))
            self.assertIn('design', p.stem)
            self.assertNotIn('https', p.stem)
            self.assertNotIn(':', p.stem)
            existing = {'kind': 'image', 'id': 'existing', 'name': p.name}
            self.assertEqual(Catalog([existing]).find(asset), existing)

    def test_youtube_entertainment_does_not_get_a_learning_label(self):
        with self.assertRaises(SourceError):
            resolve({'url': 'https://youtu.be/abcd1234', 'name': 'My holidays'}, Feed(b''))
        resolved = resolve({'url': 'https://youtu.be/abcd1234', 'name': 'Design workshop'}, Feed(b''))
        self.assertTrue(resolved.knowledge)

    def test_public_pinterest_and_instagram_have_source_and_gallery_warning(self):
        for url, origin in [
            ('https://www.pinterest.com/pin/12345/', 'https://i.pinimg.com/originals/work.jpg'),
            ('https://www.instagram.com/p/design/', 'https://scontent.cdninstagram.com/work.jpg'),
        ]:
            data = ('<meta property="og:image" content="' + origin + '">').encode()
            result = resolve({'url': url, 'link_description': 'Poster'}, Feed(data))
            (asset,) = result.assets
            self.assertEqual(asset.urls, [origin])
            self.assertEqual(asset.fields, {'source_url': url, 'context': 'Poster'})
            self.assertTrue(result.issue)

    def test_unsupported_reel_cannot_be_substituted_by_a_static_cover(self):
        data = b'<meta property="og:image" content="https://scontent.cdninstagram.com/video.jpg">'
        with self.assertRaises(SourceError):
            resolve({'url': 'https://www.instagram.com/reel/abc/'}, Feed(data))

    def test_partial_post_prefers_primary_attachment_over_quote(self):
        doc = {
            'id_str': '222',
            'mediaDetails': [photo('keyNumber001')],
            'quoted_tweet': {'id_str': '111', 'mediaDetails': [video()]},
        }
        (asset,) = resolve(CARD, Feed(doc)).assets
        self.assertEqual(asset.kind, 'image')
        self.assertEqual(asset.fields['source_url'], CARD['url'])

    def test_no_html_disguised_as_photo(self):
        docs = {'id_str': '222', 'mediaDetails': [photo('keyNumber001')]}
        (asset,) = resolve(CARD, Feed(docs)).assets
        with tempfile.TemporaryDirectory() as td, self.assertRaises(SourceError):
            stage_asset(asset, Feed(b'<html>log in</html>'), Path(td))
