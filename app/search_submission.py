"""Submit Bing searches and verify navigation, rather than counting filled text boxes."""
from urllib.parse import parse_qs, urlparse


def is_search_result(url, query):
    parsed = urlparse(str(url))
    host = (parsed.hostname or '').lower()
    actual = parse_qs(parsed.query).get('q', [''])[0]
    normalize = lambda value: ' '.join(value.split()).casefold()
    return (host == 'bing.com' or host.endswith('.bing.com')) and parsed.path.rstrip('/') == '/search' and normalize(actual) == normalize(query)


def submit_search(page, query, timeout_ms=6000):
    from playwright.sync_api import TimeoutError

    def arrived():
        try:
            page.wait_for_url(lambda url: is_search_result(url, query),
                              wait_until='domcontentloaded', timeout=timeout_ms)
            return True
        except TimeoutError:
            return False

    fields = page.locator('#sb_form_q, textarea[name="q"], input[name="q"], [role="searchbox"]')
    fields.first.wait_for(state='attached', timeout=10000)
    box = next((fields.nth(i) for i in range(fields.count()) if fields.nth(i).is_visible()), None)
    if box is None:
        raise RuntimeError('Không tìm được ô tìm kiếm Bing đang hiển thị.')
    box.click()
    box.fill(query)
    box.press('Enter')
    if arrived():
        return 'enter'

    # New Bing layouts can treat Enter as a newline in the multiline search box.
    # Refill to remove that newline before using the actual Search control.
    if box.is_visible():
        box.fill(query)
    controls = page.locator('#sb_form_go, #search_icon, button[aria-label="Search"], '
                            '[role="button"][aria-label="Search"], button[aria-label="Tìm kiếm"], '
                            '#sb_form button[type="submit"], #sb_form input[type="submit"]')
    for i in range(controls.count()):
        control = controls.nth(i)
        if control.is_visible() and control.is_enabled():
            control.click(timeout=4000)
            if arrived():
                return 'search_button'
            break

    raise RuntimeError('Bing chưa chuyển sang trang kết quả /search đúng truy vấn sau Enter/nút Search. Lượt này chưa được tính là đã gửi.')
