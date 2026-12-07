import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import MagicMock, patch
from accounts import account_directory
import worker
from login_session import account_selection_url
from urllib.parse import urlparse, parse_qs


class AccountTests(unittest.TestCase):
    def test_account_selection_keeps_callback_and_state_without_old_login_hint(self):
        for url in (
            'https://login.live.com/oauth20_authorize.srf?state=abc&redirect_uri=https%3A%2F%2Frewards.bing.com%2F&login_hint=old&prompt=none',
            'https://login.microsoftonline.com/consumers/oauth2/v2.0/authorize?state=abc&domain_hint=old',
        ):
            query = parse_qs(urlparse(account_selection_url(url)).query)
            self.assertEqual(query['prompt'], ['select_account'])
            self.assertEqual(query['state'], ['abc'])
            self.assertNotIn('login_hint', query)
            self.assertNotIn('domain_hint', query)
        for url in ('https://rewards.bing.com/earn', 'https://example.com/authorize?prompt=none'):
            self.assertEqual(account_selection_url(url), url)

    def test_switch_forces_login_even_with_saved_session_and_never_runs_tasks(self):
        browser = MagicMock()
        context = browser.chromium.launch_persistent_context.return_value
        context.pages = [MagicMock()]
        manager = MagicMock()
        manager.__enter__.return_value = browser
        with tempfile.TemporaryDirectory(dir=worker.ROOT) as folder, \
             patch('worker.DATA', Path(folder)), patch('playwright.sync_api.sync_playwright', return_value=manager), \
             patch('worker.pause'), patch('worker.emit'), patch('worker.signed_in', return_value=True), \
             patch('worker.wait_for_login', return_value=context.pages[0]) as login, \
             patch('worker.run_daily_routine') as routine:
            (Path(folder) / 'session-ready').touch()
            worker.run(SimpleNamespace(login=False, switch_account=True, searches=30, delay=15))
            context.clear_cookies.assert_called_once()
            login.assert_called_once_with(context.pages[0], worker.pause, worker.emit, Path(folder) / 'resume')
            routine.assert_not_called()
            context.close.assert_called_once()
    def test_default_keeps_existing_profile_and_accounts_are_separate(self):
        base = Path('data')
        self.assertEqual(account_directory(base), base)
        self.assertNotEqual(account_directory(base, 'a' * 32), account_directory(base, 'b' * 32))
        self.assertEqual(account_directory(base, 'a' * 32), base / 'accounts' / ('a' * 32))
        for value in ('../default', '..\\default', '/tmp/test', 'C:\\outside', '', 'USER NAME'):
            with self.subTest(value=value), self.assertRaises(ValueError):
                account_directory(base, value)

    def test_worker_uses_account_profile_and_restores_shared_paths_after_exit(self):
        browser = MagicMock()
        context = browser.chromium.launch_persistent_context.return_value
        context.pages = [MagicMock()]
        manager = MagicMock()
        manager.__enter__.return_value = browser
        with tempfile.TemporaryDirectory(dir=worker.ROOT) as folder, \
             patch('worker.DATA', Path(folder)), patch('playwright.sync_api.sync_playwright', return_value=manager), \
             patch('worker.pause'), patch('worker.emit'), patch('worker.signed_in', return_value=True), \
             patch('worker.run_daily_routine') as routine:
            old_stop, old_resume = worker.STOP, worker.RESUME
            worker.run(SimpleNamespace(account='a' * 32, login=True, searches=30, delay=15))
            expected = Path(folder) / 'accounts' / ('a' * 32)
            self.assertEqual(browser.chromium.launch_persistent_context.call_args.args[0], str(expected / 'edge-profile'))
            self.assertTrue((expected / 'session-ready').exists())
            self.assertFalse((Path(folder) / 'session-ready').exists())
            self.assertTrue(list(expected.glob('report-*.json')))
            self.assertEqual(worker.DATA, Path(folder))
            self.assertEqual((worker.STOP, worker.RESUME), (old_stop, old_resume))
            routine.assert_not_called()
