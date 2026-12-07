"""Read task buttons inside the Rewards Activities panel, not generic site CTAs."""
from completion import IS_COMPLETE
SCAN_ACTIONS = r'''() => {
    // These are labels that actually appear in the supported web/native quests.
    const allowed = /^(finish now|earn now|learn more|explore now|search now|start now|get started|read now|check it out|shop deals|view top deals|compare electronics|start planning|get recipe ideas|try creating an image|define any word in seconds|find recipes|try the calculator|install now|rewards app exclusive)$/i;
    const done = /^(completed|complete|done|đã hoàn thành|hoàn tất)$/i;
    const completed = __COMPLETION__;
    const visible = el => el.getClientRects().length && getComputedStyle(el).visibility !== 'hidden';
    const heading = [...document.querySelectorAll('h1,h2,h3,h4,[role="heading"],div,span')]
        .find(el => /^(activities|hoạt động)$/i.test((el.innerText || '').trim()) && visible(el));
    if (!heading) return {actions: [], progress: null};
    let panel = heading.parentElement;
    let counterPanel = null;
    while (panel && ![...panel.querySelectorAll('a,button,[role="button"],[role="link"]')]
        .some(el => allowed.test((el.innerText || '').trim()))) {
        if (!counterPanel && /(?:status|trạng thái)\s*:\s*\d+\s*\/\s*\d+/i.test(panel.innerText || '')) counterPanel = panel;
        if (counterPanel && panel.matches('aside,section,article,[role="region"]')) break;
        if (panel.parentElement?.matches('body,html')) { panel = null; break; }
        panel = panel.parentElement;
    }
    panel = panel || counterPanel;
    if (!panel) return {actions: [], progress: null};
    const progress = (panel.innerText || '').match(/(?:status|trạng thái)\s*:\s*(\d+)\s*\/\s*(\d+)/i);
    const actions = [], seen = new Set();
    for (const el of panel.querySelectorAll('a,button,[role="button"],[role="link"]')) {
        const label = (el.innerText || '').trim();
        if (!allowed.test(label) || !visible(el)) continue;
        let row = el.parentElement;
        // Find the task row, stopping before a container that includes other tasks.
        while (row && row !== panel) {
            const parent = row.parentElement;
            if (!parent || parent === panel) break;
            const controls = [...parent.querySelectorAll('a,button,[role="button"],[role="link"]')]
                .filter(c => allowed.test((c.innerText || '').trim()));
            if (controls.length !== 1) break;
            // Finished rows often lose their buttons. Do not absorb their green ticks
            // into the last pending row just because the list now has a single CTA.
            const hasTaskText = (row.innerText || '').split('\n').some(t => t.trim()
                && !allowed.test(t.trim()) && !done.test(t.trim()));
            const branches = [...parent.children].filter(c => {
                const text = (c.innerText || '').trim();
                return text && !done.test(text);
            });
            if (hasTaskText && branches.length > 1) break;
            row = parent;
        }
        row = row || el;
        const titleEl = row.querySelector('h2,h3,h4,[role="heading"],strong');
        const title = (titleEl?.innerText || (row.innerText || '').split('\n')
            .find(t => t.trim() && !allowed.test(t.trim()) && !done.test(t.trim())) || label).trim();
        const complete = completed(row);
        const url = el.href || '';
        if (url && !/^https:\/\//i.test(url) && !/^ms-search:\/\/search\//i.test(url)) continue;
        const nativeOnly = /^ms-search:/i.test(url);
        const available = !nativeOnly && !el.matches('[disabled],[aria-disabled="true"]')
            && !(el.tagName === 'SPAN' && !url) && !el.closest('[data-locked="true"]');
        const id = title + '|' + label.toLowerCase() + '|' + url;
        if (seen.has(id)) continue;
        seen.add(id);
        const token = 'quest-' + actions.length;
        row.setAttribute('data-rewards-task-state', 'quest-row');
        el.setAttribute('data-rewards-runner', token);
        actions.push({id, title, label, url, token, complete, available,
            reason: nativeOnly ? 'edge_only_windows_search_required' : null,
            description:(row.innerText || '').trim().slice(0,1500)});
    }
    return {actions, progress: progress ? {done: +progress[1], total: +progress[2]} : null};
}'''.replace('__COMPLETION__', IS_COMPLETE)


def read_quest(page):
    from urllib.parse import urlparse
    if (urlparse(page.url).hostname or '') not in ('rewards.bing.com', 'rewards.microsoft.com'):
        return {'actions': [], 'progress': None}
    return page.evaluate(SCAN_ACTIONS)
