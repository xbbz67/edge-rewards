import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import MagicMock, patch
import worker


class ManualStartTests(unittest.TestCase):
    def test_login_button_saves_session_without_starting_tasks(self):
        browser = MagicMock()
        context = browser.chromium.launch_persistent_context.return_value
        context.pages = [MagicMock()]
        manager = MagicMock()
        manager.__enter__.return_value = browser
        with tempfile.TemporaryDirectory(dir=worker.ROOT) as folder, \
             patch('playwright.sync_api.sync_playwright', return_value=manager), \
             patch('worker.DATA', Path(folder)), patch('worker.pause'), patch('worker.emit'), \
             patch('worker.signed_in', return_value=True), patch('worker.dashboard') as dashboard, \
             patch('worker.run_daily_routine') as routine:
            worker.run(SimpleNamespace(login=True, searches=30, delay=15))
            self.assertTrue((Path(folder) / 'session-ready').exists())
            dashboard.assert_not_called()
            routine.assert_not_called()
            context.close.assert_called_once()
