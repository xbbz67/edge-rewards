"""Read the signed-in identity exposed by Rewards, never browser credentials."""
import json
import re
from datetime import datetime, timezone
from login_session import signed_in


READ_IDENTITY = r'''() => {
    const text = selector => document.querySelector(selector)?.textContent?.trim() || '';
    const user = window.dashboard?.userStatus || {};
    // The redesigned Rewards profile is a React dialog, without mectrl IDs.
    const profile = [...document.querySelectorAll('[role="dialog"]')].find(el =>
        el.getClientRects().length && el.querySelector('a[href*="/auth/logout"]'));
    const fields = profile ? [...profile.querySelectorAll('p.pii')].map(el => el.textContent.trim()) : [];
    const email = fields.find(value => /^[^@\s]+@[^@\s]+$/.test(value)) || '';
    const name = fields.find(value => value && !value.includes('@')) || '';
    return {
        name: text('#mectrl_currentAccount_primary') || text('#id_n') ||
            name || user.displayName || user.name || '',
        email: text('#mectrl_currentAccount_secondary') ||
            email || user.email || user.emailAddress || user.userEmail || ''
    };
}'''


def clean_identity(raw):
    if not isinstance(raw, dict):
        return {'name': '', 'email': ''}
    name = raw.get('name')
    email = raw.get('email')
    name = ' '.join(name.split())[:160] if isinstance(name, str) else ''
    email = email.strip()[:254] if isinstance(email, str) else ''
    if not re.fullmatch(r'[^@\s]+@[^@\s]+', email):
        email = ''
    if re.fullmatch(r'[^@\s]+@[^@\s]+', name):
        if not email:
            email = name
        name = ''
    return {'name': name, 'email': email}


def read_identity(page):
    from playwright.sync_api import Error
    opened = False
    try:
        if not signed_in(page):
            return clean_identity(None)
        result = clean_identity(page.evaluate(READ_IDENTITY))
        if result['email']:
            return result
        trigger = page.locator('#mectrl_main_trigger, #id_l').first
        if not trigger.count():
            trigger = page.get_by_role('button', name=re.compile(
                r'(?:View profile|Xem hồ sơ|Xem tài khoản)\s*$', re.I)).first
        # Some versions populate the account text only when this menu opens.
        href = trigger.get_attribute('href', timeout=500) if trigger.count() else None
        safe_menu = not href or href == '#' or href.lower().startswith('javascript:')
        if safe_menu and trigger.is_visible() and trigger.get_attribute('aria-expanded') != 'true':
            trigger.click(timeout=2000)
            opened = True
            for _ in range(6):
                page.wait_for_timeout(250)
                result = clean_identity(page.evaluate(READ_IDENTITY))
                if result['email']:
                    break
        return result
    except Error:
        return clean_identity(None)
    finally:
        if opened and not page.is_closed():
            try:
                page.keyboard.press('Escape')
            except Error:
                pass


def clear_identity(directory, profile_id, emit):
    (directory / 'identity.json').unlink(missing_ok=True)
    emit('Đang chờ đăng nhập tài khoản Microsoft.',
         account_identity={'profile_id': profile_id, 'name': '', 'email': '', 'status': 'signed_out'})


def publish_identity(page, directory, profile_id, emit):
    details = read_identity(page)
    identity = dict(details, profile_id=profile_id,
                    status='verified' if any(details.values()) else 'unknown',
                    verified_at=datetime.now(timezone.utc).isoformat())
    path = directory / 'identity.json'
    try:
        if identity['status'] == 'verified':
            temporary = path.with_suffix('.json.tmp')
            temporary.write_text(json.dumps(identity, ensure_ascii=False), encoding='utf-8')
            temporary.replace(path)
        else:
            path.unlink(missing_ok=True)
    except OSError:
        emit('Không lưu được thông tin hiển thị tài khoản; phiên đăng nhập vẫn được giữ.')
    message = 'Đã cập nhật tài khoản đang dùng.' if identity['status'] == 'verified' else (
        'Đã đăng nhập nhưng chưa đọc được tên hoặc email từ Rewards.')
    emit(message, account_identity=identity)
    return identity
