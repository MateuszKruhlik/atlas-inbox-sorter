import unittest

from atlas_inbox.classifier import decide, features, terms
from tests.policy_fixture import policy_data

BOARDS = {'inbox': 'in', 'knowledge': 'kn', 'references': 'ref', 'review': 're'}


def policy():
    d = policy_data()
    d['groups']['Topics'] += [
        'branding',
        '3d',
        'hardware',
        'illustration',
        'graphic-design',
        'photography',
        'architecture',
        'ux',
    ]
    d['groups']['Features'] += ['motion', 'typography', 'data-viz', 'color', 'texture']
    d['groups']['Platform'] += ['web-app', 'desktop-app']
    d['implications'].update({'web-app': ['ui'], 'desktop-app': ['ui']})
    d['definitions'] = {t: 'Synthetic test tag.' for tags in d['groups'].values() for t in tags}
    return {'data': d}


def classify(caption='', scores=None, kind='image', tags=None, **extra):
    native = {
        'kind': kind,
        'tags': tags or [],
        'collections': [{'id': 'in', 'name': 'Inbox'}],
        'context': caption,
    }
    evidence = {
        'paths': ['/sample.jpg'],
        'observations': ['Test.'],
        'scores': {'references': 0.95, **(scores or {})},
        **extra,
    }
    return decide(native, evidence, policy(), BOARDS)


class TestClassification(unittest.TestCase):
    def test_mp4_alone_is_not_motion(self):
        for scores in ({'ui': 0.9}, {'motion': 0.95, 'ui': 0.8}):
            self.assertNotIn('motion', classify('', scores, 'video')['final_tags'])
        self.assertIn(
            'motion',
            classify(
                'Microinteraction and transition', {'ui': 0.86, 'motion': 0.49}, 'video', changed=True
            )['final_tags'],
        )

    def test_website_wins_over_mockup_and_implies_ui(self):
        out = classify('New landing page for an iOS app', {'mobile-app': 0.76, 'website': 0.43})
        self.assertEqual(out['final_tags'], ['ui', 'website'])
        out = classify('Phone mockup by the ocean', {'mobile-app': 0.86, 'graphic-design': 0.82})
        self.assertNotIn('mobile-app', out['final_tags'])

    def test_web_app_needs_some_client_evidence(self):
        self.assertNotIn('web-app', classify('dashboard', {'ui': 0.92, 'web-app': 0.53})['final_tags'])
        self.assertIn(
            'web-app', classify('Web app. Browser-based editor for teams', {'ui': 0.72})['final_tags']
        )
        self.assertIn('mobile-app', classify('iOS app for runners', {'ui': 0.76})['final_tags'])

    def test_no_useless_scope_or_status_guesses(self):
        out = classify('Keyboard', {'hardware': 0.77, 'texture': 0.78, 'component': 0.93, 'production': 1})
        self.assertEqual(out['final_tags'], ['hardware', 'texture'])
        self.assertTrue(out['roles']['visual_reference'])

    def test_tutorial_is_knowledge_and_can_also_be_visual(self):
        out = classify('Step-by-step tutorial about typography', {'typography': 0.77, 'knowledge': 0.76})
        self.assertTrue(out['roles']['knowledge'] and out['roles']['visual_reference'])
        self.assertTrue({'typography', 'tutorial', 'learning'} <= set(out['final_tags']))

    def test_registration_screens_are_not_promo_sites(self):
        for text in ('Clean login page designs', 'Set up your account', 'Configure your membership'):
            self.assertNotIn('website', classify(text, {'ui': 0.95, 'website': 0.82})['final_tags'])
        self.assertIn(
            'web-app', classify('Sign up', {'ui': 0.92, 'website': 0.65}, browser=True)['final_tags']
        )
        self.assertNotIn(
            'website', classify('Proposal', {'ui': 0.45, 'website': 0.23}, text='website')['final_tags']
        )

    def test_recorded_interaction_is_supported_by_frames_and_description(self):
        result = classify('New control interface', {'ui': 0.8, 'motion': 0.43}, 'video', changed=True)
        self.assertIn('motion', result['final_tags'])
        result = classify(
            'App Store launch and purchase flow with a phone mockup',
            {'ui': 0.92, 'mobile-app': 0.65, 'motion': 0.5},
            'video',
            changed=True,
        )
        self.assertTrue({'mobile-app', 'ui', 'motion'} <= set(result['final_tags']))

    def test_does_not_assume_knowledge_just_because_a_video_is_on_youtube(self):
        self.assertNotIn('learning', classify('Holiday', {'ui': 0.4}, 'link')['final_tags'])

    def test_text_geometry_supports_layout_and_type_without_tagging_body_copy(self):
        scores = {'typography': 0.32, 'layout': 0.30, 'graphic-design': 0.67}
        regular = [(i * 0.17, 0.2, 0.14, 0.016) for i in range(5)]
        body = classify(scores=scores, boxes=regular)
        self.assertNotIn('typography', body['final_tags'])
        self.assertNotIn('layout', body['final_tags'])
        poster = [(0.05, 0.75, 0.7, 0.14)] + [(0.05, 0.63 - i * 0.09, 0.3, 0.025) for i in range(5)]
        out = classify(scores=scores, boxes=poster)
        self.assertTrue({'layout', 'typography'} <= set(out['final_tags']))

    def test_showcase_of_ai_tool_is_not_automatically_a_lesson(self):
        out = classify('Agent workspace UI', {'ui': 0.8, 'knowledge': 0.53, 'ai-tools': 0.67})
        self.assertFalse(out['roles']['knowledge'])
        out = classify('From shapes to a final design in 4 steps', {'ui': 0.88})
        self.assertTrue(out['roles']['knowledge'])
        self.assertIn('tutorial', out['final_tags'])

    def test_human_choices_are_preserved(self):
        out = classify('Mobile app', {'mobile-app': 0.9, 'ui': 0.8}, tags=['website', 'ui', 'concept'])
        self.assertTrue({'website', 'concept'} <= set(out['final_tags']))
        self.assertNotIn('mobile-app', out['final_tags'])
        out = classify(scores={'ui': 0.8}, tags=['poster-1980'])
        self.assertEqual(out['final_tags'], ['poster-1980', 'review'])
        self.assertTrue(out['roles']['needs_review'])

    def test_no_unreadable_or_unclassifiable_asset_in_references(self):
        for extra in ({'paths': [], 'issue': 'Brak pliku.'}, {'scores': {'references': 0.3}}):
            out = classify(**extra)
            self.assertEqual(out['final_tags'], ['review'])
            self.assertFalse(out['roles']['visual_reference'])
            self.assertTrue(out['roles']['needs_review'])

    def test_learning_link_is_filed_with_evidence_and_no_fake_reference(self):
        out = classify(
            'A full tutorial about design', kind='link', knowledge=True, scores={'references': 0}
        )
        self.assertTrue(out['roles']['knowledge'])
        self.assertFalse(out['roles']['visual_reference'])
        self.assertNotIn('review', out['final_tags'])

    def test_training_features_exclude_tracking_and_handles(self):
        self.assertEqual(terms('Product design @someone https://example.com/abc'), terms('Product design'))
        self.assertEqual(len(features({'kind': 'image', 'height': 0})), 4)
