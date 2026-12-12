"""Read the pinned local configuration. Only invoked by an explicit launch of the Mac app."""

import json
import os
import sys
import time
from pathlib import Path

# Started with python -I -B -S. Only our signed Resources directory precedes the standard library.
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from atlas_inbox.engine import Busy, InboxClient, run
from atlas_inbox.media import local_vision
from atlas_inbox.review.core import ReviewError, load_policy, now, read_json, write_json
from atlas_inbox.sources import PublicHTTP

RESOURCES = Path(__file__).resolve().parents[1]
SUPPORT = Path.home() / 'Library/Application Support/Atlas Inbox Sorter'


def emit(**payload):
    print(json.dumps(payload, ensure_ascii=False), flush=True)


def pretty_error(exc):
    error = str(exc)
    if 'Wrong open' in error or 'read-only' in error or 'Wrong frozen' in error:
        return 'Wybierz w Atlasie powiązaną bibliotekę z możliwością zapisu.'
    if 'MCP' in error or 'connection' in error or 'HTTP error' in error:
        return 'Sprawdź, czy Atlas działa i lokalny serwer MCP jest włączony.'
    if 'Smart folder' in error or 'collection' in error.lower() or 'taxonomy' in error.lower():
        return 'Sprawdź kolekcje, widoki i ustawienia biblioteki.'
    if 'model' in error.lower() or 'helper' in error.lower() or 'classifier' in error.lower():
        return 'Sprawdź dostępność lokalnego modelu obrazu Atlasu.'
    if 'video tools' in error:
        return 'Brakuje lokalnego narzędzia do odczytu filmów.'
    if any(w in error.lower() for w in ('frozen', 'drift', 'changed', 'checkpoint', 'receipt')):
        return 'Materiał lub ustawienia zmieniły się podczas pracy. Sprawdź raport.'
    return 'Przerwano zapis. Ponowne otwarcie sprawdzi, gdzie wznowić pracę.'


def main():
    os.umask(0o077)
    os.nice(8)
    history = SUPPORT / 'history'
    try:
        binding = read_json(SUPPORT / 'binding.json')
        policy = load_policy()
        if not binding.get('views') or set(binding['views']) != set(policy['data']['views'].values()):
            raise ReviewError('Smart folder setup missing.')
        client = InboxClient(binding['boards'])
        deadline = time.monotonic() + 14
        while True:
            try:
                client.call('library_info')
                break
            except ReviewError as exc:
                if time.monotonic() >= deadline or not any(
                    k in str(exc) for k in ('connection', 'token file')
                ):
                    raise
                emit(status='progress', message='Czekam na Atlas', count=0, total=0)
                time.sleep(0.5)

        def progress(message, count, total):
            emit(status='progress', message=message, count=count, total=total)

        with local_vision(RESOURCES.parent / 'MacOS' / 'AtlasFeatures', SUPPORT / 'model') as vision:
            result = run(client, policy, binding, history, vision, PublicHTTP(), progress)
        emit(**result)
        return 0
    except Busy:
        emit(status='busy')
        return 0
    except Exception as exc:
        # Keep errors outside the user's library. No MCP tokens, response bodies or tracebacks.
        message = (
            pretty_error(exc)
            if isinstance(exc, ReviewError)
            else 'Sprawdź lokalne pliki skrótu i dostęp do Atlasu.'
        )
        debug = str(exc).split('\n')[0][:140] if isinstance(exc, ReviewError) else type(exc).__name__
        report = history / 'Problem.txt'
        try:
            history.mkdir(parents=True, mode=0o700, exist_ok=True)
            report.write_text(
                'Atlas Inbox Sorter\n'
                + now()
                + '\n\n'
                + message
                + '\n\n'
                + debug
                + '\n\n'
                + (
                    'Zachowano przerwaną partię. Nie usuwaj potwierdzeń.\n'
                    if (history / 'active.json').is_file()
                    else 'Brak oczekującej partii do wznowienia.\n'
                )
            )
            write_json(history / 'last-error.json', {'time': now(), 'message': message, 'type': debug})
        except OSError:
            pass
        emit(status='error', message=message, report=str(report) if report.is_file() else '')
        return 1


if __name__ == '__main__':
    if RESOURCES.name != 'Resources' or RESOURCES.parent.name != 'Contents':
        sys.exit('This entry point belongs to the macOS app. Try python3 -m examples.stamp_album instead.')
    sys.exit(main())
