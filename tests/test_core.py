import unittest
from datetime import date
from rewards_core import completed, microsoft_url, parse_dashboard, promotions


class CoreTests(unittest.TestCase):
    def offer(self, **overrides):
        result = dict(offerId='one', title='Task', destinationUrl='https://www.bing.com/search?q=test',
                      pointProgressMax=10, pointProgress=0, complete=False)
        result.update(overrides)
        return result

    def test_only_today_and_unfinished(self):
        board = {'dailySetPromotions': {'11/26/2026': [self.offer()],
                                      '11/27/2026': [self.offer(offerId='future')]},
                 'morePromotions': [self.offer(offerId='done', complete=True),
                                    {'promotion': self.offer(offerId='extra')}]}
        self.assertEqual([p['id'] for p in promotions(board, date(2026, 11, 26))], ['one', 'extra'])

    def test_completion_requires_explicit_evidence(self):
        self.assertFalse(completed({'morePromotions': []}, 'one'))
        self.assertFalse(completed({'morePromotions': [self.offer()]}, 'one'))
        self.assertTrue(completed({'morePromotions': [self.offer(pointProgress=10)]}, 'one'))
        self.assertTrue(completed({'morePromotions': [self.offer(complete=True)]}, 'one'))

    def test_url_filter_and_deduplication(self):
        board = {'morePromotions': [self.offer(), self.offer(), self.offer(offerId='bad', destinationUrl='https://bing.com.evil.test/'),
                                   self.offer(offerId='buy', pointProgressMax=0)]}
        self.assertEqual(len(promotions(board)), 1)
        self.assertFalse(microsoft_url('javascript:alert(1)'))
        self.assertFalse(microsoft_url('https://notmicrosoft.com'))
        self.assertTrue(microsoft_url('https://rewards.bing.com/'))

    def test_json_assignment_without_executing_script(self):
        self.assertEqual(parse_dashboard(['var dashboard = {"morePromotions": []}; other();']), {'morePromotions': []})
        self.assertEqual(parse_dashboard(['window.dashboard = {"dailySetPromotions": {}};']), {'dailySetPromotions': {}})
        self.assertEqual(parse_dashboard(['var dashboard = dangerous();']), {})


if __name__ == '__main__':
    unittest.main()
