"""Durable decisions: all storage is confined to temporary bot homes."""
import datetime
import pathlib
import sqlite3
import tempfile
import time
import unittest
from concurrent.futures import ThreadPoolExecutor
from unittest import mock
import hermit_decisions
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

    def opened(self, work):
        """How many times the database is opened while `work` runs."""
        real, count = sqlite3.connect, []
        with mock.patch.object(hermit_decisions.sqlite3, 'connect', side_effect=lambda *a, **k: count.append(1) or real(*a, **k)):
            work()
        return len(count)

    def test_one_connection_serves_everything_done_together(self):
        token = self.store.publish('s', self.card)['decision']['token']

        def work():
            with self.store.keep() as store:
                store.list('s')
                store.answers('s')
                store.close('s', token, 'answered', 'A')
                with self.assertRaises(ValueError):
                    store.get('s', 'missing')
                self.assertEqual(store.get('s', token)['state'], 'answered')
        self.assertEqual(self.opened(work), 1)
        self.assertIsNone(self.store._kept)
        self.assertEqual(self.opened(lambda: (self.store.list('s'), self.store.list('s'))), 2)
        self.assertEqual(self.store.get('s', token)['state'], 'answered')

    def test_looking_does_not_wait_for_a_bot_that_is_writing(self):
        token = self.store.publish('s', self.card)['decision']['token']
        with DecisionStore(self.home).db():
            started = time.monotonic()
            self.assertEqual(self.store.get('s', token)['state'], 'open')
            self.store.answers('s')
            self.store.dismiss('s', {'gone'})
            self.assertLess(time.monotonic() - started, 5)

    def test_a_database_from_an_earlier_version_gets_what_it_lacks(self):
        token = self.store.publish('s', self.card)['decision']['token']
        db = sqlite3.connect(self.store.path)
        db.executescript('DROP TABLE moves; DROP TABLE told; DROP INDEX aliases_by_card; PRAGMA user_version=0')
        db.close()
        again = DecisionStore(self.home)
        self.assertEqual(again.get('s', token)['state'], 'open')
        again.move('s', token, self.day(2))
        self.assertTrue(again.get('s', token)['held'])

    def test_putting_cards_away_leaves_the_settled_and_revised_ones(self):
        cards = {name: self.store.publish('s', {**self.card, 'id': name})['decision']['token']
                 for name in ('open', 'answered', 'working', 'revised', 'other')}
        self.store.close('s', cards['answered'], 'answered', 'A')
        self.store.claim('s', cards['working'], 'A')
        self.store.publish('s', {**self.card, 'id': 'revised', 'title': 'Changed'})
        self.store.ingest('s', 7, {**self.card, 'id': 'legacy'}, time.time())
        self.store.dismiss('s', {*(cards[n] for n in ('open', 'answered', 'working', 'revised')), '7', 'unknown'})
        self.assertEqual({r['id']: r['state'] for r in self.store.list('s')},
                         {'open': 'dismissed', 'answered': 'answered', 'working': 'working', 'revised': 'open',
                          'other': 'open', 'legacy': 'dismissed'})
        self.assertEqual(self.store.answers('s')['7'], 'Not needed')

    def at(self, days, hour=12):
        day = datetime.date.today() + datetime.timedelta(days=days)
        return datetime.datetime.combine(day, datetime.time(hour)).timestamp()

    def day(self, days):
        return (datetime.date.today() + datetime.timedelta(days=days)).isoformat()

    def held(self, now, ident='server'):
        with self.store.db() as db:
            row = db.execute('SELECT * FROM decisions WHERE id=?', (ident,)).fetchone()
            return self.store._record(db, row, now)['held']

    def test_a_card_waits_for_the_morning_of_its_day(self):
        self.store.publish('s', {**self.card, 'due': self.day(3)})
        self.assertTrue(self.store.list('s', 'open')[0]['held'])
        self.assertTrue(self.held(self.at(3, 6)))
        self.assertFalse(self.held(self.at(3, 7)))
        for number, due in enumerate((self.day(0), self.day(-2), 'soon', '2027-13-01', None)):
            self.store.publish('s', {**self.card, 'id': f'c{number}', 'due': due})
            self.assertFalse(self.held(self.at(0, 1), f'c{number}'), due)

    def test_the_owners_move_wins_until_the_bot_gives_another_day(self):
        token = self.store.publish('s', {**self.card, 'due': self.day(3)})['decision']['token']
        self.store.move('s', token, None)
        self.assertFalse(self.store.get('s', token)['held'])
        # Sent again with new words and the same day: still here.
        token = self.store.publish('s', {**self.card, 'title': 'Which one?', 'due': self.day(3)})['decision']['token']
        self.assertFalse(self.store.get('s', token)['held'])
        token = self.store.publish('s', {**self.card, 'due': self.day(9)})['decision']['token']
        self.assertEqual((self.store.get('s', token)['due'], self.store.get('s', token)['held']), (self.day(9), True))
        self.store.move('s', token, self.day(5))
        self.assertEqual(self.store.get('s', token)['due'], self.day(5))

    def test_a_move_leaves_the_card_as_sent(self):
        card = self.store.publish('s', self.card)
        self.store.move('s', card['decision']['token'], self.day(2))
        self.assertEqual(self.store.publish('s', self.card), card)
        self.assertEqual(self.store.action('s', card['decision']['token'], 'A')[1]['message'], 'Use A')

    def test_only_an_open_card_moves_and_an_older_one_not_past_its_week(self):
        card = self.store.publish('s', self.card)
        with self.assertRaises(ValueError):
            self.store.move('s', card['decision']['token'], 'tomorrow')
        self.store.close('s', card['decision']['token'], 'dismissed', 'Not needed')
        with self.assertRaisesRegex(ValueError, 'no longer'):
            self.store.move('s', card['decision']['token'], self.day(2))
        self.store.ingest('s', '7', {**self.card, 'id': 'old'}, self.at(0))
        self.store.move('s', '7', self.day(6))
        with self.assertRaisesRegex(ValueError, 'only wait until'):
            self.store.move('s', '7', self.day(7))

    def test_a_card_that_came_due_is_told_once(self):
        self.store.publish('s', {**self.card, 'due': self.day(3)})
        self.store.publish('s', {**self.card, 'id': 'now'})
        self.store.publish('s', {**self.card, 'id': 'late', 'due': self.day(-1)})
        told = lambda now: [r['id'] for r in self.store.came_due(now)]
        self.assertEqual(told(self.at(3, 6)), [])
        self.assertEqual(told(self.at(3, 8)), ['server'])
        self.assertEqual(told(self.at(3, 9)), [])
        self.store.move('s', 'server', self.day(5), now=self.at(3, 10))
        self.assertEqual(told(self.at(4)), [])
        self.assertEqual(told(self.at(5)), ['server'])
        self.store.move('s', 'server', None, now=self.at(5, 13))
        self.assertEqual(told(self.at(6)), [])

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

    def test_a_change_says_why_and_keeps_the_earlier_reasons(self):
        first = self.store.publish('s', self.card, 'Not a change')
        self.assertEqual(self.store.history('s'), {})
        self.store.publish('s', {**self.card, 'title': 'Which region?'}, ' The server\n moved. ')
        last = self.store.publish('s', {**self.card, 'title': 'Which zone?'}, 'Regions have zones.')
        # The same card again, and an old one, add nothing.
        self.store.publish('s', {**self.card, 'title': 'Which zone?'}, 'Something else')
        self.store.publish('s', self.card, 'Back to the start')
        history = self.store.history('s')
        self.assertEqual(list(history), [last['decision']['token']])
        self.assertEqual([c['why'] for c in history[last['decision']['token']]['changes']], ['Regions have zones.', 'The server moved.'])
        self.assertNotIn(first['decision']['token'], history)

    def test_a_closed_card_says_why_and_leads_to_the_card_that_replaced_it(self):
        old = self.store.publish('s', self.card)['decision']['token']
        new = self.store.publish('s', {**self.card, 'id': 'next'})['decision']['token']
        self.store.supersede('s', old, new, 'Plans changed.')
        latest = self.store.publish('s', {**self.card, 'id': 'next', 'title': 'Which now?'})['decision']['token']
        closed = self.store.history('s')[old]['closed']
        self.assertEqual((closed['how'], closed['why'], closed['next']), ('replaced', 'Plans changed.', latest))
        self.store.close('s', latest, 'dismissed', 'Dana chose already.')
        self.assertEqual(self.store.history('s')[latest]['closed']['how'], 'closed')

    def test_the_owners_reason_stays_apart_from_the_answer(self):
        quiet = self.store.publish('s', {**self.card, 'id': 'quiet'})['decision']['token']
        self.store.close('s', quiet, 'dismissed', 'Not needed')
        token = self.store.publish('s', self.card)['decision']['token']
        self.store.close('s', token, 'dismissed', 'Not needed')
        self.store.close('s', token, 'dismissed', 'Not needed', 'We use Acme now')  # the tap, sent again
        self.assertEqual(self.store.answers('s')[token], 'Not needed')
        self.assertEqual(list(self.store.history('s')), [token])
        self.assertEqual(self.store.history('s')[token]['closed']['how'], 'dismissed')
        self.assertEqual(self.store.turned_down('s', 0), [{'title': 'Which server?', 'why': 'We use Acme now'}])
        self.assertEqual((self.store.turned_down('s', time.time() + 1), self.store.turned_down('other', 0)), ([], []))

    def test_an_older_database_gets_the_new_table(self):
        self.store.publish('s', self.card)
        with sqlite3.connect(self.store.path) as db:
            db.execute('DROP TABLE notes')
            db.execute('PRAGMA user_version=1')
        store = DecisionStore(self.home)
        self.assertEqual(store.history('s'), {})
        self.assertEqual(len(store.list('s', 'open')), 1)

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

    def test_a_copy_button_alone_asks_nothing(self):
        copy = {'label': 'Copy', 'copy': 'Hi Dana'}
        self.assertEqual(self.store.publish('s', {**self.card, 'id': 'note', 'actions': [copy]})['decision']['state'], 'information')
        asks = self.store.publish('s', {**self.card, 'id': 'post', 'actions': [copy, {'label': 'Posted', 'message': 'I posted it'}]})
        self.assertEqual(asks['decision']['state'], 'open')
        with self.assertRaises(ValueError):
            self.store.claim('s', asks['decision']['token'], 'Copy', kind='message')
        self.assertEqual([c['state'] for c in self.store.list('s') if c['card']['id'] == 'post'], ['open'])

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
