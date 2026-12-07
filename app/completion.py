"""Shared, visible completion evidence for one Rewards card or task row."""

IS_COMPLETE = r'''(root) => {
    if (!root) return false;
    const visible = el => !!el.getClientRects().length && getComputedStyle(el).visibility !== 'hidden';
    const done = /^(completed|complete|done|đã hoàn thành|hoàn tất|✓|✔|✅|☑)$/i;
    const counter = (root.innerText || '').match(/(\d+)\s*\/\s*(\d+)\s*(?:tasks|nhiệm vụ)/i);
    // A tick inside a partially completed quest must not mark the entire quest done.
    if (counter && +counter[2] > 0) return +counter[1] === +counter[2];
    const nodes = [root, ...root.querySelectorAll('*')].filter(visible);
    return nodes.some(el => {
        if (el.matches('[data-completed="true"],[data-status="completed"],[aria-checked="true"]')) return true;
        if (done.test((el.innerText || '').trim()) || done.test((el.getAttribute('aria-label') || '').trim())
            || done.test((el.getAttribute('title') || '').trim())) return true;
        const icon = ['data-icon-name','data-icon','data-testid'].map(a=>el.getAttribute(a)||'').join(' ');
        if (/\bcheckmark(?:circle)?(?:filled|fill)?\b|\bcheck-circle\b/i.test(icon)) return true;
        if (el.matches('[class*="statusSuccess"]')) {
            const paths = el.matches('svg') ? el.querySelectorAll('path') : el.querySelectorAll('svg path');
            return [...paths].some(p => /1\.788\s+1\.953\s+3\.25|m3\.22\s+6\.97/i.test(p.getAttribute('d') || ''));
        }
        return false;
    });
}'''

IS_COMPLETE_TARGET = '(el) => (' + IS_COMPLETE + ')(el.closest("[data-rewards-task-state]") || el)'


class AlreadyCompleted(Exception):
    pass


def ensure_pending(target):
    if target.evaluate(IS_COMPLETE_TARGET):
        raise AlreadyCompleted('Mục đã có dấu hoàn tất; bỏ qua thao tác.')
