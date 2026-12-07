import unittest
from unittest.mock import MagicMock, patch
from search_submission import is_search_result
import worker


class SubmissionTests(unittest.TestCase):
    def test_requires_bing_result_path_and_matching_query(self):
        self.assertTrue(is_search_result('https://www.bing.com/search?q=c%C3%B4ng+th%E1%BB%A9c', 'công thức'))
        self.assertFalse(is_search_result('https://www.bing.com/?q=test', 'test'))
        self.assertFalse(is_search_result('https://www.bing.com/search?q=wrong', 'test'))
        self.assertFalse(is_search_result('https://bing.com.fake.test/search?q=test', 'test'))

    def test_unsent_search_does_not_increase_sent_count(self):
        home = MagicMock()
        report = {'searches_sent': 0}
        with patch('worker.pause'), patch('worker.emit'), patch('worker.check_gate'), \
             patch('worker.search_allowed', return_value=True), \
             patch('worker.submit_search', side_effect=RuntimeError('not submitted')):
            with self.assertRaisesRegex(RuntimeError, 'not submitted'):
                worker.run_searches(home, report, 1, 5)
        self.assertEqual(report['searches_sent'], 0)
        self.assertEqual(len(report['search_errors']), 1)
