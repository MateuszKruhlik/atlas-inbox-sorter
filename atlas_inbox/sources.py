"""Bounded public reads for saved links. No browser sessions, cookies, proxies or Atlas credentials."""

import hashlib
import http.client
import ipaddress
import json
import re
import socket
import ssl
import time
import unicodedata
from dataclasses import dataclass
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import parse_qsl, quote, urljoin, urlsplit


class SourceError(Exception):
    """Only fixed Polish messages. Never include a URL, query, remote response or credentials."""


MISSING = 'Brak dostępnego załącznika. Sprawdź źródło.'
BLOCKED = 'Adres prywatny, nietypowy lub wymagający dostępu. Sprawdź ręcznie.'
BUDGET = 'Materiał przekracza limit pobierania. Zachowano link.'
POST_HOSTS = {'x.com', 'twitter.com', 'www.x.com', 'mobile.twitter.com', 'www.twitter.com', 'mobile.x.com'}
SOCIAL_HOSTS = ('instagram.com', 'pinterest.com', 'pinterest.pl', 'pin.it')
MEDIA_SUFFIXES = ('.jpg', '.jpeg', '.png', '.webp', '.gif', '.mp4', '.mov')
MIB = 1024 * 1024
MAX_VIDEO = 80 * MIB
MAX_IMAGE = 24 * MIB


def belongs(host, domains):
    return any(host == d or host.endswith('.' + d) for d in domains)


def x_status(url):
    try:
        parts = urlsplit(url or '')
        m = re.fullmatch(r'/(?:i/web|[A-Za-z0-9_]+)/status(?:es)?/(\d{1,24})(?:/.*)?', parts.path)
        if parts.hostname in POST_HOSTS and m:
            return m[1]
    except ValueError:
        pass
    return None


def safe_target(url, *, internal=False):
    try:
        if not isinstance(url, str) or len(url) > 4096 or re.search(r'[\s\\\x00-\x1f]', url):
            raise SourceError(BLOCKED)
        parsed = urlsplit(url)
        host = (parsed.hostname or '').encode('idna').decode('ascii').lower()
        if (
            parsed.scheme != 'https'
            or parsed.username is not None
            or parsed.password is not None
            or parsed.port not in (443, None)
            or not re.fullmatch(r'[a-z0-9.-]+\.[a-z]{2,63}', host)
            or belongs(host, ('localhost', 'local', 'lan', 'internal', 'home.arpa', 'ts.net', 'onion'))
            or '..' in host
        ):
            raise SourceError(BLOCKED)
        if not internal and any(
            re.search(r'token|pass|auth|secret|signature|session|api.?key|ticket|^key$|^sig$', k, re.I)
            for k, _ in parse_qsl(parsed.query, keep_blank_values=True)
        ):
            raise SourceError(BLOCKED)
        target = quote(parsed.path or '/', safe="/%:@!$&'()*+,;=-._~")
        if parsed.query:
            target += '?' + quote(parsed.query, safe='&=/%+?@:,;!-._~')
        return host, target
    except (ValueError, UnicodeError):
        raise SourceError(BLOCKED) from None


def public_ip(host):
    addresses = socket.getaddrinfo(host, 443, type=socket.SOCK_STREAM)
    ips = {ipaddress.ip_address(a[4][0]) for a in addresses}
    if not ips or any(
        not ip.is_global
        or ip.is_multicast
        or ip.is_reserved
        or (ip.version == 6 and (ip.ipv4_mapped or ip.sixtofour or ip.teredo))
        for ip in ips
    ):
        raise SourceError(BLOCKED)
    return str(min(ips, key=lambda a: a.version))


class PinnedHTTPS(http.client.HTTPSConnection):
    def connect(self):
        # Resolve once per hop, bind to the checked public IP and verify TLS against the actual host.
        ip = public_ip(self.host)
        raw = socket.create_connection((ip, self.port), timeout=self.timeout)
        try:
            self.sock = self._context.wrap_socket(raw, server_hostname=self.host)
        except Exception:
            raw.close()
            raise


class PublicHTTP:
    def __init__(self, budget=240 * MIB):
        self.remaining = budget
        self.context = None

    def read(self, url, limit, *, destination=None, internal=False):
        if self.remaining <= 0:
            raise SourceError(BUDGET)
        if self.context is None:
            self.context = ssl.create_default_context()
        deadline = time.monotonic() + (40 if destination else 15)
        try:
            for _ in range(4):
                host, target = safe_target(url, internal=internal)
                conn = PinnedHTTPS(host, timeout=7, context=self.context)
                try:
                    conn.request(
                        'GET',
                        target,
                        headers={
                            'User-Agent': 'Mozilla/5.0 (Macintosh; Mac OS X) AtlasInbox/2',
                            'Accept-Encoding': 'identity',
                            'Connection': 'close',
                        },
                    )
                    with conn.getresponse() as res:
                        if res.status in (301, 302, 303, 307, 308) and res.getheader('Location'):
                            url = urljoin(url, res.getheader('Location'))
                            if time.monotonic() > deadline:
                                break
                            continue
                        if (
                            res.status != 200
                            or res.getheader('Content-Encoding', 'identity').lower() != 'identity'
                        ):
                            raise SourceError(MISSING)
                        size = int(res.getheader('Content-Length', '0'))
                        if size > min(self.remaining, limit):
                            raise SourceError(BUDGET)
                        output = destination.open('wb') if destination else None
                        data, count = bytearray(), 0
                        try:
                            while True:
                                if time.monotonic() > deadline:
                                    raise SourceError('Serwer nie zdążył odpowiedzieć. Zachowano link.')
                                block = res.read1(min(65536, limit - count + 1, self.remaining + 1))
                                if not block:
                                    break
                                count += len(block)
                                self.remaining -= len(block)
                                if count > limit or self.remaining < 0:
                                    raise SourceError(BUDGET)
                                if output:
                                    output.write(block)
                                else:
                                    data.extend(block)
                            if not count or (size and count != size):
                                raise SourceError(MISSING)
                            return bytes(data), url, res.getheader('Content-Type', '')
                        finally:
                            if output:
                                output.close()
                finally:
                    conn.close()
        except (OSError, ValueError, http.client.HTTPException, UnicodeError):
            raise SourceError('Nie udało się odczytać publicznego źródła. Zachowano link.') from None
        raise SourceError(MISSING)


@dataclass
class Asset:
    key: str
    kind: str
    urls: list
    fields: dict
    single: bool = True
    generic: bool = False
    duration: float = 0

    @property
    def marker(self):
        return hashlib.sha256(self.key.encode()).hexdigest()[:16]

    def filename(self, extension):
        # Do not let a remote title choose a directory, extension, hidden file or bidi override.
        original = self.fields.get('context') or ''
        original = re.sub(r'https?://\S+', ' ', unicodedata.normalize('NFC', original))
        title = ' '.join(re.findall(r'[^\W_]+', original)[:8])[:54].strip()
        author = self.fields.get('author') or urlsplit(self.fields['source_url']).hostname or 'Atlas'
        author = ''.join(re.findall(r'[\w@.-]+', author))[:26].strip('.-') or 'Atlas'
        parts = [author, title, self.marker] if title else [author, self.marker]
        while len(' · '.join(parts).encode('utf-8')) > 220:
            parts[1] = parts[1][:-1]
        return ' · '.join(parts) + extension


@dataclass
class Resolution:
    assets: list
    knowledge: bool = False
    text: str = ''
    issue: str = ''


def caption(card, original=None, quote_url=None):
    original = original or {}
    handle = (original.get('user') or {}).get('screen_name') or ''
    author = ('@' + handle if handle else '') or card.get('author')
    fields = {'source_url': quote_url or card['url']}
    if author:
        fields['author'] = author
    parts = []
    for value in (original.get('text'), card.get('link_description'), card.get('context')):
        if value and value.strip() and value.strip() not in (v.strip() for v in parts):
            if parts and quote_url and card.get('author') and len(parts) == 1:
                parts.append(card['author'] + '\n' + value)
            else:
                parts.append(value)
    if parts:
        fields['context'] = '\n\n'.join(parts)
    if quote_url and quote_url != card['url']:
        fields['source_urls'] = [{'url': card['url'], 'label': card.get('author') or 'Zapisany wpis'}]
    return fields


def valid_media(url, host):
    if safe_target(url, internal=True)[0] != host:
        raise SourceError(BLOCKED)
    return url


def photo_urls(url):
    valid_media(url, 'pbs.twimg.com')
    path = urlsplit(url).path
    name = Path(path).stem
    ext = Path(path).suffix.lower().lstrip('.')
    if not re.fullmatch(r'[\w-]+', name) or ext not in ('jpg', 'png', 'jpeg', 'webp'):
        raise SourceError(MISSING)
    return ['https://pbs.twimg.com' + path.rsplit('.', 1)[0] + '?format=' + ext + '&name=orig', url]


def rank_clip(variant):
    match = re.search(r'/(\d{2,5})x(\d{2,5})/', variant['url'])
    edge = max(map(int, match.groups())) if match else 0
    return (edge <= 1920, -edge if edge > 1920 else variant.get('bitrate') or edge)


def from_x(card, net, sid):
    url = 'https://cdn.syndication.twimg.com/tweet-result?id=' + sid + '&lang=en&token=abc'
    body, final, _ = net.read(url, 3 * MIB, internal=True)
    valid_media(final, 'cdn.syndication.twimg.com')
    post = json.loads(body)
    if post.get('id_str') != sid:
        raise SourceError(MISSING)
    original, quoted = post, None
    if not post.get('mediaDetails') and (post.get('quoted_tweet') or {}).get('mediaDetails'):
        original = post['quoted_tweet']
        handle = original['user']['screen_name']
        if not re.fullmatch(r'[a-zA-Z0-9_]{1,30}', handle) or not re.fullmatch(
            r'\d{1,24}', original['id_str']
        ):
            raise SourceError(MISSING)
        quoted = 'https://x.com/' + handle + '/status/' + original['id_str']
    media = original.get('mediaDetails') or []
    if not media:
        binding = ((original.get('card') or {}).get('binding_values') or {}).get('unified_card')
        if binding:
            media = list(json.loads(binding['string_value'])['media_entities'].values())
    fields = caption(card, original, quoted)
    text = fields.get('context', '')
    described = len(re.sub(r'https?://\S+|\s+', '', text)) >= 18
    if not media:
        if described and 'broadcast_id' in ((original.get('card') or {}).get('binding_values') or {}):
            return Resolution([], knowledge=True, text=text)
        raise SourceError(MISSING)
    result = Resolution([], text=text)
    for entry in media[:10]:
        if entry['type'] == 'photo':
            urls = photo_urls(entry['media_url_https'])
            key = 'x-photo-' + Path(urlsplit(urls[-1]).path).stem
            a = Asset(key, 'image', urls, fields)
        elif entry['type'] in ('video', 'animated_gif'):
            info = entry['video_info']
            duration = float(info.get('duration_millis') or 0) / 1000
            if duration > 600:
                if described or re.search(
                    r'lecture|talk\b|webinar|masterclass|workshop|tutorial|interview|podcast|lesson|course|wykład|warsztat|kurs|szkolenie',
                    text,
                    re.I,
                ):
                    result.knowledge = True
                else:
                    result.issue = 'Film ma ponad 10 minut. Sprawdź źródło.'
                continue
            variants = [v for v in info['variants'] if v.get('content_type') == 'video/mp4']
            urls = [
                valid_media(v['url'], 'video.twimg.com')
                for v in sorted(variants, key=rank_clip, reverse=True)
            ]
            if not urls:
                result.issue = MISSING
                continue
            ids = {
                m[1]
                for u in urls
                if (m := re.search(r'/(?:ext_tw_video|amplify_video|tweet_video)/(\d+)/', u))
            }
            key = 'x-video-' + (next(iter(ids)) if len(ids) == 1 else Path(urlsplit(urls[0]).path).stem)
            a = Asset(key, 'video', urls, fields, duration=duration)
        else:
            result.issue = MISSING
            continue
        a.single = len(media) == 1
        result.assets.append(a)
    if len(media) > 10:
        result.issue = 'Sprawdź pozostałe załączniki.'
    if not result.assets and not result.knowledge:
        raise SourceError(result.issue or MISSING)
    return result


class PublicPage(HTMLParser):
    def __init__(self):
        super().__init__()
        self.images, self.movies, self.graph, self.videos = [], [], [], 0

    def handle_starttag(self, name, attrs):
        d = dict(attrs)
        if name == 'video':
            self.videos += 1
        if name in ('video', 'source') and self.videos and d.get('src'):
            self.movies.append(d['src'])
        if name == 'meta' and d.get('content'):
            prop = (d.get('property') or d.get('name') or '').lower()
            if prop in ('og:video', 'og:video:url', 'og:video:secure_url', 'twitter:player:stream'):
                self.graph.append(d['content'])
            if prop in (
                'og:image',
                'og:image:url',
                'og:image:secure_url',
                'twitter:image',
                'twitter:image:src',
            ):
                self.images.append(d['content'])

    def handle_endtag(self, name):
        if name == 'video' and self.videos:
            self.videos -= 1


def web(card, net, host):
    url = card['url']
    parts = urlsplit(url)
    if host in POST_HOSTS:
        raise SourceError(MISSING)
    if belongs(host, ('youtube.com', 'youtu.be', 'vimeo.com')):
        text = ' '.join(str(card.get(k) or '') for k in ('name', 'link_description', 'context'))
        if re.search(
            r'lecture|talk\b|webinar|masterclass|workshop|tutorial|interview|podcast|lesson|course|'
            r'how to\b|wykład|warsztat|kurs|szkolenie|poradnik',
            text,
            re.I,
        ):
            return Resolution([], knowledge=True, text=text)
        raise SourceError('Brak publicznego pliku i jednoznacznego tematu nagrania.')
    direct = parts.path.lower().endswith(MEDIA_SUFFIXES)
    social = belongs(host, SOCIAL_HOSTS)
    if direct:
        kind = 'video' if parts.path.lower().endswith(('.mp4', '.mov')) else 'image'
        return Resolution([Asset(url, kind, [url], caption(card))])
    if not social and (
        parts.query
        or not re.fullmatch(r'/[a-zA-Z0-9_./%~-]*', parts.path or '/')
        or re.search(
            r'(?:login|logout|confirm|subscribe|delete|reset|invite|activate|verify|oauth|account|private|admin)',
            parts.path,
            re.I,
        )
    ):
        raise SourceError(BLOCKED)
    if social and not (belongs(host, ('pin.it',)) or re.search(r'^/(p|reels?|pin)/[\w-]+/?$', parts.path)):
        raise SourceError(BLOCKED)
    body, base, mime = net.read(url.split('?')[0] if social else url, 3 * MIB)
    if 'html' not in mime.lower():
        raise SourceError(MISSING)
    source = body.decode('utf-8', 'replace')
    page = PublicPage()
    page.feed(source)
    if re.search(
        r'(log in to continue|login to continue|sign in to view|zaloguj się, aby|private account|this page isn.t available)',
        source[:24000],
        re.I,
    ):
        raise SourceError(MISSING)
    urls = page.graph or page.movies
    clips = [u for u in urls if urlsplit(u).path.lower().endswith(('.mp4', '.mov'))]
    if clips:
        kind, candidates = 'video', clips
        if len(set(clips)) > 1 and not page.graph:
            # Several unrelated embedded movies don't identify one primary subject.
            ids = {m[1] for u in clips if (m := re.search(r'/(\d{8,})/vid/', u))}
            if len(ids) != 1 or any('/' + next(iter(ids)) + '/' not in u for u in clips):
                raise SourceError('Kilka filmów na stronie. Wybierz właściwy ręcznie.')
    elif page.images and not page.graph and '/reel' not in parts.path:
        kind, candidates = 'image', page.images
    else:
        raise SourceError(MISSING)
    out = []
    for u in candidates:
        target = urljoin(base, u)
        domain, path = safe_target(target, internal=True)
        if re.search(r'logo|favicon|avatar|profile_pic|placeholder|default[-_]|/icon[s]?/', path, re.I):
            continue
        if social and not belongs(domain, ('cdninstagram.com', 'fbcdn.net', 'pinimg.com', 'instagram.com')):
            continue
        if target not in out:
            out.append(target)
    if not out:
        raise SourceError(MISSING)
    # A social card can expose a cover without the rest of the gallery.
    issue = 'Sprawdź komplet zdjęć w galerii.' if social and kind == 'image' else ''
    return Resolution(
        [Asset(out[0].split('?')[0], kind, out[:4], caption(card), generic=True)], issue=issue
    )


def resolve(card, net):
    try:
        host, _ = safe_target(card['url'])
        status = x_status(card['url'])
        return from_x(card, net, status) if status else web(card, net, host)
    except (KeyError, ValueError, TypeError, IndexError, AttributeError, RecursionError, OverflowError):
        raise SourceError(MISSING) from None


def sha(path):
    with open(path, 'rb') as f:
        return hashlib.file_digest(f, 'sha256').hexdigest()


def content_type(path):
    with path.open('rb') as f:
        head = f.read(48)
    if head.startswith(b'\xff\xd8\xff'):
        return 'image', '.jpg'
    if head.startswith(b'\x89PNG\r\n\x1a\n'):
        return 'image', '.png'
    if head.startswith((b'GIF89a', b'GIF87a')):
        return 'gif', '.gif'
    if head[:4] == b'RIFF' and head[8:12] == b'WEBP':
        return 'image', '.webp'
    if head[4:8] == b'ftyp' and head[8:12] in (b'isom', b'iso2', b'mp41', b'mp42', b'avc1', b'qt  '):
        return 'video', '.mov' if head[8:12] == b'qt  ' else '.mp4'
    raise SourceError('Pobrana treść nie jest obsługiwanym obrazem ani filmem.')


def stage_asset(asset, net, directory):
    directory.mkdir(mode=0o700, parents=True, exist_ok=True)
    tmp = directory / (asset.marker + '.part')
    error = MISSING
    # Prefer a display-sized clip. Keep the highest resolution as a fallback
    # when the other variants have expired or are no longer available.
    choices = list(dict.fromkeys(asset.urls[:2] + asset.urls[-1:]))
    for url in choices:
        try:
            data, _, _ = net.read(
                url, MAX_VIDEO if asset.kind == 'video' else MAX_IMAGE, destination=tmp, internal=True
            )
            if data:
                tmp.write_bytes(data)
            kind, extension = content_type(tmp)
            if kind != asset.kind and not (kind == 'gif' and asset.kind == 'image'):
                raise SourceError(MISSING)
            # Unique, stable key makes a crash after import distinguishable from a user's same-source item.
            path = directory / asset.filename(extension)
            tmp.replace(path)
            return path
        except SourceError as exc:
            error = str(exc)
        finally:
            tmp.unlink(missing_ok=True)
    raise SourceError(error)


class Catalog:
    """Only active files. A post URL alone cannot establish that all carousel slides are present."""

    def __init__(self, items):
        self.hashes, self.names, self.posts, self.links = {}, {}, {}, {}
        for row in items:
            self.add(row)

    def add(self, row):
        if row.get('kind') not in ('image', 'video', 'gif') or row.get('original_available') is False:
            return
        kind = 'image' if row['kind'] == 'gif' else row['kind']
        if row.get('content_hash'):
            self.hashes[row['content_hash']] = row
        stem = Path(row.get('name') or '').stem
        if stem:
            self.names[kind, stem] = row
            if match := re.search(r' · ([a-f0-9]{16})$', stem):
                self.names[kind, 'Atlas-' + match[1]] = row
        for url in [row.get('source_url')] + [s.get('url') for s in row.get('source_urls', [])]:
            if url:
                self.links[kind, url] = row
                if status := x_status(url):
                    self.posts[kind, status] = row

    def find(self, asset):
        if hit := self.names.get((asset.kind, 'Atlas-' + asset.marker)):
            return hit
        for url in asset.urls:
            if hit := self.links.get((asset.kind, url)):
                return hit
            if asset.key.startswith('x-'):
                name = Path(urlsplit(url).path).stem
                if len(name) >= 8 and (hit := self.names.get((asset.kind, name))):
                    return hit
        sid = x_status(asset.fields.get('source_url'))
        if sid and asset.single:
            return self.posts.get((asset.kind, sid))
        return None
