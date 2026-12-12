"""Small, atomic intentions while working. Keep the standard full receipts at completion."""

import copy
import shutil

from atlas_inbox.review.core import ReviewError, digest, normalized, read_json, write_json


class Journal:
    """A pointer commits a prefix of immutable verified operations for this exact batch.

    A crash between writing event N and moving the pointer leaves N uncommitted.
    The previous pointer still has the intention; Atlas readback determines whether
    N should be recorded again or retried. No operation is repeated just from disk.
    """

    def __init__(self, snapshot):
        self.base = {r['id']: r['native'] for r in snapshot['items']}
        self.count = 0
        self.head = None

    @staticmethod
    def _event(path, number):
        return path.parent / 'events' / ('%08d.json' % number)

    def load(self, path):
        data = read_json(path)
        if 'states' in data:
            # Standard checkpoint, written only after the entire batch has been read back.
            self.count = len(data['events'])
            return data
        count = data.get('count')
        if (
            data.get('format') != 'incremental-1'
            or type(count) is not int
            or count < 0
            or count > 6 * len(self.base)
        ):
            raise ReviewError('Invalid manual checkpoint.')
        current = copy.deepcopy(self.base)
        head = digest(data['binding'])
        events = []
        for n in range(1, count + 1):
            packet = read_json(self._event(path, n))
            event = packet.get('event', {})
            item = event.get('id')
            if (
                packet.get('previous') != head
                or event.get('sequence') != n
                or item not in current
                or not isinstance(event.get('after'), dict)
                or not isinstance(event.get('before'), dict)
                or normalized(current[item]) != normalized(event['before'])
                or event['after'].get('id') != item
            ):
                raise ReviewError('Invalid receipt chain.')
            head = digest(packet)
            current[item] = event['after']
            events.append(event)
        if data['head'] != head:
            raise ReviewError('Incomplete manual checkpoint.')
        self.count, self.head = count, head
        return {
            'schema_version': 1,
            'binding': data['binding'],
            'states': current,
            'events': events,
            'pending': data['pending'],
        }

    def save(self, path, state):
        if self.head is None:
            self.head = digest(state['binding'])
        count = len(state['events'])
        if count == self.count + 1:
            packet = {'previous': self.head, 'event': state['events'][-1]}
            write_json(self._event(path, count), packet)
            self.head = digest(packet)
            self.count = count
        if count != self.count:
            raise ReviewError('Unexpected receipt sequence.')
        write_json(
            path,
            {
                'format': 'incremental-1',
                'binding': state['binding'],
                'pending': state['pending'],
                'head': self.head,
                'count': count,
            },
        )

    def finish(self, path, state):
        if state['pending'] or len(state['events']) != self.count:
            raise ReviewError('Unfinished checkpoint.')
        write_json(path, state)
        shutil.rmtree(path.parent / 'events', ignore_errors=True)
