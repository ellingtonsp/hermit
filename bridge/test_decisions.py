"""Durable decisions: all storage is confined to temporary bot homes."""
import pathlib
import tempfile
import unittest
from concurrent.futures import ThreadPoolExecutor
from hermit_decisions import DecisionStore


class DecisionStoreTests(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()
        self.addCleanup(self.folder.cleanup)
        self.home = pathlib.Path(self.folder.name)
        self.store = DecisionStore(self.home)
        self.card = {'app': 'Question', 'title': 'Which server?', 'id': 'server',
                     'actions': [{'label': 'A', 'message': 'Use A'}]}

    def test_repeated_publication_and_restart_keep_one_identity(self):
        first = self.store.publish('s', self.card)
        again = DecisionStore(self.home).publish('s', self.card)
        self.assertEqual(first, again)
        self.assertEqual(len(self.store.list('s')), 1)

    def test_anonymous_exact_duplicates_are_deduplicated(self):
        card = {k: v for k, v in self.card.items() if k != 'id'}
        self.assertEqual(self.store.publish('s', card), self.store.publish('s', card))

    def test_revisions_reject_stale_actions(self):
        first = self.store.publish('s', self.card)
        self.store.publish('s', {**self.card, 'title': 'Which region?'})
        with self.assertRaisesRegex(ValueError, 'changed'):
            self.store.action('s', first['decision']['token'], 'A')

    def test_closed_decisions_cannot_be_reopened_by_publication(self):
        card = self.store.publish('s', self.card)
        self.store.close('s', card['decision']['token'], 'dismissed', 'Not needed')
        with self.assertRaisesRegex(ValueError, 'closed'):
            self.store.publish('s', self.card)
        self.assertEqual(self.store.list('s', 'open'), [])

    def test_context_loss_does_not_lose_connector_definition(self):
        card = self.store.publish('s', {**self.card, 'actions': [{'label': 'Run', 'call': 'mcp_fake_read'}]})
        restored = DecisionStore(self.home).action('s', card['decision']['token'], 'Run')
        self.assertEqual(restored[1]['call'], 'mcp_fake_read')

    def test_session_and_profile_isolation(self):
        card = self.store.publish('s', self.card)
        self.store.publish('other', self.card)
        with self.assertRaises(ValueError):
            self.store.action('other', card['decision']['token'], 'A')
        DecisionStore(self.home / 'other').publish('s', self.card)
        with self.assertRaises(ValueError):
            DecisionStore(self.home / 'other').action('s', card['decision']['token'], 'A')

    def test_information_update_clears_waiting(self):
        self.store.publish('s', self.card)
        self.store.publish('s', {**self.card, 'info': True})
        self.assertEqual(self.store.list('s', 'open'), [])

    def test_supersede_is_atomic_and_requires_live_replacement(self):
        old = self.store.publish('s', self.card)
        new = self.store.publish('s', {**self.card, 'id': 'replacement'})
        self.store.supersede('s', old['decision']['token'], new['decision']['token'], 'Changed plans')
        with self.assertRaises(ValueError):
            self.store.action('s', old['decision']['token'], 'A')
        self.assertEqual(len(self.store.list('s', 'open')), 1)

    def test_concurrent_duplicate_publication_is_one_revision(self):
        with ThreadPoolExecutor(4) as pool:
            cards = list(pool.map(lambda _: self.store.publish('s', self.card), range(8)))
        self.assertEqual(len({c['decision']['token'] for c in cards}), 1)

    def test_copied_dismissed_revision_never_revives(self):
        self.store.ingest('s', '1', self.card, 100)
        self.store.ingest('s', '2', self.card, 200)
        self.store.close('s', '2', 'dismissed', 'Not needed')
        self.store.ingest('s', '3', self.card, 300)
        self.assertEqual(self.store.list('s', 'open'), [])
        with self.assertRaises(ValueError):
            self.store.action('s', '3', 'A')

    def test_only_one_concurrent_action_can_claim_the_decision(self):
        card = self.store.publish('s', self.card)
        token = card['decision']['token']
        def claim(_):
            try:
                self.store.claim('s', token, 'A', kind='message')
                return True
            except ValueError:
                return False
        with ThreadPoolExecutor(4) as pool:
            self.assertEqual(sum(pool.map(claim, range(8))), 1)
        with self.assertRaises(ValueError):
            self.store.publish('s', {**self.card, 'title': 'Changed mid-action'})

    def test_uncertain_outcome_cannot_be_retried_automatically(self):
        card = self.store.publish('s', self.card)
        token = card['decision']['token']
        self.store.claim('s', token, 'A')
        self.store.finish('s', token, False, 'Check the result')
        with self.assertRaises(ValueError):
            self.store.claim('s', token, 'A')
        self.assertEqual(self.store.get('s', token)['state'], 'uncertain')
        self.assertEqual(self.store.answers('s')[token], 'Check the result')

    def test_wrong_action_kind_does_not_consume_the_decision(self):
        card = self.store.publish('s', self.card)
        token = card['decision']['token']
        with self.assertRaises(ValueError):
            self.store.claim('s', token, 'A', kind='call')
        self.assertEqual(self.store.get('s', token)['state'], 'open')

    def test_working_state_survives_restart_without_reexecution(self):
        card = self.store.publish('s', self.card)
        token = card['decision']['token']
        self.store.claim('s', token, 'A')
        self.assertEqual(DecisionStore(self.home).get('s', token)['state'], 'working')
        with self.assertRaises(ValueError):
            DecisionStore(self.home).claim('s', token, 'A')



if __name__ == '__main__':
    unittest.main()
