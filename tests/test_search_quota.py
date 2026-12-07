import unittest
from unittest.mock import MagicMock, patch
import worker
from search_quota import parse_search_quota


class QuotaTests(unittest.TestCase):
    def test_reads_search_row_not_today_total_or_offers(self):
        text = "Points breakdown\nToday's points\n168\nToday's activity\nBing search\n30/30\nOffers\n138\nHistory\nThis month\n354"
        self.assertEqual(parse_search_quota(text), {'earned': 30, 'limit': 30, 'full': True})
        self.assertFalse(parse_search_quota('Bing search 27/30')['full'])
        self.assertTrue(parse_search_quota('Bing search 150/150')['full'])
        self.assertIsNone(parse_search_quota('Bing search 0/0'))
        self.assertIsNone(parse_search_quota('Offers 30/30'))

    def test_already_full_quota_sends_no_searches(self):
        home = MagicMock()
        report = {'searches_sent': 0}
        with patch('worker.read_search_quota', return_value={'earned': 30, 'limit': 30, 'full': True}), patch('worker.emit'):
            worker.run_searches(home, report, 30, 15)
        home.context.new_page.assert_not_called()
        self.assertEqual(report['searches_sent'], 0)
        self.assertEqual(report['search_stop_reason'], 'daily_search_quota_reached')

    def test_stops_as_soon_as_next_search_fills_quota(self):
        home = MagicMock()
        report = {'searches_sent': 0}
        values = [{'earned': 27, 'limit': 30, 'full': False}, {'earned': 30, 'limit': 30, 'full': True}]
        with patch('worker.read_search_quota', side_effect=values), patch('worker.emit'), \
             patch('worker.pause'), patch('worker.check_gate'), patch('worker.submit_search', return_value='enter') as submit:
            worker.run_searches(home, report, 30, 15)
        submit.assert_called_once()
        self.assertEqual(report['searches_sent'], 1)
        self.assertEqual(report['search_quota']['earned'], 30)

    def test_unreadable_quota_does_not_assume_capacity(self):
        home = MagicMock()
        report = {'searches_sent': 0}
        with patch('worker.read_search_quota', return_value=None), patch('worker.emit'):
            worker.run_searches(home, report, 30, 15)
        home.context.new_page.assert_not_called()
        self.assertEqual(report['search_stop_reason'], 'quota_unavailable')

    def test_full_search_quota_still_allows_other_quests(self):
        home = MagicMock()
        report = {'searches_sent': 0}
        with patch('worker.read_search_quota', return_value={'earned': 30, 'limit': 30, 'full': True}), \
             patch('worker.emit'), patch('worker.pause'), patch('worker.run_streaks') as streaks, \
             patch('worker.run_earn_cards') as quests, patch('worker.submit_search') as submit:
            worker.run_daily_routine(home, report, 30, 15, continue_searches=True)
        streaks.assert_called_once()
        quests.assert_called_once()
        submit.assert_not_called()
        self.assertEqual(report['search_stop_reason'], 'daily_search_quota_reached')

    def test_full_quota_skips_lagging_search_streak_but_checks_other_streaks(self):
        home = MagicMock()
        report = {'searches_sent': 0}
        counters = [{'done': 0, 'total': 1}, {'done': 3, 'total': 3}, {'done': 1, 'total': 1}]
        with patch('worker.read_search_quota', return_value={'earned': 30, 'limit': 30, 'full': True}), \
             patch('worker.emit'), patch('worker.pause'), patch('worker.check_gate'), \
             patch('worker.open_streak'), patch('worker.read_streak', side_effect=counters), \
             patch('worker.streak_link', return_value={'title': 'Search now', 'url': 'https://www.bing.com/', 'token': 'search'}), \
             patch('worker.open_task_tab') as open_tab:
            worker.run_streaks(home, report, 15)
        open_tab.assert_not_called()
        self.assertEqual(len(report['streaks']), 3)
        self.assertEqual(report['streaks'][0]['reason'], 'daily_search_quota_reached')
        self.assertEqual(report['streaks'][1]['status'], 'verified')
        self.assertEqual(report['streaks'][2]['status'], 'verified')
