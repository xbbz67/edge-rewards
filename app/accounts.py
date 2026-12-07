"""Account IDs identify separate local browser sessions, never credentials."""
import re
from pathlib import Path


def account_directory(base, account_id='default'):
    base = Path(base)
    if account_id == 'default':
        return base
    if not isinstance(account_id, str) or not re.fullmatch(r'[a-f0-9]{32}', account_id):
        raise ValueError('Invalid account ID.')
    return base / 'accounts' / account_id
