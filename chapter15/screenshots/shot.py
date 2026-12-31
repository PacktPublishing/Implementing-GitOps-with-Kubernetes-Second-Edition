#!/usr/bin/env python3
"""Screenshots of the lab UIs and of terminal output, with Playwright and the local Chrome.

  shot.py ui   <name> <url> [--login argocd|kargo|sveltos|gitea|openriti] [--wait TEXT] [--click TEXT]... [--sleep S]
  shot.py term <name> <title>  < output.txt      # renders terminal output as an image

Images go to chapter15/screenshots/<name>.png. Needs: pip install playwright (uses channel=chrome).
"""
import argparse, html, json, os, re, subprocess, sys, time, urllib.request
from playwright.sync_api import sync_playwright

HERE = os.path.dirname(os.path.abspath(__file__))
STATE = os.path.join(HERE, '..', '.work', 'pw')
os.makedirs(STATE, exist_ok=True)
W, H = 1600, 1000


def argocd_token():
    req = urllib.request.Request('http://127.0.0.1:8080/api/v1/session', method='POST',
        data=json.dumps({'username': 'admin', 'password': 'chapter15'}).encode(),
        headers={'Content-Type': 'application/json'})
    return json.load(urllib.request.urlopen(req))['token']


def sveltos_token():
    return subprocess.run([os.path.join(HERE, '..', '30-sveltos', 'dashboard-token.sh'), '--raw'],
                          capture_output=True, text=True, check=True).stdout.strip().splitlines()[-1]


def settle(page, ms=10000):
    try: page.wait_for_load_state('networkidle', timeout=ms)
    except Exception: pass   # Gitea and some dashboards keep a connection open


def login(ctx, page, kind):
    if kind == 'argocd':
        ctx.add_cookies([{'name': 'argocd.token', 'value': argocd_token(), 'domain': '127.0.0.1', 'path': '/'}])
    elif kind == 'gitea':
        page.goto('http://127.0.0.1:3000/user/login')
        page.fill('#user_name', 'gitops'); page.fill('#password', 'gitops-demo-2026')
        page.click('form button.primary'); settle(page)
    elif kind == 'kargo':
        page.goto('http://127.0.0.1:8081/login'); settle(page)
        page.fill('input[type=password]', 'admin'); page.keyboard.press('Enter')
        page.wait_for_url(lambda u: '/login' not in u, timeout=30000)
    elif kind == 'sveltos':   # token is kept in localStorage
        page.goto('http://127.0.0.1:8082/login'); settle(page)
        page.get_by_placeholder('Paste your token').fill(sveltos_token())
        page.get_by_role('button', name='Sign In').click()
        page.wait_for_url(lambda u: '/login' not in u, timeout=30000); settle(page)
    elif kind == 'openriti':   # portal -> ThunderID sign-in -> back to the portal (60-openriti/forward.sh must run)
        page.goto('http://openchoreo.localhost:8090/'); settle(page)
        page.get_by_role('button', name='Sign In').click()
        page.wait_for_url(lambda u: 'thunder.' in u, timeout=30000); settle(page)
        page.fill('input[name=username]', 'admin@openchoreo.dev'); page.fill('input[name=password]', 'Admin@123')
        page.click('button[type=submit]')
        page.wait_for_url(lambda u: u.startswith('http://openchoreo.localhost:8090'), timeout=60000); settle(page)


def ui(a):
    with sync_playwright() as p:
        b = p.chromium.launch(channel='chrome')
        sf = os.path.join(STATE, f'{a.login}.json') if a.login else None
        ctx = b.new_context(viewport={'width': a.width, 'height': a.height}, device_scale_factor=2,
                            storage_state=sf if sf and os.path.exists(sf) and a.login != 'argocd' else None)
        page = ctx.new_page()
        if a.login and (a.login == 'argocd' or not os.path.exists(sf)):
            login(ctx, page, a.login)
        page.goto(a.url); settle(page)
        if a.login and '/login' in page.url and a.login != 'argocd':
            login(ctx, page, a.login); page.goto(a.url); settle(page)
        if sf: ctx.storage_state(path=sf)
        for c in a.click or []:
            page.get_by_text(c, exact=False).first.click(); page.wait_for_timeout(1500)
        if a.wait:
            page.get_by_text(a.wait, exact=False).first.wait_for(timeout=60000)
        page.wait_for_timeout(int(a.sleep * 1000))
        out = os.path.join(HERE, a.name + '.png'); page.screenshot(path=out, full_page=a.full)
        print(out); b.close()


ANSI = re.compile(r'\x1b\[[0-9;]*m')

def term(a):
    lines = []
    for raw in sys.stdin.read().rstrip('\n').splitlines():
        raw = ANSI.sub('', raw)
        if len(raw) > a.cols: raw = raw[:a.cols - 1] + '…'
        t = html.escape(raw)
        if t.startswith('==&gt;'): t = f'<span class="h">{t}</span>'
        elif t.startswith('$ '): t = f'<span class="p">$</span> <span class="c">{t[2:]}</span>'
        lines.append(t)
    doc = f'''<html><body><div id="t"><div class="bar"><i></i><i></i><i></i><span>{html.escape(a.title)}</span></div>
<pre>{chr(10).join(lines)}</pre></div></body></html>
<style>body{{margin:0;background:#fff;padding:24px;display:inline-block}}
#t{{background:#1e1e2e;border-radius:10px;box-shadow:0 6px 24px #0003;overflow:hidden;width:{a.width - 48}px}}
.bar{{background:#2e2e3e;padding:10px 14px;color:#aab;font:13px -apple-system,sans-serif}}
.bar i{{display:inline-block;width:12px;height:12px;border-radius:6px;margin-right:6px;background:#f55}}
.bar i:nth-child(2){{background:#fb3}} .bar i:nth-child(3){{background:#3c5;margin-right:14px}}
pre{{margin:0;padding:16px 20px;color:#dde;font:14px/1.45 Menlo,monospace;white-space:pre-wrap}}
.h{{color:#d7a6ff;font-weight:bold}} .p{{color:#7ee787}} .c{{color:#fff}}</style>'''
    with sync_playwright() as p:
        b = p.chromium.launch(channel='chrome')
        page = b.new_page(viewport={'width': a.width, 'height': 200}, device_scale_factor=2)
        page.set_content(doc)
        out = os.path.join(HERE, a.name + '.png'); page.locator('body').screenshot(path=out)
        print(out); b.close()


if __name__ == '__main__':
    ap = argparse.ArgumentParser(); sp = ap.add_subparsers(dest='cmd', required=True)
    u = sp.add_parser('ui'); u.add_argument('name'); u.add_argument('url')
    u.add_argument('--login'); u.add_argument('--wait'); u.add_argument('--click', action='append')
    u.add_argument('--sleep', type=float, default=2); u.add_argument('--full', action='store_true')
    u.add_argument('--width', type=int, default=W); u.add_argument('--height', type=int, default=H)
    t = sp.add_parser('term'); t.add_argument('name'); t.add_argument('title'); t.add_argument('--width', type=int, default=1100); t.add_argument('--cols', type=int, default=132)
    a = ap.parse_args(); ui(a) if a.cmd == 'ui' else term(a)
