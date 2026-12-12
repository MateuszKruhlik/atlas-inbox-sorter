"""Small stateless MCP HTTP client. Tokens never enter artifacts or errors."""

import json
import os
from pathlib import Path
from urllib.error import HTTPError, URLError
from urllib.parse import urlsplit
from urllib.request import HTTPRedirectHandler, ProxyHandler, Request, build_opener


class ReviewError(Exception):
    """A safe, actionable workflow error."""


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


class AtlasClient:
    ACKNOWLEDGED = {'add_tags', 'add_to_collection', 'remove_from_collection'}
    ALLOWED = {
        'library_info',
        'list_tags',
        'list_collections',
        'list_smart_folders',
        'search_items',
        'get_item',
        'add_tags',
        'add_to_collection',
        'remove_from_collection',
    }

    def __init__(self, endpoint='http://127.0.0.1:50473/mcp', token_file=None):
        url = urlsplit(endpoint)
        if (
            url.scheme != 'http'
            or url.hostname not in {'127.0.0.1', 'localhost'}
            or url.username
            or url.password
            or url.query
            or url.fragment
        ):
            raise ReviewError(
                'MCP endpoint must be HTTP on localhost or 127.0.0.1, without credentials/query/fragment.'
            )
        self.endpoint = endpoint
        self.token_file = Path(
            token_file
            or os.environ.get('ATLAS_MCP_TOKEN_FILE')
            or Path.home() / 'Library/Application Support/Atlas/.mcp-token'
        )
        # Do not send a bearer through an environment proxy or follow a redirect.
        self.opener = build_opener(ProxyHandler({}), NoRedirect())

    def call(self, name, arguments=None):
        if name not in self.ALLOWED:
            raise ReviewError('Unsupported Atlas tool.')
        try:
            token = self.token_file.read_text().strip()
        except OSError:
            raise ReviewError('Cannot read Atlas MCP token file.') from None
        if not token:
            raise ReviewError('Atlas MCP token file is empty.')
        payload = {
            'jsonrpc': '2.0',
            'id': 1,
            'method': 'tools/call',
            'params': {'name': name, 'arguments': arguments or {}},
        }
        try:
            request = Request(
                self.endpoint,
                data=json.dumps(payload).encode(),
                headers={
                    'Content-Type': 'application/json',
                    'Accept': 'application/json, text/event-stream',
                    'Authorization': 'Bearer ' + token,
                },
            )
            with self.opener.open(request, timeout=45) as response:
                raw = response.read().decode('utf-8')
        except HTTPError as error:
            status = error.code
            error.close()
            raise ReviewError('Atlas HTTP error (status %s); response omitted.' % status) from None
        except (URLError, OSError, ValueError):
            raise ReviewError('Atlas connection failed; details omitted.') from None
        try:
            if raw.lstrip().startswith(('event:', 'data:')):
                raw = '\n'.join(line[5:].strip() for line in raw.splitlines() if line.startswith('data:'))
            envelope = json.loads(raw)
            if 'error' in envelope:
                raise ReviewError('Atlas JSON-RPC error; response omitted.')
            result = envelope['result']
            if result.get('isError'):
                raise ReviewError('Atlas tool %s failed; response omitted.' % name)
            if name in self.ACKNOWLEDGED:
                # A mutation may return prose. Actual success is established by get_item readback.
                return {'acknowledged': True}
            if isinstance(result.get('structuredContent'), dict):
                return result['structuredContent']
            content = '\n'.join(
                block['text'] for block in result.get('content', []) if block.get('type') == 'text'
            )
            decoded = json.loads(content)
            if not isinstance(decoded, dict):
                raise ValueError('Expected an object')
            return decoded
        except (KeyError, TypeError, ValueError):
            raise ReviewError('Invalid Atlas JSON response; content omitted.') from None
