"""Read today's Bing-search points quota from the actual Points breakdown panel."""
import re


def parse_search_quota(text):
    match = re.search(r'\bBing\s+search\s*:?\s*(\d[\d,.]*)\s*/\s*(\d[\d,.]*)', text, re.I)
    if not match:
        return None
    earned, limit = (int(re.sub(r'[,\.]', '', value)) for value in match.groups())
    if limit <= 0:
        return None
    return {'earned': earned, 'limit': limit, 'full': earned >= limit}


def read_search_quota(home, pause):
    from playwright.sync_api import Error
    page = home.context.new_page()
    try:
        page.goto('https://rewards.bing.com/earn', wait_until='domcontentloaded')
        button = page.get_by_role('button', name=re.compile(r"Points breakdown|Today['’]s points", re.I)).first
        button.wait_for(state='visible', timeout=10000)
        button.click(timeout=8000)
        panel = page.get_by_role('dialog').filter(has_text=re.compile('Points breakdown', re.I)).last
        panel.wait_for(state='visible', timeout=8000)
        for _ in range(4):
            value = parse_search_quota(panel.inner_text())
            if value:
                return value
            page.wait_for_timeout(500)
            pause(.1)
        return None
    except Error:
        return None
    finally:
        if not page.is_closed():
            page.close()
        if not home.is_closed():
            home.bring_to_front()
