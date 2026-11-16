#!/usr/bin/env python3
"""Scan the real project portfolio into landscape/src/projects.generated.json.
Read-only: local git, Claude Code transcripts (via tools/parse_sessions.py), optional GitHub through `gh`.
Run: python3 tools/scan_projects.py [--gh] [--root DIR] [--out FILE] [--owners a,b] [--names names.json] [--overrides overrides.json]
Fields that need GitHub (prs, ci) are null / "unknown" unless --gh reached the repo, so the app can tell "no data" from a real zero."""
import collections, datetime, glob, json, os, re, subprocess, sys, time, argparse
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path[:0] = [HERE]
ap = argparse.ArgumentParser()
ap.add_argument('--gh', action='store_true'); ap.add_argument('--root'); ap.add_argument('--out'); ap.add_argument('--owners', default='')
ap.add_argument('--names'); ap.add_argument('--overrides'); ap.add_argument('--display')
args = ap.parse_args()
if args.root: os.environ['HARBOR_ROOT'] = os.path.expanduser(args.root)
import parse_sessions as P

ROOT = P.ROOT
now = time.time()
OWN = tuple(x for x in args.owners.split(',') if x)  # GitHub owners whose clones count as yours; empty = keep every folder
def load_json(path):
    try: return json.load(open(path)) if path else {}
    except Exception: return {}
DISPLAY = load_json(args.display)    # {"stable id": "name the user typed in the app"}
FIX = load_json(args.names)          # {"folder-derived name": "display name"}
OVERRIDES = load_json(args.overrides)  # {"project-id": {"repo": "owner/name"}}

def sh(cmd, cwd, t=25, env=None):
    try: return subprocess.run(cmd, cwd=cwd, capture_output=True, text=True, timeout=t, env=env).stdout.strip()
    except Exception: return ''

def repos_in(folder):
    if os.path.isdir(os.path.join(folder, '.git')): return [folder]
    found = []
    for d in sorted(os.listdir(folder)):
        p = os.path.join(folder, d)
        if not os.path.isdir(p) or d.startswith('.') or d == 'node_modules': continue
        if os.path.isdir(os.path.join(p, '.git')): found.append(p)
        else:
            for e in sorted(os.listdir(p))[:40]:
                q = os.path.join(p, e)
                if os.path.isdir(os.path.join(q, '.git')): found.append(q)
    return found

def kind_of(folder, repos):
    mac = web = 0
    skip = ('node_modules', '.git', 'build', 'DerivedData', '.build', 'dist', '.next', 'Pods', 'venv', '.venv')
    for base in [folder] + repos:
        for dp, dn, fn in os.walk(base):
            dn[:] = [d for d in dn if d not in skip]
            if dp[len(base):].count(os.sep) >= 3: dn[:] = []
            for n in fn + dn:
                if n.endswith(('.xcodeproj', '.xcworkspace', '.swift')) or n in ('Package.swift', 'Project.swift'): mac += 1
                if n in ('package.json', 'next.config.js', 'next.config.ts', 'next.config.mjs', 'vite.config.ts', 'index.html'): web += 1
    return 'mac' if mac and mac >= web else ('web' if web else 'other')

# ---- Claude desktop app sessions: transcript session id (cliSessionId) -> local_<id> used by claude://code/continue ----
DESK = {}
for jf in glob.glob(os.path.expanduser('~/Library/Application Support/Claude/claude-code-sessions/*/*/local_*.json')):
    try:
        j = json.load(open(jf))
        if j.get('cliSessionId') and j.get('sessionId'):
            DESK[j['cliSessionId']] = dict(id=j['sessionId'], archived=bool(j.get('isArchived')))
    except Exception: pass

# ---- Claude Code sessions, all time ----
sess = []
for f in glob.glob(os.path.expanduser('~/.claude/projects/*/*.jsonl')):
    try: sess.append(P.parse(f))
    except Exception: pass
by = collections.defaultdict(list)
for s in sess:
    k = P.project_of(s['cwd'])
    if k: by[k].append(s)
latest = collections.defaultdict(str)
for s in sess:
    k = (s['cwd'], s['branch']); latest[k] = max(latest[k], s['last_ts'] or '')

names = [n for n in sorted(os.listdir(ROOT)) if os.path.isdir(os.path.join(ROOT, n)) and not n.startswith(('_', '.'))]
names += sorted(k for k in by if k not in names and not k.startswith(('_', '.')))  # renamed or deleted folders that still have sessions

out = []
for name in names:
    folder = os.path.join(ROOT, name)
    exists = os.path.isdir(folder)
    ss = by.get(name, [])
    repos = repos_in(folder) if exists else []
    commits = c30 = merged = ahead = 0
    wk_commits = [0] * 12  # commits per week, oldest first, last entry = this week
    last_c = None; dirty = False; remote = None; branch = None
    for r in repos:
        n = sh(['git', 'rev-list', '--count', 'HEAD'], r); commits += int(n) if n.isdigit() else 0
        n = sh(['git', 'rev-list', '--count', '--since=30.days', 'HEAD'], r); c30 += int(n) if n.isdigit() else 0
        n = sh(['git', 'rev-list', '--count', '--merges', '--since=30.days', 'HEAD'], r); merged += int(n) if n.isdigit() else 0
        for t in (sh(['git', 'log', '--since=84.days', '--format=%ct'], r) or '').split():
            if t.isdigit():
                w = int((now - int(t)) // (7 * 86400))
                if 0 <= w < 12: wk_commits[11 - w] += 1
        log = sh(['git', 'log', '-1', '--format=%ct|%s'], r)
        if '|' in log:
            ts, msg = log.split('|', 1)
            if ts.isdigit() and (not last_c or int(ts) > last_c[0]): last_c = (int(ts), msg)
        if sh(['git', 'status', '--porcelain'], r): dirty = True
        n = sh(['git', 'rev-list', '--count', '@{u}..HEAD'], r); ahead += int(n) if n.isdigit() else 0
        if not remote:
            m = re.search(r'github\.com[:/]([^/]+/[^/.]+)', sh(['git', 'remote', 'get-url', 'origin'], r) or '')
            if m: remote = m.group(1)
        branch = branch or sh(['git', 'rev-parse', '--abbrev-ref', 'HEAD'], r)
    has_work = bool(repos) or bool(ss) or (exists and len(os.listdir(folder)) > 2)
    if not has_work: continue
    if remote and OWN and not remote.startswith(OWN) and not ss: continue  # third-party clone nobody has worked on
    s30 = [s for s in ss if s['last_ts'] and now - P.iso(s['last_ts']) < 30 * 86400]
    last_sess = max((P.iso(s['last_ts']) for s in ss if s['last_ts']), default=0)
    last_act = max([last_sess] + ([last_c[0]] if last_c else []))
    if not last_act and exists:
        try: last_act = max(os.path.getmtime(os.path.join(folder, x)) for x in os.listdir(folder))
        except Exception: last_act = 0
    stale = int((now - last_act) / 86400) if last_act else 999
    claude = tasks = 0; questions = []; waiting_ids = set(); task_ids = set()
    for s in ss:
        if not s['last_ts'] or now - P.iso(s['last_ts']) > 90 * 86400: continue
        if P.iso(latest[(s['cwd'], s['branch'])]) - P.iso(s['last_ts']) > 60: continue
        for typ, conf, rule, ex in P.loops(s, now):
            if typ == 'unanswered_question' and rule[:2] in ('R1', 'R2'):
                claude += 1; waiting_ids.add(s['id'])
                questions.append(dict(text=ex.replace('\n', ' ')[:200], sessionId=s['id'], cwd=s['cwd'], branch=s['branch'], title=(s['title'] or s['first_prompt'] or '')[:90], ts=s['last_ts'], file=s['file'], desktopId=DESK.get(s['id'], {}).get('id')))
            elif typ == 'open_task' and rule.startswith('R4'):
                m = re.match(r'(\d+) open', ex); tasks += int(m.group(1)) if m else 1; task_ids.add(s['id'])
    pretty = re.sub(r'\s+', ' ', re.sub(r'^\d{6,7}[ -]+', '', name).strip().replace('-', ' ')) if re.match(r'^\d{6,7}', name) else name.strip()
    pretty = FIX.get(pretty, pretty)
    if stale > 75: stage = 'paused'
    elif commits < 3 and len(ss) < 3: stage = 'idea'
    elif c30 == 0 and not s30: stage = 'maintained' if commits > 40 else 'paused'
    else: stage = 'building'
    wk_convos = [0] * 12
    for s_ in ss:
        if s_['last_ts']:
            w = int((now - P.iso(s_['last_ts'])) // (7 * 86400))
            if 0 <= w < 12: wk_convos[11 - w] += 1
    top = max(ss, key=lambda s: s['last_ts'] or '') if ss else None
    recent = sorted([s for s in ss if not DESK.get(s['id'], {}).get('archived')], key=lambda s: s['last_ts'] or '', reverse=True)[:80]  # everything not archived in Claude
    convos = [dict(id=s['id'], title=(s['title'] or s['first_prompt'] or 'Untitled')[:90], cwd=s['cwd'], branch=s['branch'], ts=s['last_ts'], msgs=s['msgs'], file=s['file'], desktopId=DESK.get(s['id'], {}).get('id'),
                   state='waiting' if s['id'] in waiting_ids else ('tasks' if s['id'] in task_ids else 'idle')) for s in recent]
    out.append(dict(
        id=re.sub(r'[^a-z0-9]+', '-', pretty.lower()).strip('-'), name=DISPLAY.get(re.sub(r'[^a-z0-9]+', '-', pretty.lower()).strip('-'), pretty), folder=name, moved=not exists, stage=stage,
        kind=kind_of(folder, repos) if exists else 'other', repo=remote, branch=branch, commits=commits, commits30d=c30,
        merged30d=merged, sessions=len(ss), sessions30d=len(s30), claude=min(claude, 9), tasks=min(tasks, 99), dirty=dirty,
        unpushed=ahead, staleDays=min(stale, 999),
        last=(f"{last_c[1][:90]} · {int((now - last_c[0]) / 86400)}d ago" if last_c else 'no commits found'),
        hasRepo=bool(repos), lastCommitTs=(datetime.datetime.fromtimestamp(last_c[0], datetime.timezone.utc).isoformat() if last_c else None),
        lastSessionTs=(top['last_ts'] if top else None), lastActivityTs=(datetime.datetime.fromtimestamp(last_act, datetime.timezone.utc).isoformat() if last_act else None),
        lastSession=((top['title'] or top['first_prompt'] or '')[:90] if top else ''), questions=questions[:4], conversations=convos, prs=None, ci='unknown', ghChecked=False, weeklyCommits=wk_commits, weeklyConvos=wk_convos))

for r in out:
    o = OVERRIDES.get(r['id'], {})
    if o.get('repo'): r['repo'] = o['repo']
_tok = {}
def gh_env(owner):
    # `gh` may have several accounts logged in; the active one often cannot see another account's private repo, so use the owner's own token.
    if owner not in _tok:
        t = sh(['gh', 'auth', 'token', '--user', owner], ROOT, 8)
        _tok[owner] = t if t and ' ' not in t else None
    return dict(os.environ, GH_TOKEN=_tok[owner]) if _tok[owner] else None

if args.gh:
    for r in out:
        if not r['repo']: continue
        env = gh_env(r['repo'].split('/')[0])
        raw = sh(['gh', 'pr', 'list', '--repo', r['repo'], '--state', 'open', '--json', 'number', '--limit', '100'], ROOT, env=env)
        try: r['prs'] = len(json.loads(raw)); r['ghChecked'] = True
        except Exception: continue  # GitHub unreachable or no access: leave prs null and ci unknown
        raw = sh(['gh', 'run', 'list', '--repo', r['repo'], '--limit', '1', '--json', 'conclusion,status'], ROOT, env=env)
        try:
            j = json.loads(raw)
            r['ci'] = 'none' if not j else ('fail' if j[0].get('conclusion') == 'failure' else ('ok' if j[0].get('conclusion') == 'success' else 'none'))
        except Exception: pass

dst = args.out or os.path.join(HERE, '..', 'landscape', 'src', 'projects.generated.json')
os.makedirs(os.path.dirname(os.path.abspath(dst)), exist_ok=True)
json.dump(out, open(dst + '.tmp', 'w'), indent=1); os.replace(dst + '.tmp', dst)
print(len(out), 'projects ->', os.path.relpath(dst))
print(dict(collections.Counter(p['stage'] for p in out)), dict(collections.Counter(p['kind'] for p in out)))
