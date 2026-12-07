"""Discover point badges from the rendered Earn page, including lazy-loaded cards."""
from completion import IS_COMPLETE

SCAN = r'''(options = {}) => {
    const badge = /^\+\s*\d[\d,.]*$/;
    const done = /^(completed|complete|đã hoàn thành|hoàn tất)$/i;
    const completed = __COMPLETION__;
    const visible = el => !!(el.getClientRects().length) && getComputedStyle(el).visibility !== 'hidden';
    const found = new Map();
    if (options?.rootSelector && !document.querySelector(options.rootSelector)) return [];
    let root = (options?.rootSelector && document.querySelector(options.rootSelector)) || document.querySelector('main') || document.body;
    if (options?.section === 'daily') {
        const heading = [...root.querySelectorAll('h1,h2,h3,h4,[role="heading"],div,span,p')]
            .find(el => /^(daily set|bộ nhiệm vụ hàng ngày)$/i.test((el.innerText || '').trim()) && visible(el));
        if (!heading) return [];
        const control = [...root.querySelectorAll('button[aria-controls]')]
            .find(el => /^(daily set|bộ nhiệm vụ hàng ngày)$/i.test((el.innerText || '').trim()))
            || heading.closest('button[aria-controls]');
        const region = control && document.getElementById(control.getAttribute('aria-controls'));
        if (region) root = region;
        else {
            let group = heading.closest('section,aside,[role="region"]');
            if (!group || group === root) return [];
            root = group;
        }
    }
    for (const marker of root.querySelectorAll('span,div,p,small,strong,b,svg')) {
        const text = (marker.innerText || '').trim();
        const tick = marker.matches('[class*="statusSuccess"],[data-completed="true"],[aria-label="Completed"],[data-icon-name*="Checkmark"]')
            || /^(✓|✔|✅|☑)$/.test(text);
        if ((!badge.test(text) && !done.test(text) && !tick) || !visible(marker)) continue;
        let card = marker.closest('a,button,[role="link"],[role="button"]');
        let target = card;
        if (!card) {
            for (let parent = marker.parentElement, depth = 0; parent && depth < 6; parent = parent.parentElement, depth++) {
                const links = parent.querySelectorAll('a[href],button,[role="link"],[role="button"]');
                const meaningful = (parent.innerText || '').split('\n').some(line =>
                    !badge.test(line.trim()) && !done.test(line.trim()) && /\p{L}/u.test(line));
                if (links.length === 1 && meaningful) { card = parent; target = links[0]; break; }
                if (links.length > 1) break;
            }
        }
        if (!card || !target || !visible(target)) continue;
        const content = (card.innerText || '').trim();
        const locked = /(?:silver|gold)\s+level\s+required|\blocked\b|cần.*cấp|yêu cầu.*cấp|bị khóa/i.test(content)
            || card.matches('[aria-disabled="true"], [disabled]')
            || !!target.closest('[aria-disabled="true"], [disabled], [data-locked="true"]')
            || !!card.querySelector('[aria-disabled="true"], [data-locked="true"], [aria-label="Locked"], [title="Locked"]');
        if (locked) continue;
        const heading = card.querySelector('h2,h3,h4,[role="heading"]');
        const title = (heading?.innerText || content.split('\n').find(s => s.trim() && !badge.test(s.trim()) && !done.test(s.trim())) || target.getAttribute('aria-label') || '').trim();
        if (!title) continue;
        if (/^(your progress|tiến độ của bạn)$/i.test(title)) continue;
        if (/^(bing search streak|daily set streak|bing app streak)$/i.test(title)) continue;
        const href = target.href || '';
        if (href && !/^https:\/\//i.test(href)) continue;
        const key = href + '|' + title;
        const status = completed(card);
        const existing = found.get(key);
        if (existing) { existing.complete ||= status; continue; }
        const token = 'earn-' + found.size;
        card.setAttribute('data-rewards-task-state', 'card');
        target.setAttribute('data-rewards-runner', token);
        found.set(key, {id: key, title, url: href, token, complete: status, points: badge.test(text) ? text : null});
    }
    return [...found.values()];
}'''.replace('__COMPLETION__', IS_COMPLETE)


def find_card(page, pause, attempted=None, key=None, section=None):
    """Scroll boundedly; return the next eligible card or find one for verification."""
    attempted = attempted or set()
    page.evaluate('window.scrollTo(0, 0)')
    pause(.5)
    previous, stagnant = None, 0
    for _ in range(80):
        for card in page.evaluate(SCAN, {'section': section}):
            if key is not None:
                if card['id'] == key:
                    return card
            elif card['points'] and not card['complete'] and card['id'] not in attempted:
                return card
        position = page.evaluate('''() => ({y: window.scrollY, h: document.documentElement.scrollHeight,
            v: window.innerHeight})''')
        current = (position['y'], position['h'])
        stagnant = stagnant + 1 if current == previous else 0
        if stagnant >= 3:
            break
        previous = current
        page.evaluate('window.scrollBy(0, Math.max(350, window.innerHeight * .75))')
        pause(.5)
    return None
