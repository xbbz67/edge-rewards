"""Locate the three Earn streak panels and read today's counters."""
import re

ORDER = ('Bing Search Streak', 'Daily Set Streak', 'Bing App Streak')


def open_streak(home, name, pause):
    control = home.get_by_role('button', name=re.compile('^' + re.escape(name) + r'(?:\s|$)', re.I)).first
    control.wait_for(state='visible', timeout=10000)
    control.scroll_into_view_if_needed()
    control.click(timeout=10000)
    pause(1)
    panels = home.get_by_role('dialog').filter(has_text=name)
    panel = panels.last
    panel.wait_for(state='visible', timeout=10000)
    home.locator('[data-rewards-streak-panel]').evaluate_all('(els)=>els.forEach(e=>e.removeAttribute("data-rewards-streak-panel"))')
    panel.evaluate('(el)=>el.setAttribute("data-rewards-streak-panel", "active")')
    return panel


def read_streak(panel):
    text = panel.inner_text()
    match = re.search(r'(?:Search|Activity|Check-in)\s*:\s*(\d+)\s*/\s*(\d+)', text, re.I)
    return {'done': int(match[1]), 'total': int(match[2])} if match else None


def streak_link(panel, label):
    controls = panel.locator('a,button,[role="link"],[role="button"]')
    for i in range(controls.count()):
        control = controls.nth(i)
        if control.inner_text().strip().lower() == label.lower() and control.is_visible():
            control.evaluate('(el)=>el.setAttribute("data-rewards-runner", "streak-action")')
            return {'title': label, 'url': control.get_attribute('href') or '', 'token': 'streak-action'}
    return None
