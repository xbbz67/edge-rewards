from __future__ import annotations
import argparse
import json
import re
import sys
import time
from pathlib import Path

from rewards_core import parse_dashboard
from earn_cards import SCAN, find_card
from login_session import signed_in, wait_for_login, prepare_account_login, open_sign_in
from quest_actions import read_quest
from search_submission import submit_search
from streaks import ORDER as STREAK_ORDER, open_streak, read_streak, streak_link
from completion import AlreadyCompleted, ensure_pending
from search_quota import read_search_quota
from accounts import account_directory
from account_identity import clear_identity, publish_identity
from urllib.parse import urlparse

sys.stdout.reconfigure(encoding='utf-8')

ROOT = Path(__file__).resolve().parent.parent
DATA = ROOT / 'data'
DATA.mkdir(exist_ok=True)
STOP = DATA / 'stop'
RESUME = DATA / 'resume'
HOME = 'https://rewards.bing.com/earn'


class Stopped(Exception):
    pass


def emit(message, **extra):
    print(json.dumps({'message': message, **extra}, ensure_ascii=False), flush=True)


def pause(seconds):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        if STOP.exists():
            raise Stopped()
        time.sleep(min(.25, max(0, end - time.monotonic())))


def manual(message):
    RESUME.unlink(missing_ok=True)
    emit(message + ' Xử lý trong Edge rồi bấm Tiếp tục.', waiting=True)
    while not RESUME.exists():
        pause(.3)
    RESUME.unlink(missing_ok=True)
    emit('Tiếp tục.', waiting=False)


def check_gate(page):
    for _ in range(5):
        host = __import__('urllib.parse', fromlist=['urlparse']).urlparse(page.url).hostname or ''
        challenge = page.locator('iframe[src*="captcha"], #b_captcha, #captcha, input[name="otc"]')
        if host in ('login.live.com', 'login.microsoftonline.com', 'account.live.com'):
            logged_in = wait_for_login(page, pause, emit, RESUME)
            if logged_in is not page:
                page.goto(HOME, wait_until='domcontentloaded')
        elif challenge.count() and any(challenge.nth(i).is_visible() for i in range(challenge.count())):
            manual('Trang đang yêu cầu xác minh.')
        else:
            return
    raise RuntimeError('Chưa hoàn tất đăng nhập/xác minh; hãy chạy lại sau khi xử lý trong Edge.')


def dashboard(page, strict=True):
    page.goto(HOME, wait_until='domcontentloaded')
    pause(2)
    check_gate(page)
    for _ in range(8 if strict else 1):
        value = page.evaluate('() => window.dashboard || null')
        if isinstance(value, dict) and ('dailySetPromotions' in value or 'morePromotions' in value):
            return value
        value = parse_dashboard(page.locator('script:not([src])').all_text_contents())
        if value:
            return value
        pause(1)
    if strict:
        raise RuntimeError('Không đọc được dashboard Rewards. Có thể tài khoản chưa tham gia, khu vực chưa hỗ trợ hoặc giao diện đã đổi.')
    return {}


def click_visible(page, selector):
    loc = page.locator(selector)
    for i in range(loc.count()):
        item = loc.nth(i)
        if item.is_visible() and item.is_enabled():
            item.click(timeout=4000)
            return True
    return False


def activity(page, task, navigate=True, depth=0, visited=None):
    emit('Đang mở: ' + task['title'])
    if navigate:
        page.goto(task['url'], wait_until='domcontentloaded')
    pause(4)
    check_gate(page)
    visited = set() if visited is None else visited
    if depth >= 4:
        emit('Đạt giới hạn nhiệm vụ lồng nhau; chưa xác nhận hoàn tất: ' + task['title'])
        return {'status': 'pending', 'reason': 'depth_limit'}
    quest = read_quest(page)
    if quest['actions'] or quest['progress']:
        return run_quest(page, quest, depth, visited)
    parsed = urlparse(page.url)
    if depth > 0 and parsed.hostname in ('rewards.bing.com', 'rewards.microsoft.com') and parsed.path.rstrip('/') in ('', '/earn', '/dashboard'):
        nested = {'tasks': []}
        # A quest CTA returning to Earn is a visit, not permission to recurse through all quests.
        if 'daily' in task['title'].lower() and 'finish' in task.get('label', '').lower():
            run_earn_cards(page, nested, attempted=visited, depth=depth, section='daily')
        elif task.get('label', '').lower() == 'explore now':
            nested['sections'] = explore_dashboard(page)
        else:
            page.evaluate('window.scrollBy(0, window.innerHeight)')
            pause(3)
            nested['status'] = 'visited'
        return nested
    # Only handle known Rewards controls; never click arbitrary page buttons.
    click_visible(page, '#rqStartQuiz')
    pause(1)
    for _ in range(15):
        check_gate(page)
        answer = page.evaluate('''() => {
            const r = window._w?.rewardsQuizRenderInfo || window.rewardsQuizRenderInfo;
            return r?.correctAnswer ?? null;
        }''')
        options = page.locator('[id^="rqAnswerOption"]')
        if not options.count() or not any(options.nth(i).is_visible() for i in range(options.count())):
            break
        chosen = None
        for i in range(options.count()):
            option = options.nth(i)
            if not option.is_visible():
                continue
            if answer is not None and (option.inner_text().strip() == str(answer).strip()
                                       or option.get_attribute('data-option') == str(answer)):
                chosen = option
                break
        if chosen is None:
            if depth > 0:
                emit('Quiz chưa có bộ xử lý phù hợp; ghi chưa hoàn tất và tiếp tục các task còn lại trong quest.')
                return {'status': 'pending', 'reason': 'unsupported_quiz'}
            manual('Quiz/poll cần chọn đáp án trên trang.')
            break
        chosen.click(timeout=4000)
        pause(2)
        click_visible(page, '#rqNextQuestion, #rqFinishQuiz')
        pause(1)
    pause(3)


def explore_dashboard(page):
    opened = []
    def close_information():
        for _ in range(4):
            dialogs = page.get_by_role('dialog')
            closed = False
            for i in range(dialogs.count()):
                dialog = dialogs.nth(i)
                close = dialog.get_by_role('button', name=re.compile(r'^(close|đóng)$', re.I))
                if dialog.is_visible() and close.count() and close.first.is_visible():
                    close.first.click(timeout=5000)
                    page.wait_for_timeout(250)
                    closed = True
                    break
            if not closed:
                return
    for name in ('Your perks', 'Your progress', 'Daily set', 'Your activity', 'Featured redemptions', 'Achievements', 'Level benefits'):
        close_information()
        control = page.get_by_role('button', name=re.compile('^' + re.escape(name) + r'(?:\s|$)', re.I)).first
        if not control.count() or not control.is_visible():
            continue
        control.scroll_into_view_if_needed()
        if control.get_attribute('aria-expanded') == 'false':
            emit('Mở mục dashboard: ' + name)
            control.click(timeout=5000)
            pause(2)
            close_information()
        opened.append(name)
    return opened


def run_quest(page, initial, depth, visited):
    key = 'active-quest:' + page.url
    if key in visited:
        return {'status': 'pending', 'reason': 'quest_cycle'}
    visited.add(key)
    try:
        return _run_quest(page, initial, depth, visited)
    finally:
        visited.discard(key)


def _run_quest(page, initial, depth, visited):
    quest_url = page.url
    attempts, results = {}, []
    state = initial
    reason = 'step_limit'
    for _ in range(30):
        pause(.1)
        progress = state['progress']
        if progress and progress['total'] > 0 and progress['done'] == progress['total']:
            reason = 'all_tasks_complete'
            break
        candidates = [a for a in state['actions'] if not a['complete'] and a.get('available', True)
                      and attempts.get(a['id'], 0) < 2]
        # Visit every row first. Only then retry rows that did not receive credit.
        next_action = min(candidates, key=lambda a: attempts.get(a['id'], 0), default=None)
        if not next_action:
            reason = 'unrecognized_or_unavailable_tasks' if not state['actions'] else 'retries_exhausted'
            break
        # Re-read immediately before acting: the server may have credited another tab.
        latest = read_quest(page)
        fresh = next((a for a in latest['actions'] if a['id'] == next_action['id']), None)
        if not fresh or fresh['complete'] or not fresh.get('available', True):
            emit('Bỏ qua task đã hoàn tất hoặc vừa đổi trạng thái: ' + next_action['title'])
            state = latest
            continue
        next_action = fresh
        attempts[next_action['id']] = attempts.get(next_action['id'], 0) + 1
        emit(f'Quest — {next_action["title"]}: bấm {next_action["label"]} (lần {attempts[next_action["id"]]}/2)')
        before = set(page.context.pages)
        result = {'title': next_action['title'], 'button': next_action['label'], 'attempt': attempts[next_action['id']], 'status': 'pending'}
        try:
            target = page.locator(f'[data-rewards-runner="{next_action["token"]}"]')
            target.scroll_into_view_if_needed()
            ensure_pending(target)
            if next_action.get('url', '').startswith('ms-search:'):
                child = None
                result['detail'] = {'status': 'pending', 'reason': 'edge_only_windows_search_required'}
                emit('Bỏ qua task yêu cầu Windows Search; app chỉ dùng tab Edge: ' + next_action['title'])
            elif next_action.get('label', '').lower() == 'install now':
                result['detail'] = {'status': 'pending', 'reason': 'desktop_app_required'}
                child = None
                emit('Task yêu cầu ứng dụng Rewards Desktop; chưa được hoàn tất trên web.')
            elif target.evaluate('(el) => el.tagName === "A" && !!el.href'):
                child = open_task_tab(page, next_action)
            else:
                target.click(timeout=10000)
                page.wait_for_timeout(750)
                opened = [p for p in page.context.pages if p not in before]
                child = opened[-1] if opened else page
            if child is not None:
                child.wait_for_load_state('domcontentloaded')
                child.bring_to_front()
            if child is not None and (child.url != quest_url or child is not page):
                result['detail'] = activity(child, next_action, navigate=False, depth=depth + 1, visited=visited)
            elif child is not None:
                # In-place task: allow its completion request to finish, then refresh.
                pause(3)
        except AlreadyCompleted:
            result.update(status='skipped_completed', reason='completed_before_click')
            emit('Bỏ qua task đã có tích xanh: ' + next_action['title'])
        except Stopped:
            raise
        except Exception as exc:
            result['status'] = 'error'
            result['error'] = str(exc).splitlines()[0]
            emit('Lỗi bước quest: ' + result['error'])
        finally:
            for child in list(page.context.pages):
                if child not in before and not child.is_closed():
                    child.close()
        page.bring_to_front()
        page.goto(quest_url, wait_until='domcontentloaded')
        pause(2)
        check_gate(page)
        state = read_quest(page)
        # Hydrated quest panels may appear after DOMContentLoaded, especially after a refresh.
        for _ in range(4):
            if state['actions'] or state['progress']:
                break
            page.wait_for_timeout(500)
            pause(.1)
            state = read_quest(page)
        current = next((a for a in state['actions'] if a['id'] == next_action['id']), None)
        if current and current['complete']:
            result['status'] = 'verified'
        results.append(result)
        progress = state['progress']
        if progress:
            emit(f'Tiến độ quest do trang hiển thị: {progress["done"]}/{progress["total"]}')
        emit(('Đã xác nhận bước quest: ' if result['status'] == 'verified' else 'Chưa xác nhận bước quest: ') + next_action['title'])
    progress = state['progress']
    complete = bool(progress and progress['total'] > 0 and progress['done'] == progress['total'])
    remaining = [a['title'] for a in state['actions'] if not a['complete']]
    blocked = [{'title': a['title'], 'button': a['label'], 'description': a.get('description', ''), 'reason': a.get('reason')}
               for a in state['actions'] if not a['complete'] and not a.get('available', True)]
    for item in blocked:
        if item['reason'] == 'edge_only_windows_search_required':
            emit('Task yêu cầu Windows Search, bỏ qua vì app chỉ dùng Edge: ' + item['title'])
        else:
            emit('Task chưa khả dụng: ' + item['title'] + ' — ' + item['description'])
    if complete:
        emit(f'Quest hoàn tất: {progress["done"]}/{progress["total"]} tasks.')
    else:
        count = f'{progress["done"]}/{progress["total"]}' if progress else 'chưa đọc được tiến độ'
        emit('Quest CHƯA hoàn tất (' + count + '). Task còn lại: ' + (', '.join(remaining) or 'chưa nhận diện hoặc chưa khả dụng'))
    return {'status': 'verified' if complete else 'pending', 'reason': 'all_tasks_complete' if complete else reason,
            'steps': results, 'progress_before': initial['progress'], 'progress_after': progress, 'remaining': remaining, 'blocked': blocked}


def run_earn_cards(home, report, attempted=None, depth=0, section=None):
    context = home.context
    source_url = home.url
    attempted = set() if attempted is None else attempted
    report['quest_scan_finished'] = False
    # Each card is attempted once per run, even when Rewards keeps its + badge.
    for _ in range(100):
        pause(.1)
        if len(attempted) >= 100:
            break
        task = find_card(home, pause, attempted=attempted, section=section)
        if not task:
            report['quest_scan_finished'] = True
            if not attempted:
                home.screenshot(path=str(DATA / 'earn-no-tasks.png'), full_page=True)
                emit('Không tìm được thẻ + điểm. Đã lưu ảnh data/earn-no-tasks.png để kiểm tra giao diện; chưa chạy nhiệm vụ nào.')
            else:
                emit('Đã cuộn hết Earn; không còn thẻ + điểm có thể chạy trong lượt này.')
            return
        attempted.add(task['id'])
        emit(f'Mở thẻ {task["points"]}: {task["title"]}')
        existing = set(context.pages)
        status, error, detail = 'pending', None, None
        try:
            active = open_task_tab(home, task, section=section)
            active.wait_for_load_state('domcontentloaded')
            active.bring_to_front()
            emit('Tab nhiệm vụ đã mở: ' + task['title'])
            detail = activity(active, task, navigate=False, depth=depth, visited=attempted)
        except AlreadyCompleted:
            status = 'verified'
            detail = {'status': 'skipped_completed'}
            emit('Bỏ qua thẻ đã có tích xanh: ' + task['title'])
        except Stopped:
            raise
        except Exception as exc:
            error = str(exc).splitlines()[0]
            status = 'error'
            emit('Lỗi thẻ: ' + error)
        finally:
            for page in list(context.pages):
                if page not in existing and not page.is_closed():
                    page.close()
        home.bring_to_front()
        if section == 'daily':
            home.goto(source_url, wait_until='domcontentloaded')
            pause(2)
            check_gate(home)
        else:
            dashboard(home, strict=False)
        current = find_card(home, pause, key=task['id'], section=section)
        quest_detail = isinstance(detail, dict) and 'steps' in detail
        if quest_detail and detail['status'] == 'verified':
            status = 'verified'
        elif current and current['complete'] and not quest_detail:
            status = 'verified'
        # Absence of a badge/card alone is never proof that points were granted.
        report['tasks'].append({'id': task['id'], 'title': task['title'],
                                'points': task['points'], 'status': status, 'error': error, 'detail': detail})
        emit(('Đã xác nhận hoàn tất: ' if status == 'verified' else 'Đã xử lý, chưa xác nhận hoàn tất: ') + task['title'])
    emit('Đã đạt giới hạn 100 thẻ cho một lượt chạy.')


def open_task_tab(home, task, section=None):
    """Keep Earn in place and perform the real card click, including tracking handlers."""
    target = home.locator(f'[data-rewards-runner="{task["token"]}"]')
    target.scroll_into_view_if_needed()
    ensure_pending(target)
    if target.evaluate('(el) => el.tagName === "A" && !!el.href'):
        previous = target.get_attribute('target')
        target.evaluate('(el) => el.setAttribute("target", "_blank")')
        try:
            with home.expect_popup(timeout=15000) as opened:
                target.click(timeout=10000)
            return opened.value
        finally:
            if not home.is_closed():
                # Completion can remove the clicked button; do not lose the opened tab.
                from playwright.sync_api import Error
                try:
                    target.evaluate('(el, old) => old === null ? el.removeAttribute("target") : el.setAttribute("target", old)', previous, timeout=1000)
                except Error:
                    pass
    # JS cards may navigate the current document. Click them in a separate Earn tab.
    tab = home.context.new_page()
    tab.goto(home.url if section == 'daily' else HOME, wait_until='domcontentloaded')
    check_gate(tab)
    card = find_card(tab, pause, key=task['id'], section=section)
    if not card:
        raise RuntimeError('Không tìm lại được thẻ trong tab nhiệm vụ.')
    before = set(home.context.pages)
    fresh_target = tab.locator(f'[data-rewards-runner="{card["token"]}"]')
    ensure_pending(fresh_target)
    fresh_target.click(timeout=10000)
    tab.wait_for_timeout(750)
    popups = [p for p in home.context.pages if p not in before]
    return popups[-1] if popups else tab


def search_allowed(home, report):
    quota = read_search_quota(home, pause)
    report['search_quota'] = quota
    if quota is None:
        report['search_stop_reason'] = 'quota_unavailable'
        emit('Chưa đọc được Bing search trong Points breakdown. Tạm dừng phần tìm kiếm; các quest khác vẫn tiếp tục.')
        return False
    emit(f'Bing search: {quota["earned"]}/{quota["limit"]} điểm hôm nay.')
    if quota['full']:
        report['search_stop_reason'] = 'daily_search_quota_reached'
        emit(f'Bing search đã đủ {quota["earned"]}/{quota["limit"]}. Dừng tìm kiếm, vẫn làm quest còn thiếu.')
        return False
    report.pop('search_stop_reason', None)
    return True


def run_searches(home, report, count, delay):
    if count <= 0 or not search_allowed(home, report):
        return
    queries = [line.strip() for line in (ROOT / 'config' / 'queries.txt').read_text(encoding='utf-8-sig').splitlines()
               if line.strip() and not line.lstrip().startswith('#')]
    queries = list(dict.fromkeys(queries))[:count]
    emit(f'Bắt đầu {len(queries)} tìm kiếm, mỗi lượt trong một tab mới.')
    for i, query in enumerate(queries, 1):
        pause(.1)
        tab = home.context.new_page()
        try:
            tab.bring_to_front()
            emit(f'Mở tab tìm kiếm {i}/{len(queries)}: {query}')
            tab.goto('https://www.bing.com/', wait_until='domcontentloaded')
            check_gate(tab)
            method = submit_search(tab, query)
            pause(2)
            check_gate(tab)
            report['searches_sent'] += 1
            emit(f'Đã vào trang kết quả {i}/{len(queries)} ({method}): {query}')
            pause(delay)
        except Stopped:
            raise
        except Exception as exc:
            report.setdefault('search_errors', []).append({'query': query, 'error': str(exc).splitlines()[0]})
            if not tab.is_closed():
                try:
                    tab.screenshot(path=str(DATA / 'search-failed.png'))
                except Exception:
                    pass
            emit('Tìm kiếm chưa thành công: ' + str(exc).splitlines()[0])
            raise
        finally:
            if not tab.is_closed():
                tab.close()
            if not home.is_closed():
                home.bring_to_front()
        if not search_allowed(home, report):
            return


def run_streaks(home, report, delay):
    def refresh(name):
        home.goto(HOME, wait_until='domcontentloaded')
        pause(2)
        check_gate(home)
        return open_streak(home, name, pause)

    for name in STREAK_ORDER:
        emit(f'Chờ {delay} giây trước streak: {name}')
        pause(delay)
        entry = {'title': name, 'status': 'pending', 'actions': []}
        report.setdefault('streaks', []).append(entry)
        emit('Ưu tiên streak: ' + name)
        try:
            panel = refresh(name)
            entry['progress_before'] = progress = read_streak(panel)
            if progress and progress['total'] > 0 and progress['done'] == progress['total']:
                entry.update(status='verified', progress_after=progress)
                emit(f'{name}: hôm nay đã đủ {progress["done"]}/{progress["total"]}, chuyển streak tiếp theo.')
                continue
            attempts = {}
            for _ in range(6 if name == 'Daily Set Streak' else 1):
                if name == 'Daily Set Streak':
                    cards = home.evaluate(SCAN, {'rootSelector': '[data-rewards-streak-panel="active"]'})
                    candidates = [c for c in cards if c['points'] and not c['complete'] and attempts.get(c['id'], 0) < 2]
                    task = min(candidates, key=lambda c: attempts.get(c['id'], 0), default=None)
                else:
                    task = streak_link(panel, 'Search now' if name == 'Bing Search Streak' else 'Check-in now')
                if not task:
                    entry['reason'] = 'no_available_web_task'
                    break
                if name == 'Bing Search Streak' and not search_allowed(home, report):
                    entry['reason'] = report.get('search_stop_reason')
                    break
                if not task.get('url', '').startswith('https://'):
                    entry['reason'] = 'edge_only_app_action_required'
                    emit(name + ': thao tác này không có liên kết web, giữ chưa hoàn tất trong chế độ chỉ dùng Edge.')
                    break
                if task.get('id'):
                    attempts[task['id']] = attempts.get(task['id'], 0) + 1
                emit(f'Chờ {delay} giây trước khi mở: {task["title"]}')
                pause(delay)
                before = set(home.context.pages)
                step = {'title': task['title']}
                entry['actions'].append(step)
                try:
                    emit(name + ' — mở tab: ' + task['title'])
                    tab = open_task_tab(home, task)
                    tab.wait_for_load_state('domcontentloaded')
                    tab.bring_to_front()
                    check_gate(tab)
                    if name == 'Bing Search Streak':
                        queries = [q.strip() for q in (ROOT / 'config' / 'queries.txt').read_text(encoding='utf-8-sig').splitlines()
                                   if q.strip() and not q.lstrip().startswith('#')]
                        if not queries:
                            raise RuntimeError('config/queries.txt chưa có truy vấn để làm Search Streak.')
                        method = submit_search(tab, queries[0])
                        report['searches_sent'] = report.get('searches_sent', 0) + 1
                        step.update(query=queries[0], submit_method=method)
                        emit('Search Streak đã vào trang kết quả: ' + queries[0])
                        pause(delay)
                    else:
                        step['detail'] = activity(tab, task, navigate=False, depth=1)
                        if name == 'Bing App Streak' and urlparse(task['url']).hostname == 'bingapp.microsoft.com':
                            step['reason'] = 'bing_mobile_app_required'
                            entry['reason'] = 'bing_mobile_app_required'
                except AlreadyCompleted:
                    step['status'] = 'skipped_completed'
                    emit('Bỏ qua task streak đã có tích xanh: ' + task['title'])
                finally:
                    for tab in list(home.context.pages):
                        if tab not in before and not tab.is_closed():
                            tab.close()
                panel = refresh(name)
                progress = read_streak(panel)
                if name == 'Bing Search Streak':
                    search_allowed(home, report)
                if progress:
                    emit(f'{name}: tiến độ hôm nay {progress["done"]}/{progress["total"]}.')
                if progress and progress['total'] > 0 and progress['done'] == progress['total']:
                    entry['status'] = 'verified'
                    break
            entry['progress_after'] = progress
            if entry['status'] != 'verified':
                if name == 'Bing App Streak':
                    entry.setdefault('reason', 'app_checkin_not_confirmed')
                emit(name + ': chưa được trang xác nhận hoàn tất; chuyển sang mục tiếp theo.')
        except Stopped:
            raise
        except Exception as exc:
            entry.update(status='error', error=str(exc).splitlines()[0])
            emit('Lỗi streak ' + name + ': ' + str(exc).splitlines()[0])
    home.goto(HOME, wait_until='domcontentloaded')
    pause(2)


def finish_routine(report):
    quota = report.get('search_quota') or {}
    pending = [item['title'] for item in report.get('streaks', []) + report.get('tasks', [])
               if item.get('status') not in ('verified', 'skipped_completed')]
    search_complete = quota.get('full') is True
    quests_checked = report.get('quest_scan_finished', False)
    complete = search_complete and quests_checked and not pending
    report['completion'] = {'search_complete': search_complete, 'quests_checked': quests_checked,
                            'remaining_tasks': pending, 'all_verified': complete}
    report['stop_reason'] = 'search_and_quests_complete' if complete else 'available_work_checked'
    if complete:
        emit('Search đã đủ hạn mức và các quest đã kiểm tra đều hoàn tất. Tự dừng lượt chạy.')
    else:
        points = f'{quota["earned"]}/{quota["limit"]}' if quota else 'chưa đọc được'
        emit(f'Kết thúc lượt kiểm tra: Bing search {points}, còn {len(pending)} mục chưa xác nhận. Tự dừng và lưu phần còn thiếu; chưa báo hoàn tất toàn bộ.')


def run_daily_routine(home, report, searches, delay, continue_searches=True):
    emit('Trang Earn đã mở. Chờ 5 giây trước khi bắt đầu.')
    pause(5)
    search_allowed(home, report)
    emit('Bắt đầu ba streak trước các quest phía dưới.')
    run_streaks(home, report, delay)
    emit(f'Chờ {delay} giây trước khi chuyển xuống các quest.')
    pause(delay)
    emit('Đã xử lý ba streak; bắt đầu các quest và thẻ + điểm phía dưới.')
    run_earn_cards(home, report)
    if not continue_searches:
        report['stop_reason'] = 'quests_checked'
        emit('Đã kiểm tra hết quest khả dụng. Tự dừng và lưu báo cáo; các task chưa hoàn tất vẫn được ghi riêng.')
        return
    remaining = max(0, searches - report.get('searches_sent', 0))
    if remaining:
        run_searches(home, report, remaining, delay)
    else:
        search_allowed(home, report)
    finish_routine(report)


def run(args):
    global DATA, STOP, RESUME
    previous = DATA, STOP, RESUME
    account_id = getattr(args, 'account', 'default')
    account_data = account_directory(DATA, account_id)
    try:
        DATA = account_data
        DATA.mkdir(parents=True, exist_ok=True)
        STOP, RESUME = DATA / 'stop', DATA / 'resume'
        return run_account(args, account_id)
    finally:
        DATA, STOP, RESUME = previous


def run_account(args, account_id):
    from playwright.sync_api import sync_playwright
    report = {'account_id': account_id, 'started': time.strftime('%Y-%m-%d %H:%M:%S'), 'tasks': [], 'searches_sent': 0}
    with sync_playwright() as p:
        context = p.chromium.launch_persistent_context(
            str(DATA / 'edge-profile'), channel='msedge', headless=False,
            viewport={'width': 1280, 'height': 850}, accept_downloads=False,
        )
        context.set_default_timeout(10000)
        context.set_default_navigation_timeout(30000)
        try:
            switching = getattr(args, 'switch_account', False)
            if switching:
                (DATA / 'session-ready').unlink(missing_ok=True)
                clear_identity(DATA, account_id, emit)
                prepare_account_login(context)
            home = context.pages[0] if context.pages else context.new_page()
            if switching:
                for old_page in list(context.pages):
                    if old_page != home:
                        old_page.close()
            home.goto(HOME, wait_until='domcontentloaded')
            pause(1)
            if switching:
                open_sign_in(home)
                home = wait_for_login(home, pause, emit, RESUME)
            elif not signed_in(home):
                (DATA / 'session-ready').unlink(missing_ok=True)
                clear_identity(DATA, account_id, emit)
                open_sign_in(home)
                home = wait_for_login(home, pause, emit, RESUME)
            (DATA / 'session-ready').touch()
            publish_identity(home, DATA, account_id, emit)
            if args.login or switching:
                emit('Đã lưu phiên đăng nhập. Bấm Bắt đầu trong app khi bạn muốn chạy nhiệm vụ.')
                return
            dashboard(home, strict=False)
            run_daily_routine(home, report, args.searches, args.delay, getattr(args, 'continue_searches', True))
            emit('Đã dừng lượt chạy. Báo cáo giữ kết quả đã xác nhận và những task còn thiếu.')
        finally:
            report['finished'] = time.strftime('%Y-%m-%d %H:%M:%S')
            filename = DATA / ('report-' + time.strftime('%Y%m%d-%H%M%S') + '.json')
            filename.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding='utf-8')
            context.close()


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--login', action='store_true')
    parser.add_argument('--switch-account', action='store_true', help='Open a fresh interactive login in the selected profile; never run tasks.')
    parser.add_argument('--account', default='default', help='Local account ID; each ID uses a separate Edge session.')
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--continue-searches', dest='continue_searches', action='store_true', help='Check quests and daily search quota, then stop (default).')
    mode.add_argument('--quests-only', dest='continue_searches', action='store_false', help='Check quests only; skip extra searches.')
    parser.set_defaults(continue_searches=True)
    parser.add_argument('--searches', type=int, choices=range(0, 61), default=30)
    parser.add_argument('--delay', type=int, choices=range(5, 121), default=15)
    args = parser.parse_args()
    try:
        run(args)
    except Stopped:
        emit('Đã dừng theo yêu cầu.')
    except Exception as exc:
        emit('Lỗi: ' + str(exc))
        raise SystemExit(1)
