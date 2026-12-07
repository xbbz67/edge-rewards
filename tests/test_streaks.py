import unittest
from unittest.mock import Mock, patch
import worker


class StreakOrderTests(unittest.TestCase):
    def test_streaks_finish_their_phase_before_lower_quests_and_bulk_search(self):
        events = []
        def streaks(home, report, delay):
            events.extend(['Bing Search Streak', 'Daily Set Streak', 'Bing App Streak'])
            report['searches_sent'] = 1
        with patch('worker.emit'), patch('worker.pause'), patch('worker.search_allowed', return_value=True), patch('worker.run_streaks', side_effect=streaks), \
             patch('worker.run_earn_cards', side_effect=lambda *a: events.append('lower quests')), \
             patch('worker.run_searches', side_effect=lambda h, r, n, d: events.append(('bulk search', n))):
            worker.run_daily_routine(Mock(), {'searches_sent': 0}, 30, 8)
        self.assertEqual(events, ['Bing Search Streak', 'Daily Set Streak', 'Bing App Streak', 'lower quests', ('bulk search', 29)])

    def test_explicit_quests_only_stops_without_extra_searches(self):
        report = {'searches_sent': 0}
        def quests(home, result):
            result['tasks'] = [{'title': 'Tomorrow task', 'status': 'pending'}]
        with patch('worker.emit'), patch('worker.pause'), patch('worker.search_allowed', return_value=True), patch('worker.run_streaks'), \
             patch('worker.run_earn_cards', side_effect=quests) as scan, patch('worker.run_searches') as search:
            worker.run_daily_routine(Mock(), report, 30, 15, continue_searches=False)
        scan.assert_called_once()
        search.assert_not_called()
        self.assertEqual(report['stop_reason'], 'quests_checked')
        self.assertEqual(report['tasks'][0]['status'], 'pending')

    def test_complete_only_when_search_quota_and_all_checked_quests_are_verified(self):
        report = {'search_quota': {'earned': 30, 'limit': 30, 'full': True},
                  'quest_scan_finished': True, 'tasks': [{'title': 'Quest', 'status': 'verified'}],
                  'streaks': [{'title': 'Daily Set', 'status': 'verified'}]}
        with patch('worker.emit'):
            worker.finish_routine(report)
        self.assertEqual(report['stop_reason'], 'search_and_quests_complete')
        self.assertTrue(report['completion']['all_verified'])

    def test_uncredited_searches_or_pending_quests_are_not_reported_as_complete(self):
        for quota, status in [({'earned': 27, 'limit': 30, 'full': False}, 'verified'),
                              ({'earned': 30, 'limit': 30, 'full': True}, 'pending')]:
            with self.subTest(quota=quota, status=status):
                report = {'searches_sent': 30, 'search_quota': quota, 'quest_scan_finished': True,
                          'tasks': [{'title': 'Quest', 'status': status}]}
                with patch('worker.emit'):
                    worker.finish_routine(report)
                self.assertFalse(report['completion']['all_verified'])
                self.assertEqual(report['stop_reason'], 'available_work_checked')
