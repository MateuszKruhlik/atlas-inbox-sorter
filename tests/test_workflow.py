import copy
import json
import tempfile
import unittest
from pathlib import Path

from atlas_inbox.review.core import ReviewError, apply, audit, check, draft, load_policy, snapshot, validate
from tests.fakes import A, B, FakeAtlas, native
from tests.policy_fixture import policy_data


class WorkflowTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        policy_path = Path(self.tmp.name) / 'synthetic-policy.json'
        policy_path.write_text(json.dumps(policy_data()))
        self.policy = load_policy(policy_path)
        self.client = FakeAtlas()
        self.snap = snapshot(self.client, self.policy)
        self.plan = draft(self.snap)
        row = self.plan['items'][0]
        row.update(reviewed=True, final_tags=['ui', 'layout'], reason_pl='Obejrzano układ i hierarchię.')
        row['roles']['visual_reference'] = True
        self.evidence_path = Path(self.tmp.name) / 'thumbnail.jpg'
        self.evidence_path.write_bytes(b'local visual evidence fixture')
        row['evidence'] = {
            'paths': [str(self.evidence_path)],
            'observations': ['Widoczny układ elementów.'],
        }

    def run_apply(self):
        return apply(self.client, self.policy, self.snap, self.plan, Path(self.tmp.name))

    def test_draft_is_explicitly_unreviewed_and_has_no_keyword_classification(self):
        plan = draft(self.snap)
        self.assertFalse(plan['items'][0]['reviewed'])
        self.assertEqual(plan['items'][0]['final_tags'], [])
        self.assertTrue(validate(self.snap, plan, self.policy))

    def test_id_bounds_duplicates_and_all_scope_are_rejected(self):
        for mutation in ['foreign', 'duplicate', 'missing', 'all']:
            with self.subTest(mutation=mutation):
                s, p = copy.deepcopy(self.snap), copy.deepcopy(self.plan)
                if mutation == 'foreign':
                    p['items'][0]['id'] = B
                if mutation == 'duplicate':
                    p['items'].append(copy.deepcopy(p['items'][0]))
                if mutation == 'missing':
                    p['items'] = []
                if mutation == 'all':
                    s['scope'] = 'all'
                self.assertTrue(validate(s, p, self.policy))

    def test_existing_tag_cannot_be_removed_by_a_plan(self):
        self.plan['items'][0]['final_tags'] = ['layout']
        with self.assertRaisesRegex(ReviewError, 'existing tags cannot be removed'):
            self.run_apply()
        self.assertFalse(self.client.writes)

    def test_vocabulary_cardinality_and_implications(self):
        for tags in [
            ['ui', 'unknown'],
            ['ui', 'website', 'mobile-app'],
            ['ui', 'tutorial'],
            ['ui', 'production', 'concept'],
            ['ui', 'forms', 'checkout', 'paywall'],
        ]:
            with self.subTest(tags=tags):
                self.plan['items'][0]['final_tags'] = tags
                self.assertTrue(validate(self.snap, self.plan, self.policy))

    def test_tutorial_with_documented_production_and_no_platform_is_legal(self):
        row = self.plan['items'][0]
        row['final_tags'] = ['ui', 'tutorial', 'learning', 'production']
        row['roles']['knowledge'] = True
        row['evidence']['production_source'] = {
            'url': 'https://example.org/product',
            'checked_at': '2026-10-30',
        }
        self.assertEqual(validate(self.snap, self.plan, self.policy), [])
        row['evidence']['production_source']['checked_at'] = 'tomorrow'
        self.assertTrue(validate(self.snap, self.plan, self.policy))

    def test_link_preview_fallback(self):
        self.client.items[A].pop('thumbnail_path')
        self.client.items[A].update(kind='link', preview_path='/link-preview.png')
        self.assertEqual(snapshot(self.client, self.policy)['items'][0]['visual_path'], '/link-preview.png')

    def test_drift_in_any_frozen_item_or_library_refuses_all_writes(self):
        for field, value in [('author', 'other'), ('tags', ['ux']), ('collections', [])]:
            with self.subTest(field=field):
                self.client.items[A] = native()
                self.client.items[A][field] = value
                with self.assertRaises(ReviewError):
                    self.run_apply()
                self.assertEqual(self.client.writes, [])
        self.client.items[A] = native()
        self.client.library['path'] = '/other'
        with self.assertRaises(ReviewError):
            self.run_apply()
        self.assertEqual(self.client.writes, [])

    def test_check_reads_frozen_targets_and_allows_new_arrivals(self):
        self.client.items[B] = native(B)
        self.assertTrue(check(self.client, self.policy, self.snap, self.plan)['valid'])
        self.client.items[A]['annotation'] = 'changed externally'
        self.assertFalse(check(self.client, self.policy, self.snap, self.plan)['valid'])
        self.assertEqual(self.client.writes, [])

    def test_other_frozen_item_drift_is_caught_before_first_write(self):
        self.client.items[B] = native(B)
        self.snap = snapshot(self.client, self.policy)
        self.plan = draft(self.snap)
        for row in self.plan['items']:
            row.update(reviewed=True, final_tags=['ui'], reason_pl='Sprawdzono obraz.')
            row['roles']['visual_reference'] = True
            row['evidence'] = {'paths': [str(self.evidence_path)], 'observations': ['Widoczne UI.']}
        self.client.items[B]['author'] = 'changed'
        with self.assertRaises(ReviewError):
            self.run_apply()
        self.assertEqual(self.client.writes, [])

    def test_pending_drift_in_unrelated_field_refuses_resume(self):
        self.client.fail_after_write = True
        with self.assertRaises(ReviewError):
            self.run_apply()
        self.client.items[A]['source_url'] = 'https://changed.example.org'
        with self.assertRaises(ReviewError):
            self.run_apply()
        self.assertEqual(len(self.client.writes), 1)

    def test_late_arrival_two_boards_and_old_memberships_preserved(self):
        self.client.items[B] = native(B)
        self.plan['items'][0]['roles']['knowledge'] = True
        result = self.run_apply()
        self.assertEqual(
            set(c['name'] for c in self.client.items[A]['collections']),
            {'Old', 'Referencje', 'Nauka i narzędzia'},
        )
        self.assertEqual(self.client.items[B], native(B))
        self.assertEqual(result['new_inbox_ids'], [B])
        self.assertTrue(result['metadata_preserved'])
        self.assertEqual(result['completed_batch_count'], 1)
        self.assertFalse(any(t == 'remove_from_collection' for t, a in self.client.writes))
        count = len(self.client.writes)
        self.run_apply()
        self.assertEqual(len(self.client.writes), count)

    def test_interruption_after_remote_write_resumes_without_duplicate(self):
        self.client.fail_after_write = True
        with self.assertRaises(ReviewError):
            self.run_apply()
        result = self.run_apply()
        self.assertEqual(result['completed_batch_count'], 1)
        self.assertEqual(sum(t == 'add_tags' for t, a in self.client.writes), 1)
        self.assertTrue((Path(self.tmp.name) / 'receipts.json').exists())

    def test_resume_rejects_edited_plan_and_unrelated_target_changes(self):
        self.client.fail_after_write = True
        with self.assertRaises(ReviewError):
            self.run_apply()
        self.plan['items'][0]['reason_pl'] = 'Different approved plan.'
        with self.assertRaises(ReviewError):
            self.run_apply()
        self.assertEqual(len(self.client.writes), 1)

    def test_interruption_after_filing_and_auto_inbox_removal_resumes(self):
        self.plan['items'][0]['final_tags'] = ['ui']
        self.client.fail_after_write = True
        with self.assertRaises(ReviewError):
            self.run_apply()
        self.assertNotIn('Inbox', [c['name'] for c in self.client.items[A]['collections']])
        self.assertEqual(self.run_apply()['completed_batch_count'], 1)
        self.assertEqual(len(self.client.writes), 1)
        receipt = json.loads((Path(self.tmp.name) / 'receipts.json').read_text())
        self.assertEqual(len(receipt['events']), 1)
        self.assertEqual(receipt['events'][0]['tool'], 'add_to_collection')

    def test_pending_operation_not_executed_can_be_retried(self):
        self.client.fail_before_write = True
        with self.assertRaises(ReviewError):
            self.run_apply()
        self.assertEqual(self.client.writes, [])
        self.assertEqual(self.run_apply()['completed_batch_count'], 1)
        self.assertEqual(sum(t == 'add_tags' for t, a in self.client.writes), 1)

    def test_metadata_edit_field_cannot_be_smuggled_into_plan(self):
        self.plan['items'][0]['source_url'] = 'https://other.example.org'
        with self.assertRaises(ReviewError):
            self.run_apply()
        self.assertEqual(self.client.writes, [])

    def test_actual_untagged_payload_omits_tags_and_apply_can_file_it(self):
        reviewed_row = copy.deepcopy(self.plan['items'][0])
        self.client.items[A].pop('tags')
        self.snap = snapshot(self.client, self.policy)
        self.assertNotIn('tags', self.snap['items'][0]['native'])
        self.plan = draft(self.snap)
        self.plan['items'][0] = reviewed_row
        report = self.run_apply()
        self.assertEqual(self.client.items[A]['tags'], ['layout', 'ui'])
        self.assertEqual(report['rollback']['items'][0]['original_tags'], [])
        self.assertTrue(report['metadata_preserved'])

    def test_missing_or_directory_evidence_path_is_rejected_before_writes(self):
        for path in [str(Path(self.tmp.name) / 'missing.jpg'), self.tmp.name]:
            with self.subTest(path=path):
                self.plan['items'][0]['evidence']['paths'] = [path]
                with self.assertRaises(ReviewError):
                    self.run_apply()
                self.assertEqual(self.client.writes, [])

    def test_unavailable_visual_can_be_filed_for_review_without_invented_path(self):
        row = self.plan['items'][0]
        row['roles'] = {'visual_reference': False, 'knowledge': False, 'needs_review': True}
        row['final_tags'] = ['ui', 'review']
        row['evidence'] = {
            'paths': [],
            'unavailable_reason': 'Link nie udostępnia czytelnego podglądu.',
            'observations': ['Brak thumbnail_path oraz preview_path; nie można ocenić obrazu.'],
        }
        self.assertEqual(validate(self.snap, self.plan, self.policy), [])
        self.assertEqual(self.run_apply()['completed_batch_count'], 1)

    def test_unavailable_exception_requires_review_role_and_explicit_reason(self):
        row = self.plan['items'][0]
        row['evidence'] = {
            'paths': [],
            'unavailable_reason': 'Nieczytelny materiał.',
            'observations': ['Nie można odczytać miniatury.'],
        }
        self.assertTrue(validate(self.snap, self.plan, self.policy))
        row['roles'] = {'visual_reference': False, 'knowledge': False, 'needs_review': True}
        row['final_tags'] = ['ui', 'review']
        row['evidence'].pop('unavailable_reason')
        self.assertTrue(validate(self.snap, self.plan, self.policy))

    def test_manual_inbox_fallback_only_when_board_present(self):
        self.client.auto_inbox = False
        self.run_apply()
        self.assertEqual(set(c['name'] for c in self.client.items[A]['collections']), {'Old', 'Referencje'})
        self.assertEqual(sum(t == 'remove_from_collection' for t, a in self.client.writes), 1)

    def test_unresolved_requires_review_tag_and_collection_role(self):
        row = self.plan['items'][0]
        row['roles'] = {'visual_reference': False, 'knowledge': False, 'needs_review': True}
        self.assertTrue(validate(self.snap, self.plan, self.policy))
        row['final_tags'] = ['ui', 'review']
        self.assertEqual(validate(self.snap, self.plan, self.policy), [])
        self.run_apply()
        self.assertIn('Do przejrzenia', [c['name'] for c in self.client.items[A]['collections']])

    def test_audit_is_structural_and_read_only(self):
        self.client.items[A]['tags'] = ['tutorial', 'website']
        report = audit(self.client, self.policy)
        self.assertTrue(report['violations'])
        self.assertEqual(self.client.writes, [])
        self.assertEqual(report['counts']['items'], 1)

    def test_untagged_inbox_is_pending_but_untagged_outside_is_violation(self):
        self.client.items[A]['tags'] = []
        report = audit(self.client, self.policy)
        self.assertEqual(report['counts']['untagged_inbox'], 1)
        self.assertTrue(report['warnings'])
        self.assertFalse(any(v.get('id') == A for v in report['violations']))
        self.client.items[A]['collections'] = [{'id': 'old', 'name': 'Old'}]
        report = audit(self.client, self.policy)
        self.assertEqual(report['counts']['untagged_outside_inbox'], 1)
        self.assertTrue(any(v.get('id') == A for v in report['violations']))

    def test_tutorial_requires_knowledge_filing_but_ai_tools_does_not_require_learning(self):
        row = self.plan['items'][0]
        row['final_tags'] = ['ui', 'tutorial', 'learning']
        self.assertTrue(validate(self.snap, self.plan, self.policy))
        row['roles']['knowledge'] = True
        self.assertEqual(validate(self.snap, self.plan, self.policy), [])
        row['final_tags'] = ['ui', 'ai-tools']
        self.assertEqual(validate(self.snap, self.plan, self.policy), [])


if __name__ == '__main__':
    unittest.main()
