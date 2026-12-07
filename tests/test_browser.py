"""Offline Edge integration: no Microsoft account and no real reward actions."""
import unittest
import tempfile
from pathlib import Path
from unittest.mock import patch
from playwright.sync_api import sync_playwright
import worker
from earn_cards import SCAN, find_card
from login_session import signed_in, wait_for_login, open_sign_in
from quest_actions import read_quest
from search_submission import submit_search
from streaks import read_streak, open_streak
from completion import IS_COMPLETE, AlreadyCompleted
from search_quota import read_search_quota
from account_identity import read_identity, publish_identity, clear_identity
import json


class EdgeTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.pw = sync_playwright().start()
        cls.browser = cls.pw.chromium.launch(channel='msedge', headless=True)

    @classmethod
    def tearDownClass(cls):
        cls.browser.close()
        cls.pw.stop()

    def setUp(self):
        self.context = self.browser.new_context()
        self.page = self.context.new_page()

    def tearDown(self):
        self.context.close()

    def test_identity_reads_account_menu_and_does_not_use_unrelated_page_emails(self):
        self.page.route('**/*', lambda route: route.fulfill(content_type='text/html', body='''
            <meta charset="utf-8">
            <script>window.dashboard={userStatus:{isSignedIn:true}}</script>
            <p>Contact: unrelated@example.org</p>
            <button id="mectrl_main_trigger" aria-expanded="false" onclick="
                document.getElementById('details').innerHTML=
                '<div id=mectrl_currentAccount_primary>Người thử nghiệm</div><div id=mectrl_currentAccount_secondary>tester@example.org</div>';
                this.setAttribute('aria-expanded','true');">Account</button>
            <div id="details"></div>
        '''))
        self.page.goto(worker.HOME)
        identity=read_identity(self.page)
        self.assertEqual(identity, {'name':'Người thử nghiệm', 'email':'tester@example.org'})
        with tempfile.TemporaryDirectory(dir=worker.ROOT) as folder:
            first=Path(folder) / 'one'; first.mkdir()
            second=Path(folder) / 'two'; second.mkdir()
            events=[]
            publish_identity(self.page, first, 'a'*32, lambda msg, **kw: events.append(kw))
            saved=json.loads((first / 'identity.json').read_text(encoding='utf-8'))
            self.assertEqual(saved['profile_id'], 'a'*32)
            self.assertEqual(saved['email'], 'tester@example.org')
            self.assertFalse((second / 'identity.json').exists())
            clear_identity(first, 'a'*32, lambda msg, **kw: events.append(kw))
            self.assertFalse((first / 'identity.json').exists())
            self.assertEqual(events[-1]['account_identity']['status'], 'signed_out')

    def test_identity_unknown_never_uses_an_email_in_the_page_body(self):
        self.page.route('**/*', lambda route: route.fulfill(content_type='text/html', body='''
            <script>window.dashboard={userStatus:{isSignedIn:true}}</script>
            <p>support@example.org</p>
        '''))
        self.page.goto(worker.HOME)
        self.assertEqual(read_identity(self.page), {'name':'', 'email':''})

    def test_identity_does_not_open_external_account_page(self):
        self.page.route('**/*', lambda route: route.fulfill(content_type='text/html', body='''
            <script>window.dashboard={userStatus:{isSignedIn:true}}</script>
            <a id="id_l" href="https://account.microsoft.com/">Account</a>
        '''))
        self.page.goto(worker.HOME)
        self.assertEqual(read_identity(self.page), {'name':'', 'email':''})
        self.assertEqual(self.page.url, worker.HOME)

    def test_identity_reads_new_rewards_profile_dialog_after_delayed_load(self):
        self.page.route('**/*', lambda route: route.fulfill(content_type='text/html', body='''
            <button aria-label="New User. 3,928 points. View profile" onclick="setTimeout(() => {
                document.querySelector('#overlay').innerHTML =
                '<section role=dialog><a href=/auth/logout>Sign out</a><p class=pii>New User</p><p class=pii>new@example.org</p></section>';
            }, 600)">Profile</button>
            <p>unrelated@example.org</p><div id="overlay"></div>
            <script>document.addEventListener('keydown', e => {if(e.key==='Escape') document.querySelector('#overlay').innerHTML='';});</script>
        '''))
        self.page.goto(worker.HOME)
        self.assertTrue(signed_in(self.page))
        self.assertEqual(read_identity(self.page), {'name':'New User', 'email':'new@example.org'})
        self.assertEqual(self.page.get_by_role('dialog').count(), 0)

    def test_identity_leaves_an_already_open_profile_dialog_open(self):
        self.page.route('**/*', lambda route: route.fulfill(content_type='text/html', body='''
            <section role="dialog"><a href="/auth/logout">Sign out</a>
            <p class="pii">Current User</p><p class="pii">current@example.org</p></section>
        '''))
        self.page.goto(worker.HOME)
        self.assertEqual(read_identity(self.page), {'name':'Current User', 'email':'current@example.org'})
        self.assertEqual(self.page.get_by_role('dialog').count(), 1)

    def test_switch_does_not_accept_existing_account_until_user_confirms(self):
        self.page.route('**/*', lambda route: route.fulfill(content_type='text/html', body='''
            <div id="mectrl_currentAccount_primary">Test account</div>
        '''))
        self.page.goto('https://rewards.bing.com/earn')
        with tempfile.TemporaryDirectory(dir=worker.ROOT) as folder:
            resume = Path(folder) / 'resume'
            resume.touch()  # A stale confirmation must not be accepted.
            calls = []
            def tick(_):
                calls.append(1)
                if len(calls) == 2:
                    resume.touch()
            events = []
            result = wait_for_login(self.page, tick, lambda message, **kw: events.append(kw), resume,
                                    require_confirmation=True)
            self.assertEqual(len(calls), 2)
            self.assertIs(result, self.page)
            self.assertTrue(any(event.get('waiting') for event in events))
            self.assertFalse(resume.exists())

    def test_switch_opens_rewards_own_sign_in_action(self):
        self.page.route('**/*', lambda route: route.fulfill(content_type='text/html', body='''
            <meta charset="utf-8"><button onclick="document.body.dataset.login='opened'">Đăng nhập</button>
        '''))
        self.page.goto('https://rewards.bing.com/earn')
        open_sign_in(self.page)
        self.assertEqual(self.page.evaluate('document.body.dataset.login'), 'opened')

    def test_read_dashboard_from_actual_dom(self):
        self.page.route('**/*', lambda route: route.fulfill(content_type='text/html', body='''
          <script>var dashboard = {"dailySetPromotions": {}, "morePromotions": []};</script>
        '''))
        with patch('worker.pause'):
            self.assertEqual(worker.dashboard(self.page)['morePromotions'], [])

    def test_login_requires_account_evidence_not_just_rewards_url(self):
        self.page.route('**/*', lambda route: route.fulfill(content_type='text/html', body='<h1>Earn</h1>'))
        self.page.goto(worker.HOME)
        self.assertFalse(signed_in(self.page))
        self.page.evaluate('window.dashboard = {userStatus: {userId: "fixture"}}')
        self.assertTrue(signed_in(self.page))

    def test_resume_does_not_confirm_a_guest_rewards_page(self):
        self.page.route('**/*', lambda route: route.fulfill(content_type='text/html', body='<h1>Earn</h1>'))
        self.page.goto(worker.HOME)
        with tempfile.TemporaryDirectory(dir=worker.ROOT) as folder:
            resume=Path(folder) / 'resume'
            calls=[]
            def stop_check(_):
                calls.append(1)
                if len(calls) == 1:
                    resume.touch()
                else:
                    raise worker.Stopped()
            with self.assertRaises(worker.Stopped):
                wait_for_login(self.page, stop_check, lambda *args, **kwargs: None, resume)
            self.assertEqual(len(calls), 2)

    def test_login_auto_detected_after_redirect_without_resume_click(self):
        self.page.route('**/*', lambda route: route.fulfill(content_type='text/html', body=(
            '<script>window.dashboard = {userStatus: {isSignedIn: true}};</script>'
            if route.request.url == worker.HOME else
            '<script>setTimeout(() => location.href="https://rewards.bing.com/earn", 100)</script>'
        )))
        self.page.goto('https://login.live.com/signin')
        with tempfile.TemporaryDirectory(dir=worker.ROOT) as folder, patch('worker.emit') as emit:
            resume = Path(folder) / 'resume'
            result = wait_for_login(self.page, lambda _: None, emit, resume)
            self.assertIs(result, self.page)
            self.assertFalse(resume.exists())
            self.assertFalse(emit.call_args.kwargs['waiting'])

    def test_new_earn_layout_with_points_and_redeem_is_ready(self):
        self.page.route('**/*', lambda route: route.fulfill(content_type='text/html', body='''
          <nav><a href="/redeem">Redeem</a></nav><main><span>+5</span></main>
        '''))
        self.page.goto(worker.HOME)
        self.assertTrue(signed_in(self.page))
        self.page.evaluate('document.body.insertAdjacentHTML("beforeend", "<button>Sign in</button>")')
        self.assertFalse(signed_in(self.page))

    def test_search_opens_a_fresh_tab_for_each_query(self):
        requests, tabs = [], []
        context = self.page.context
        context.on('page', lambda page: tabs.append(page))
        def respond(route):
            requests.append(route.request.url)
            route.fulfill(content_type='text/html; charset=utf-8', body='''
              <form action="https://www.bing.com/search"><input id="sb_form_q" name="q"></form>
            ''')
        context.route('**/*', respond)
        self.page.goto(worker.HOME)
        report = {'searches_sent': 0}
        with patch('worker.pause'), patch('worker.emit'), patch('worker.search_allowed', return_value=True):
            worker.run_searches(self.page, report, 2, 5)
        self.assertEqual(report['searches_sent'], 2)
        self.assertEqual(len(tabs), 2)
        self.assertTrue(all(tab.is_closed() for tab in tabs))
        self.assertEqual(self.page.url, worker.HOME)
        self.assertEqual(len([url for url in requests if '/search?' in url]), 2)

    def test_search_multiline_box_submits_with_search_button(self):
        self.context.route('**/*', lambda route: route.fulfill(content_type='text/html; charset=utf-8', body='''
          <form id="sb_form" action="https://www.bing.com/search">
            <textarea id="sb_form_q" name="q"></textarea><button id="sb_form_go" type="submit">Search</button>
          </form>
        '''))
        self.page.goto('https://www.bing.com/')
        self.assertEqual(submit_search(self.page, 'công thức nấu phở bò', timeout_ms=300), 'search_button')
        self.assertIn('/search?', self.page.url)

    def test_points_breakdown_reads_search_quota_and_closes_its_tab(self):
        self.context.route('**/*', lambda route: route.fulfill(content_type='text/html; charset=utf-8', body='''
          <button onclick="document.querySelector('dialog').showModal()">Today's points 168 Points breakdown</button>
          <dialog><h2>Points breakdown</h2><p>Today's points 168</p>
            <table><tr><td>Bing search</td><td>30/30</td></tr><tr><td>Offers</td><td>138</td></tr></table>
          </dialog>
        '''))
        self.page.goto(worker.HOME)
        result = read_search_quota(self.page, lambda _: None)
        self.assertEqual(result, {'earned': 30, 'limit': 30, 'full': True})
        self.assertEqual(len(self.context.pages), 1)
        self.assertEqual(self.page.url, worker.HOME)

    def test_search_that_only_fills_text_is_not_successful(self):
        self.context.route('**/*', lambda route: route.fulfill(content_type='text/html', body='''
          <textarea id="sb_form_q"></textarea>
        '''))
        self.page.goto('https://www.bing.com/')
        with self.assertRaisesRegex(RuntimeError, 'chưa chuyển sang trang kết quả'):
            submit_search(self.page, 'thời tiết hôm nay', timeout_ms=150)

    def test_login_uses_authenticated_new_tab(self):
        context = self.page.context
        context.route('**/*', lambda route: route.fulfill(content_type='text/html', body=(
            '<a href="https://login.live.com/logout">Sign out</a>'
            if route.request.url == worker.HOME else '<h1>Login</h1>'
        )))
        self.page.goto('https://login.live.com/signin')
        other = context.new_page()
        other.goto(worker.HOME)
        try:
            with tempfile.TemporaryDirectory(dir=worker.ROOT) as folder, patch('worker.emit') as emit:
                result = wait_for_login(self.page, lambda _: None, emit, Path(folder) / 'resume')
                self.assertIs(result, other)
        finally:
            other.close()

    def test_known_quiz_uses_published_answer(self):
        self.page.route('**/*', lambda route: route.fulfill(content_type='text/html', body='''
          <script>window._w = {rewardsQuizRenderInfo: {correctAnswer: "B"}};</script>
          <button id="rqStartQuiz" onclick="document.querySelector('#answers').hidden=false;this.remove()">Start</button>
          <div id="answers" hidden>
          <button id="rqAnswerOption0" onclick="window.wrong=true">A</button>
          <button id="rqAnswerOption1" onclick="window.finished=true;document.querySelector('#answers').hidden=true">B</button>
          </div>
        '''))
        with patch('worker.pause'), patch('worker.emit'), patch('worker.manual') as manual:
            worker.activity(self.page, {'title': 'Fixture', 'url': 'https://www.bing.com/test'})
            self.assertTrue(self.page.evaluate('window.finished === true'))
            self.assertFalse(self.page.evaluate('window.wrong === true'))
            manual.assert_not_called()

    def test_unknown_quiz_requests_manual_input(self):
        self.page.route('**/*', lambda route: route.fulfill(content_type='text/html', body='''
          <button id="rqAnswerOption0" onclick="window.clicked=true">Unknown answer</button>
        '''))
        with patch('worker.pause'), patch('worker.emit'), patch('worker.manual') as manual:
            worker.activity(self.page, {'title': 'Fixture', 'url': 'https://www.bing.com/test'})
            manual.assert_called_once()
            self.assertFalse(self.page.evaluate('window.clicked === true'))
        with patch('worker.pause'), patch('worker.emit'), patch('worker.manual') as manual:
            result = worker.activity(self.page, {'title': 'Fixture', 'url': 'https://www.bing.com/test'}, depth=1)
            manual.assert_not_called()
            self.assertEqual(result['reason'], 'unsupported_quiz')

    def test_only_unlocked_plus_cards_are_eligible(self):
        self.page.set_content('''<main>
          <a href="https://www.bing.com/one"><h3>Quote of the day</h3><span>+5</span></a>
          <a href="https://www.bing.com/two"><h3>Locked offer</h3><span>+15</span><p>Silver level required</p></a>
          <a href="https://www.bing.com/done"><h3>Already done</h3><span>Completed</span></a>
          <a href="https://www.bing.com/shop"><h3>No points</h3></a>
          <a href="https://www.bing.com/hidden" style="display:none"><h3>Hidden</h3><span>+10</span></a>
        </main>''')
        cards = self.page.evaluate(SCAN)
        pending = [x for x in cards if x['points'] and not x['complete']]
        self.assertEqual([x['title'] for x in pending], ['Quote of the day'])
        completed = [x for x in cards if x['complete']]
        self.assertEqual([x['title'] for x in completed], ['Already done'])

    def test_quest_buttons_are_scoped_to_activities_and_skip_done_rows(self):
        self.page.route('**/*', lambda route: route.fulfill(content_type='text/html', body='''
          <a href="https://www.bing.com/footer">Learn more</a>
          <aside><header><h2>Activities</h2><p>Status: 0/2 tasks</p></header>
            <section><h3>Finish a Daily Set</h3><a href="https://www.bing.com/daily">Finish now</a></section>
            <section data-completed="true"><h3>Learn your level</h3><a href="https://www.bing.com/level">Learn more</a></section>
          </aside>
        '''))
        self.page.goto('https://rewards.bing.com/earn/quest/example')
        state = read_quest(self.page)
        self.assertEqual(len(state['actions']), 2)
        self.assertEqual(state['actions'][0]['title'], 'Finish a Daily Set')
        self.assertFalse(state['actions'][0]['complete'])
        self.assertTrue(state['actions'][1]['complete'])

    def test_quest_clicks_all_four_buttons_and_rechecks_progress(self):
        quest_url = 'https://rewards.bing.com/earn/quest/example'
        rows = ''.join(f'''<section id="r{i}"><h3>Step {i}</h3>
          <a href="https://www.bing.com/step/{i}" onclick="localStorage.setItem('step{i}', 'done')">{label}</a></section>'''
          for i, label in enumerate(['Finish now', 'Earn now', 'Learn more', 'Explore now']))
        quest_html = '''<aside><h2>Activities</h2><p id="status">Status: 0/4 tasks</p>''' + rows + '''</aside><script>
          let done=0; for(let i=0;i<4;i++) if(localStorage.getItem('step'+i)) {
            document.querySelector('#r'+i).setAttribute('data-completed','true'); done++;
          }
          document.querySelector('#status').textContent='Status: '+done+'/4 tasks';
        </script>'''
        requests = []
        def respond(route):
            requests.append(route.request.url)
            route.fulfill(content_type='text/html', body=quest_html if route.request.url == quest_url else '<h1>Step destination</h1>')
        self.context.route('**/*', respond)
        self.page.goto(quest_url)
        with patch('worker.pause'), patch('worker.emit'):
            result = worker.activity(self.page, {'title': 'Dashboard quest'}, navigate=False)
        self.assertEqual([step['button'] for step in result['steps']], ['Finish now', 'Earn now', 'Learn more', 'Explore now'])
        self.assertTrue(all(step['status'] == 'verified' for step in result['steps']))
        self.assertEqual(result['progress_after'], {'done': 4, 'total': 4})
        self.assertEqual(len([url for url in requests if '/step/' in url]), 4)
        self.assertEqual(len(self.context.pages), 1)

    def test_finish_now_processes_earn_subtasks_without_reopening_parent_quest(self):
        quest_url = 'https://rewards.bing.com/earn/quest/daily'
        earn = '''<main>
          <a href="https://rewards.bing.com/earn/quest/daily"><h3>Parent quest</h3><span id="parent">+95</span></a>
          <section><h2>Daily set</h2><a href="https://www.bing.com/daily" onclick="localStorage.setItem('daily','done')"><h3>Daily task</h3><span id="daily">+5</span></a></section>
          <script>if(localStorage.getItem('daily')) {document.getElementById('parent').textContent='Completed';document.getElementById('daily').textContent='Completed';}</script>
        </main>'''
        quest = '''<aside><h2>Activities</h2><p id="status">Status: 0/1 tasks</p><section id="row">
          <h3>Finish a Daily Set</h3><a href="https://rewards.bing.com/earn">Finish now</a></section></aside>
          <script>if(localStorage.getItem('daily')) {document.getElementById('row').setAttribute('data-completed','true');document.getElementById('status').textContent='Status: 1/1 tasks';}</script>'''
        self.context.route('**/*', lambda route: route.fulfill(content_type='text/html', body=(
            earn if route.request.url == worker.HOME else quest if route.request.url == quest_url else '<h1>Daily destination</h1>')))
        self.page.goto(worker.HOME)
        report = {'tasks': []}
        with patch('worker.pause'), patch('worker.emit'):
            worker.run_earn_cards(self.page, report)
        self.assertEqual(len(report['tasks']), 1)
        parent = report['tasks'][0]
        self.assertEqual(parent['status'], 'verified')
        step = parent['detail']['steps'][0]
        self.assertEqual(step['status'], 'verified')
        self.assertEqual(step['detail']['tasks'][0]['title'], 'Daily task')
        self.assertEqual(len(self.context.pages), 1)

    def test_quest_button_handles_navigation_in_same_tab(self):
        quest_url = 'https://rewards.bing.com/earn/quest/button'
        html = '''<aside><h2>Activities</h2><section id="row"><h3>Browse Earn</h3>
          <button onclick="localStorage.setItem('done','1');location.href='https://www.bing.com/learn'">Earn now</button>
          </section><script>if(localStorage.getItem('done')) document.querySelector('#row').setAttribute('data-completed','true');</script></aside>'''
        self.context.route('**/*', lambda route: route.fulfill(content_type='text/html', body=
            html if route.request.url == quest_url else '<h1>Destination</h1>'))
        self.page.goto(quest_url)
        with patch('worker.pause'), patch('worker.emit'):
            result = worker.activity(self.page, {'title': 'Quest'}, navigate=False)
        self.assertEqual(result['steps'][0]['status'], 'verified')
        self.assertEqual(self.page.url, quest_url)

    def test_five_quest_rows_with_same_button_and_url_are_distinct(self):
        rows = ''.join(f'<section><h3>Task {i}</h3><a href="https://www.bing.com/">Earn now</a></section>' for i in range(5))
        self.page.route('**/*', lambda route: route.fulfill(content_type='text/html', body=
            '<aside><h2>Activities</h2><p>Status: 0/5 tasks</p>' + rows + '</aside>'))
        self.page.goto('https://rewards.bing.com/earn/quest/five')
        state = read_quest(self.page)
        self.assertEqual(len(state['actions']), 5)
        self.assertEqual(len({row['id'] for row in state['actions']}), 5)

    def test_completed_quest_counter_is_read_when_buttons_disappear(self):
        self.page.route('**/*', lambda route: route.fulfill(content_type='text/html', body=
            '<aside><h2>Activities</h2><p>Status: 5/5 tasks</p><p>Completed</p></aside>'))
        self.page.goto('https://rewards.bing.com/earn/quest/done')
        self.assertEqual(read_quest(self.page)['progress'], {'done': 5, 'total': 5})

    def test_daily_region_uses_aria_controls_and_excludes_other_sections(self):
        self.page.set_content('''<main>
          <button>Your progress <span>+5</span></button>
          <div><button aria-controls="daily-panel" aria-expanded="true"><span>Daily set</span></button></div>
          <div id="daily-panel"><a href="https://www.bing.com/quiz"><h3>Remaining daily quiz</h3><span>+10</span></a></div>
          <button>Your activity <span>+5</span></button>
          <a href="https://www.bing.com/other"><h3>Other quest</h3><span>+100</span></a>
        </main>''')
        cards = self.page.evaluate(SCAN, {'section': 'daily'})
        self.assertEqual([c['title'] for c in cards], ['Remaining daily quiz'])

    def test_dashboard_explore_opens_real_accordion_controls(self):
        self.page.set_content('''<main>
          <button aria-expanded="false" aria-controls="p" onclick="this.setAttribute('aria-expanded','true')">Your progress +5</button>
          <button aria-expanded="true" aria-controls="d" onclick="this.setAttribute('aria-expanded','false')">Daily set</button>
          <button aria-expanded="false" aria-controls="a" onclick="this.setAttribute('aria-expanded','true')">Your activity +5</button>
          <button onclick="window.claimed=true">Claim</button>
        </main>''')
        with patch('worker.pause'), patch('worker.emit'):
            opened = worker.explore_dashboard(self.page)
        self.assertEqual(opened, ['Your progress', 'Daily set', 'Your activity'])
        self.assertEqual(self.page.get_by_role('button', name='Your progress +5').get_attribute('aria-expanded'), 'true')
        self.assertEqual(self.page.get_by_role('button', name='Daily set').get_attribute('aria-expanded'), 'true')
        self.assertFalse(self.page.evaluate('window.claimed === true'))

    def test_shopping_and_native_quest_labels_are_discovered(self):
        self.page.route('**/*', lambda route: route.fulfill(content_type='text/html; charset=utf-8', body='''
          <aside><h2>Activities</h2><p>Status: 0/3 tasks</p>
          <section><h3>November deals</h3><a href="https://www.bing.com/shop">Shop deals</a></section>
          <section><h3>Day two</h3><p>Wait 24 hours after Day 1.</p><span role="link" aria-disabled="true">View top deals</span></section>
          <section><h3>Recipe search</h3><a href="ms-search://search/?q=spaghetti+recipe&amp;form=ML2XHO">Find recipes</a></section>
          </aside>
        '''))
        self.page.goto('https://rewards.bing.com/earn/quest/sample')
        actions = read_quest(self.page)['actions']
        self.assertEqual(len(actions), 3)
        self.assertTrue(actions[0]['available'])
        self.assertFalse(actions[1]['available'])
        self.assertIn('24 hours', actions[1]['description'])
        self.assertTrue(actions[2]['url'].startswith('ms-search:'))
        self.assertFalse(actions[2]['available'])
        self.assertEqual(actions[2]['reason'], 'edge_only_windows_search_required')

    def test_dashboard_explore_closes_information_modal_before_next_section(self):
        self.page.set_content('''<main>
          <button aria-expanded="false" onclick="this.setAttribute('aria-expanded','true');document.querySelector('dialog').showModal()">Your progress</button>
          <button aria-expanded="false" onclick="this.setAttribute('aria-expanded','true')">Your activity</button>
          <dialog><p>Use Microsoft, earn points</p><button onclick="document.querySelector('dialog').close()">Close</button></dialog>
        </main>''')
        with patch('worker.pause'), patch('worker.emit'):
            opened = worker.explore_dashboard(self.page)
        self.assertEqual(opened, ['Your progress', 'Your activity'])
        self.assertFalse(self.page.locator('dialog').is_visible())

    def test_removed_link_does_not_discard_opened_task_tab(self):
        self.context.route('**/*', lambda route: route.fulfill(content_type='text/html', body='''
          <a data-rewards-runner="disappear" href="https://www.bing.com/destination" onclick="this.remove()">Learn more</a>
        '''))
        self.page.goto('https://rewards.bing.com/earn/quest/example')
        tab = worker.open_task_tab(self.page, {'token': 'disappear'})
        try:
            tab.wait_for_load_state('domcontentloaded')
            self.assertEqual(tab.url, 'https://www.bing.com/destination')
        finally:
            tab.close()

    def test_streak_progress_is_today_counter_not_seven_day_counter(self):
        self.page.set_content('<aside><p>Day 2/7</p><p>Activity: 0/3</p></aside>')
        self.assertEqual(read_streak(self.page.locator('aside')), {'done': 0, 'total': 3})

    def test_green_ticks_without_completed_text_are_skipped(self):
        self.page.set_content('''<main>
          <a href="https://www.bing.com/done"><h3>Green only</h3><span>+5</span>
            <div class="bg-statusSuccessRewardsBg"><svg viewBox="0 0 7 6"><path d="m1.147 2.919 1.788 1.953 3.25-3.743"></path></svg></div>
          </a>
          <a href="https://www.bing.com/numeric"><h3>Numeric completed badge</h3>
            <div class="bg-statusSuccessRewardsBg"><svg viewBox="0 0 7 6"><path d="m1.147 2.919 1.788 1.953 3.25-3.743"></path></svg><p>10</p></div>
          </a>
          <a href="https://www.bing.com/pending"><h3>Pending</h3><span>+5</span><img alt="green tree"></a>
        </main>''')
        cards = self.page.evaluate(SCAN)
        self.assertEqual([c['title'] for c in cards if c['complete']], ['Green only', 'Numeric completed badge'])
        self.assertEqual(find_card(self.page, lambda _: None)['title'], 'Pending')

    def test_partial_quest_is_not_complete_due_to_one_green_tick(self):
        self.page.set_content('''<article><h3>Quest</h3><p>2/4 tasks</p>
          <span class="bg-statusSuccessRewardsBg"><svg viewBox="0 0 7 6"><path d="m1.147 2.919 1.788 1.953 3.25-3.743"></path></svg></span>
        </article>''')
        self.assertFalse(self.page.locator('article').evaluate(IS_COMPLETE))

    def test_task_credited_before_click_never_opens_another_tab(self):
        self.page.set_content('''<main><a href="https://www.bing.com/done" onclick="window.clicked=true">
          <h3>Delayed credit</h3><span>+5</span></a></main>''')
        task = find_card(self.page, lambda _: None)
        self.page.locator('a').evaluate('''el => el.insertAdjacentHTML('beforeend',
          '<div class="bg-statusSuccessRewardsBg"><svg viewBox="0 0 7 6"><path d="m1.147 2.919 1.788 1.953 3.25-3.743"></path></svg></div>')''')
        with self.assertRaises(AlreadyCompleted):
            worker.open_task_tab(self.page, task)
        self.assertFalse(self.page.evaluate('window.clicked === true'))
        self.assertEqual(len(self.context.pages), 1)

    def test_quest_does_not_click_green_row_with_button_still_visible(self):
        quest_url = 'https://rewards.bing.com/earn/quest/green'
        html = '''<aside><h2>Activities</h2><p id="status">Status: 1/2 tasks</p>
          <section><h3>Already green</h3>
            <svg class="text-statusSuccessTintFg" viewBox="0 0 24 24"><path d="M12 2m3.22 6.97-4.47 4.47"></path></svg>
            <button onclick="localStorage.setItem('wrong','1')">Earn now</button>
          </section>
          <section id="pending"><h3>Remaining task</h3><button onclick="localStorage.setItem('done','1')">Earn now</button></section>
          <script>if(localStorage.getItem('done')) { document.querySelector('#pending').setAttribute('data-completed','true');document.querySelector('#status').textContent='Status: 2/2 tasks'; }</script>
        </aside>'''
        self.context.route('**/*', lambda route: route.fulfill(content_type='text/html; charset=utf-8', body=html))
        self.page.goto(quest_url)
        with patch('worker.pause'), patch('worker.emit'):
            result = worker.activity(self.page, {'title': 'Quest'}, navigate=False)
        self.assertEqual([s['title'] for s in result['steps']], ['Remaining task'])
        self.assertEqual(result['status'], 'verified')
        self.assertIsNone(self.page.evaluate("localStorage.getItem('wrong')"))

    def test_last_pending_row_does_not_inherit_sibling_green_tick(self):
        self.context.route('**/*', lambda route: route.fulfill(content_type='text/html', body='''
          <aside><h2>Activities</h2><p>Status: 1/2 tasks</p><div>
            <section><h3>Already completed row</h3>
              <svg class="text-statusSuccessTintFg" viewBox="0 0 24 24"><path d="M12 2m3.22 6.97-4.47 4.47"></path></svg>
            </section>
            <section><h3>Last pending row</h3><p>Still needs a visit</p><div><a href="https://www.bing.com/remaining">Earn now</a></div></section>
          </div></aside>'''))
        self.page.goto('https://rewards.bing.com/earn/quest/last')
        actions = read_quest(self.page)['actions']
        self.assertEqual(len(actions), 1)
        self.assertEqual(actions[0]['title'], 'Last pending row')
        self.assertFalse(actions[0]['complete'])

    def test_streak_priority_does_all_three_daily_tasks_before_lower_quest(self):
        earn = r'''<main>
          <button onclick="show('search')">Bing Search Streak</button>
          <button onclick="show('daily')">Daily Set Streak</button>
          <button onclick="show('app')">Bing App Streak</button>
          <a href="https://www.bing.com/lower"><h3>Lower quest</h3><span>+50</span></a>
          <dialog id="panel"></dialog>
          <script>
          function show(kind) {
            const panel=document.querySelector('dialog');
            let name, content;
            if(kind==='search') {name='Bing Search Streak';content='<p>Day 2/7 Search: 1/1</p>';}
            if(kind==='daily') {
              name='Daily Set Streak';let done=0;content='';
              for(let i=0;i<3;i++) {const complete=localStorage.getItem('daily'+i);if(complete)done++;
                content+='<a href="https://www.bing.com/daily'+i+'" onclick="localStorage.setItem(\'daily'+i+'\',\'1\')"><h3>Daily task '+i+'</h3><span>'+(complete?'Completed':'+10')+'</span></a>';
              }
              content='<p>Activity: '+done+'/3</p>'+content;
            }
            if(kind==='app') {name='Bing App Streak';content='<p>Check-in: 0/1</p><a href="https://bingapp.microsoft.com/bing">Check-in now</a>';}
            panel.innerHTML='<h2>'+name+'</h2>'+content;panel.showModal();
          }
          </script></main>'''
        requests = []
        def respond(route):
            requests.append(route.request.url)
            route.fulfill(content_type='text/html; charset=utf-8', body=earn if route.request.url == worker.HOME else '<h1>Destination</h1>')
        self.context.route('**/*', respond)
        self.page.goto(worker.HOME)
        self.assertEqual(self.page.evaluate('typeof show'), 'function')
        report = {'searches_sent': 0}
        with patch('worker.pause'), patch('worker.emit'):
            worker.run_streaks(self.page, report, 5)
        self.assertEqual([s['title'] for s in report['streaks']], ['Bing Search Streak', 'Daily Set Streak', 'Bing App Streak'])
        self.assertEqual(report['streaks'][0]['status'], 'verified', report)
        self.assertEqual(report['streaks'][1]['progress_after'], {'done': 3, 'total': 3})
        self.assertEqual(report['streaks'][1]['status'], 'verified')
        self.assertEqual(report['streaks'][2]['status'], 'pending')
        self.assertEqual(len([u for u in requests if '/daily' in u]), 3)
        self.assertFalse(any('/lower' in u for u in requests))
        self.assertFalse(any(u == 'https://www.bing.com/' for u in requests))

    def test_scroll_discovers_lazy_card(self):
        self.page.set_content('''<main style="height:2400px"></main><script>
          addEventListener('scroll', () => {
            if (window.scrollY > 500 && !document.querySelector('a')) {
              document.querySelector('main').insertAdjacentHTML('beforeend',
                '<a style="display:block;margin-top:1800px" href="https://www.bing.com/lazy"><h3>Lazy task</h3><span>+5</span></a>');
            }
          });
        </script>''')
        card = find_card(self.page, lambda _: self.page.wait_for_timeout(40))
        self.assertIsNotNone(card)
        self.assertEqual(card['title'], 'Lazy task')

    def test_badge_outside_link_uses_card_heading(self):
        self.page.set_content('''<main><article>
          <h3>Footer link card</h3><p>Discover a new quote</p>
          <div><span>+5</span><a href="https://www.bing.com/quote">↗</a></div>
        </article></main>''')
        card = find_card(self.page, lambda _: None)
        self.assertEqual(card['title'], 'Footer link card')

    def test_return_to_earn_after_popup_and_same_tab(self):
        context = self.browser.new_context()
        home = context.new_page()
        earn = '''<main>
          <a href="https://www.bing.com/activity/one" target="_blank" onclick="localStorage.setItem('one','done')"><h3>Popup task</h3><span id="one">+5</span></a>
          <a href="https://www.bing.com/activity/two" onclick="localStorage.setItem('two','done')"><h3>Same tab task</h3><span id="two">+10</span></a>
          <a href="https://www.bing.com/activity/pending"><h3>Pending task</h3><span>+5</span></a>
          <a href="https://www.bing.com/activity/locked"><h3>Locked</h3><span>+15</span><p>Silver level required</p></a>
          <script>for(const id of ['one','two']) if(localStorage.getItem(id)) document.getElementById(id).textContent='Completed';</script>
        </main>'''
        context.route('**/*', lambda route: route.fulfill(content_type='text/html',
            body=earn if route.request.url == worker.HOME else '<h1>Activity</h1>'))
        report = {'tasks': []}
        try:
            home.goto(worker.HOME)
            def verify_activity_tab(active, task, navigate, **kwargs):
                self.assertIsNot(active, home)
                self.assertEqual(home.url, worker.HOME)
            with patch('worker.pause'), patch('worker.emit'), patch('worker.activity', side_effect=verify_activity_tab):
                worker.run_earn_cards(home, report)
            self.assertEqual([x['title'] for x in report['tasks']], ['Popup task', 'Same tab task', 'Pending task'])
            self.assertEqual([x['status'] for x in report['tasks']], ['verified', 'verified', 'pending'])
            self.assertEqual(home.url, worker.HOME)
            self.assertEqual(len(context.pages), 1)
        finally:
            context.close()
