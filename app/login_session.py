"""Detect a completed interactive login without reading credentials or cookie values."""
import re
from urllib.parse import urlparse, parse_qsl, urlencode, urlunparse


def account_selection_url(url):
    """Change only Microsoft authorization requests, retaining their callback/state."""
    parsed = urlparse(url)
    host = (parsed.hostname or '').lower()
    path = parsed.path.lower()
    supported = (host == 'login.live.com' and path == '/oauth20_authorize.srf') or (
        host == 'login.microsoftonline.com' and path.endswith('/authorize'))
    if not supported:
        return url
    query = [(key, value) for key, value in parse_qsl(parsed.query, keep_blank_values=True)
             if key.lower() not in ('prompt', 'login_hint', 'domain_hint')]
    query.append(('prompt', 'select_account'))
    return urlunparse(parsed._replace(query=urlencode(query)))


def prepare_account_login(context):
    """Sign out only this app profile and ask Microsoft to show account selection."""
    context.clear_cookies()

    def choose_account(route):
        url = route.request.url
        target = account_selection_url(url)
        if target != url:
            route.continue_(url=target)
        else:
            route.continue_()

    context.route('https://login.live.com/**', choose_account)
    context.route('https://login.microsoftonline.com/**', choose_account)


def open_sign_in(page):
    """Use Rewards' own login action instead of constructing an auth callback."""
    from playwright.sync_api import Error
    for role in ('link', 'button'):
        action = page.get_by_role(role, name=re.compile(r'^(sign in|log in|đăng nhập)$', re.I)).first
        try:
            if action.is_visible():
                action.click()
                return
        except Error:
            # The site may already be redirecting to Microsoft's login screen.
            return


def on_rewards(page):
    host = (urlparse(page.url).hostname or '').lower()
    return host in ('rewards.bing.com', 'rewards.microsoft.com')


def signed_in(page):
    if page.is_closed() or not on_rewards(page):
        return False
    return page.evaluate(r'''() => {
        const user = window.dashboard?.userStatus;
        if (user?.isSignedIn === true || user?.userId || user?.puid) return true;
        const visible = el => el && el.getClientRects().length > 0;
        const account = document.querySelector('#mectrl_currentAccount_primary, #id_n');
        if (visible(account) && account.textContent.trim()) return true;
        // A sign-out action is only rendered for an authenticated account.
        if (document.querySelector('a[href*="logout"], a[href*="signout"]')) return true;
        if (visible(document.querySelector('#mectrl_signedIn'))) return true;
        const profile = document.querySelector('button[aria-label$="View profile" i]');
        if (visible(profile) && /\.\s*[\d,.]+\s+points?\.\s*View profile$/i.test(profile.getAttribute('aria-label') || '')) return true;
        // New Earn layouts do not expose the legacy account controls.
        const signIn = [...document.querySelectorAll('a,button')].some(el => visible(el)
            && /^(sign in|log in|đăng nhập)$/i.test((el.innerText || '').trim()));
        const points = [...document.querySelectorAll('main span,main div,main p,body span')]
            .some(el => visible(el) && /^\+\s*\d[\d,.]*$/.test((el.innerText || '').trim()));
        if (!signIn && points && document.querySelector('a[href*="/redeem"]')) return true;
        return false;
    }''')


def wait_for_login(home, stop_check, emit, resume_file, require_confirmation=False):
    """Pump browser events while the user signs in, including login in another tab."""
    from playwright.sync_api import Error
    resume_file.unlink(missing_ok=True)
    if require_confirmation:
        emit('Đăng nhập tài khoản muốn dùng trong Edge, quay về Rewards rồi bấm Tiếp tục để xác nhận.', waiting=True)
    else:
        emit('Đăng nhập trong Edge do app mở. App sẽ tự nhận diện khi hoàn tất; nếu vẫn chờ, bấm Tiếp tục.', waiting=True)
    context = home.context
    announced = False
    while True:
        stop_check(.1)
        live = [p for p in context.pages if not p.is_closed()]
        if not live:
            raise RuntimeError('Cửa sổ Edge đã đóng trước khi hoàn tất đăng nhập. Mở lại app để đăng nhập.')
        confirmed = resume_file.exists()
        for candidate in live:
            try:
                authenticated = signed_in(candidate)
                if require_confirmation and authenticated and not confirmed:
                    if not announced:
                        emit('Kiểm tra đúng tài khoản Microsoft trong Edge rồi bấm Tiếp tục để lưu phiên này.', waiting=True)
                        announced = True
                    continue
                if authenticated and (not require_confirmation or confirmed):
                    resume_file.unlink(missing_ok=True)
                    emit('Đã xác nhận tài khoản đăng nhập.' if require_confirmation else 'Đã nhận phiên đăng nhập. Tiếp tục chạy nhiệm vụ.', waiting=False)
                    return candidate
            except Error:
                # Redirects can briefly destroy the execution context during sign-in.
                continue
        if confirmed:
            resume_file.unlink(missing_ok=True)
            emit('Chưa xác nhận được đăng nhập. Hoàn tất đăng nhập Microsoft rồi bấm Tiếp tục.', waiting=True)
        live[-1].wait_for_timeout(350)
