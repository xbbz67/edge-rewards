import unittest
from unittest.mock import MagicMock, patch
import worker


class QuestLoopTests(unittest.TestCase):
    def run_fixture(self, total, blocked=None):
        page = MagicMock()
        page.url = 'https://rewards.bing.com/earn/quest/fixture'
        page.context.pages = [page]
        complete, clicked = set(), []
        def state(_=None):
            return {'progress': {'done': len(complete), 'total': total}, 'actions': [
                {'id': str(i), 'title': f'Task {i}', 'label': 'Earn now', 'token': str(i),
                 'complete': i in complete, 'url': ''} for i in range(total)] if len(complete) < total else []}
        def locator(selector):
            i = int(selector.split('"')[1])
            button = MagicMock()
            button.evaluate.return_value = False
            def click(**kwargs):
                clicked.append(i)
                if i != blocked:
                    complete.add(i)
            button.click.side_effect = click
            return button
        page.locator.side_effect = locator
        with patch('worker.read_quest', side_effect=state), patch('worker.pause'), patch('worker.check_gate'), patch('worker.emit'):
            result = worker.run_quest(page, state(), 0, set())
        return clicked, result

    def test_four_of_four_requires_four_different_rows(self):
        clicked, result = self.run_fixture(4)
        self.assertEqual(clicked, [0, 1, 2, 3])
        self.assertEqual(result['status'], 'verified')
        self.assertEqual(result['progress_after'], {'done': 4, 'total': 4})

    def test_five_of_five_requires_five_different_rows(self):
        clicked, result = self.run_fixture(5)
        self.assertEqual(clicked, [0, 1, 2, 3, 4])
        self.assertEqual(result['status'], 'verified')
        self.assertEqual(result['progress_after'], {'done': 5, 'total': 5})

    def test_blocked_first_task_does_not_prevent_other_four_tasks(self):
        clicked, result = self.run_fixture(5, blocked=0)
        self.assertEqual(clicked, [0, 1, 2, 3, 4, 0])
        self.assertEqual(result['status'], 'pending')
        self.assertEqual(result['progress_after'], {'done': 4, 'total': 5})
        self.assertEqual(result['remaining'], ['Task 0'])
