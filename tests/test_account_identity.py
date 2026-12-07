import tempfile
import unittest
from pathlib import Path
from unittest.mock import Mock, patch
from account_identity import clean_identity, publish_identity
import worker


class IdentityTests(unittest.TestCase):
    def test_at_in_a_display_name_is_not_an_email(self):
        self.assertEqual(clean_identity({'name': 'User @ Home', 'email': ''}),
                         {'name': 'User @ Home', 'email': ''})
        self.assertEqual(clean_identity({'name': 'test@example.org', 'email': ''}),
                         {'name': '', 'email': 'test@example.org'})

    def test_invalid_email_values_are_not_shown(self):
        for value in ('x@@example.org', '@example.org', 'name@', 'two names@example.org', None, ['test@example.org']):
            with self.subTest(value=value):
                self.assertEqual(clean_identity({'name': 'Tester', 'email': value})['email'], '')

    def test_unknown_identity_clears_previously_saved_account(self):
        with tempfile.TemporaryDirectory(dir=worker.ROOT) as directory:
            path=Path(directory) / 'identity.json'
            path.write_text('{"email":"old@example.org"}', encoding='utf-8')
            emit=Mock()
            with patch('account_identity.read_identity', return_value={'name':'', 'email':''}):
                result=publish_identity(None, Path(directory), 'default', emit)
            self.assertFalse(path.exists())
            self.assertEqual(result['status'], 'unknown')
            self.assertEqual(emit.call_args.kwargs['account_identity']['email'], '')
