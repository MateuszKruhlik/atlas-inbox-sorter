"""Small synthetic policy for engine tests; never a production fallback."""


def policy_data():
    groups = {
        'Topics': ['ui', 'ai-tools'],
        'Features': ['layout'],
        'Knowledge': ['learning', 'tutorial'],
        'Review': ['review'],
        'Platform': ['website', 'mobile-app'],
        'Patterns': ['forms', 'checkout', 'paywall'],
        'Status': ['production', 'concept'],
    }
    return {
        'version': 'synthetic-engine-fixture/v1',
        'groups': groups,
        'definitions': {tag: 'Synthetic test tag.' for tags in groups.values() for tag in tags},
        'exclusive_groups': ['Platform', 'Status'],
        'implications': {
            'website': ['ui'],
            'mobile-app': ['ui'],
            'forms': ['ui'],
            'checkout': ['ui'],
            'paywall': ['ui'],
            'tutorial': ['learning'],
        },
        'collections': {
            'inbox': 'Inbox',
            'references': 'Referencje',
            'knowledge': 'Nauka i narzędzia',
            'review': 'Do przejrzenia',
        },
        'review_tag': 'review',
        'max_patterns': 2,
    }
