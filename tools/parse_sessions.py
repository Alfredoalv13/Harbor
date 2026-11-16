#!/usr/bin/env python3
"""Harbor: parse Claude Code transcripts -> sessions, project mapping, open loops.
Run: python3 -I tools/parse_sessions.py [--days 30] [--json out.json]
Read-only. Stdlib only. Stores excerpts <=240 chars, redacts obvious secrets."""
import json, glob, os, re, sys, time, argparse, collections

ROOT = os.path.expanduser(os.environ.get('HARBOR_ROOT') or '~/Projects')
SECRET = re.compile(r'(sk-[A-Za-z0-9_\-]{16,}|gh[pousr]_[A-Za-z0-9]{20,}|AKIA[0-9A-Z]{16}|-----BEGIN[^-]*-----)')
QWORDS = re.compile(r'\b(want me to|should i|shall i|would you like|do you want|which (one|option|do)|let me know|ok to|okay to|can you confirm)\b', re.I)

def clean(s, n=240):
    s = SECRET.sub('[redacted]', (s or '').strip())
    return s[-n:] if len(s) > n else s

def project_of(cwd):
    if not cwd: return None
    for marker in ('/.claude/worktrees/', '/.worktrees/', '/worktrees/'):
        if marker in cwd: cwd = cwd.split(marker)[0]
    if cwd.startswith(ROOT + '/'):
        return cwd[len(ROOT) + 1:].split('/')[0]
    return None  # Unassigned

def text_of(content):
    if isinstance(content, str): return content
    return ' '.join(b.get('text', '') for b in content if b.get('type') == 'text')

def parse(path):
    s = dict(file=path, id=os.path.basename(path)[:-6], cwd=None, branch=None, title=None, first_prompt=None,
             first_ts=None, last_ts=None, msgs=0, cost=0.0, last=None, tasks={}, ask_pending=None, version=None)
    pend_tool = {}   # tool_use id -> name
    next_task = 1
    created_ids = {}
    for line in open(path, errors='ignore'):
        try: r = json.loads(line)
        except Exception: continue
        t = r.get('type')
        if r.get('sessionId') and not s.get('sid'): s['sid'] = r['sessionId']
        if t == 'custom-title': s['title'] = r.get('customTitle')
        if t == 'cost-state': s['cost'] = max(s['cost'], r.get('totalCostUSD') or 0)
        if t not in ('user', 'assistant') or r.get('isSidechain') or r.get('isMeta'): continue
        if r.get('cwd'): s['cwd'] = r['cwd']
        if r.get('gitBranch'): s['branch'] = r['gitBranch']
        s['version'] = r.get('version') or s['version']
        ts = r.get('timestamp'); s['first_ts'] = s['first_ts'] or ts; s['last_ts'] = ts or s['last_ts']
        c = (r.get('message') or {}).get('content')
        if c is None: continue
        blocks = c if isinstance(c, list) else [{'type': 'text', 'text': c}]
        kinds = {b.get('type') for b in blocks}
        txt = text_of(c).strip()
        # tool bookkeeping
        for b in blocks:
            if b.get('type') == 'tool_use':
                pend_tool[b['id']] = b
                n, inp = b['name'], b.get('input') or {}
                if n == 'TodoWrite':
                    s['tasks'] = {str(i): (x.get('content', ''), x.get('status')) for i, x in enumerate(inp.get('todos', []))}
                if n == 'AskUserQuestion': s['ask_pending'] = b['id']
            if b.get('type') == 'tool_result':
                tu = pend_tool.get(b.get('tool_use_id'))
                if tu:
                    n, inp = tu['name'], tu.get('input') or {}
                    err = b.get('is_error') or 'tool_use_error' in str(b.get('content'))[:60]
                    if n == 'TaskCreate' and not err and inp.get('subject'):
                        tid = None
                        m = re.search(r'#(\d+)', str(b.get('content')))
                        tid = m.group(1) if m else str(next_task)
                        next_task = max(next_task, int(tid) + 1) if tid.isdigit() else next_task + 1
                        s['tasks'][tid] = (inp['subject'], 'pending')
                    if n == 'TaskUpdate' and not err and str(inp.get('taskId')) in s['tasks']:
                        old = s['tasks'][str(inp['taskId'])]
                        st = inp.get('status', old[1])
                        if st == 'deleted': del s['tasks'][str(inp['taskId'])]
                        else: s['tasks'][str(inp['taskId'])] = (inp.get('subject', old[0]), st)
                    if n == 'AskUserQuestion' and s['ask_pending'] == b.get('tool_use_id'): s['ask_pending'] = None
        # last-state tracking
        if kinds == {'tool_result'}:
            err = any(b.get('is_error') for b in blocks)
            s['last'] = ('tool_result_err' if err else 'tool_result', '')
        elif not txt and 'tool_use' in kinds:
            s['last'] = ('assistant_tool', '')
        elif txt:
            if t == 'user':
                if txt.startswith(('<command-', '<local-command', '<system-reminder', '[Request interrupted')):
                    s['last'] = ('user_meta', clean(txt)); continue
                s['msgs'] += 1
                if not s['first_prompt']: s['first_prompt'] = clean(txt, 160)
                s['last'] = ('user', clean(txt))
            else:
                s['msgs'] += 1
                s['last'] = ('assistant_tool' if 'tool_use' in kinds else 'assistant', clean(txt))
                if 'tool_use' in kinds: s['last_text_before_tool'] = clean(txt)
    return s

def loops(s, now):
    out = []
    if s['msgs'] < 3 or not s['last']: return out
    age_h = (now - iso(s['last_ts'])) / 3600
    kind, txt = s['last']
    if s['ask_pending'] and age_h > 0.1:
        out.append(('unanswered_question', 0.9, 'R1:AskUserQuestion-unanswered', 'AskUserQuestion pending'))
    elif kind == 'assistant' and age_h > 0.1:
        tail = txt.rstrip('*_ `)"\'')
        last_para = tail.split('\n\n')[-1]
        if tail.endswith('?'):
            out.append(('unanswered_question', 0.85, 'R2:ends-with-?', clean(last_para)))
        elif QWORDS.search(last_para[-300:]):
            out.append(('unanswered_question', 0.5, 'R3:question-phrase', clean(last_para)))
    open_tasks = [(i, v) for i, v in s['tasks'].items() if v[1] in ('pending', 'in_progress')]
    if open_tasks and age_h > 1:
        out.append(('open_task', 0.7 if kind != 'assistant' else 0.55, 'R4:tasklist-open', f"{len(open_tasks)} open: " + '; '.join(v[0][:60] for _, v in open_tasks[:3])))
    if kind in ('tool_result_err',) and age_h > 2:
        out.append(('dropped_thread', 0.5, 'R5:ended-on-error', 'last tool result was an error'))
    elif kind in ('assistant_tool', 'tool_result', 'user') and age_h > 2 and not open_tasks:
        out.append(('dropped_thread', 0.25, 'R6:ended-mid-flight:' + kind, s.get('last_text_before_tool', txt)))
    return out

def iso(ts):
    import calendar
    return calendar.timegm(time.strptime(ts[:19], '%Y-%m-%dT%H:%M:%S')) if ts else 0

if __name__ == '__main__':
    ap = argparse.ArgumentParser(); ap.add_argument('--days', type=int, default=30); ap.add_argument('--json')
    a = ap.parse_args(); now = time.time(); t0 = now
    files = [f for f in glob.glob(os.path.expanduser('~/.claude/projects/*/*.jsonl'))
             if now - os.path.getmtime(f) < a.days * 86400]
    sess = []; errs = 0; nbytes = 0
    for f in files:
        try: sess.append(parse(f)); nbytes += os.path.getsize(f)
        except Exception as e: errs += 1; print('ERR', f, e, file=sys.stderr)
    dt = time.time() - t0
    print(f'parsed {len(sess)} files, {nbytes/1e6:.0f} MB, {errs} errors, {dt:.1f}s')
    by = collections.defaultdict(list)
    for s in sess: by[project_of(s['cwd']) or '(unassigned)'].append(s)
    print(f'\n{len(by)} projects (incl. unassigned)')
    rows = []
    for p, ss in by.items():
        ss.sort(key=lambda x: x['last_ts'] or '')
        rows.append((ss[-1]['last_ts'] or '', p, len(ss), len({x['cwd'] for x in ss})))
    for last, p, n, ncwd in sorted(rows, reverse=True)[:25]:
        print(f'{last[:10]}  {p[:48]:48} sessions={n:3} cwds={ncwd}')
    allloops = []
    for s in sess:
        for typ, conf, rule, ex in loops(s, now):
            allloops.append(dict(project=project_of(s['cwd']) or '(unassigned)', type=typ, conf=conf, rule=rule,
                                 excerpt=ex, session=s['id'], title=s['title'] or s['first_prompt'], last=s['last_ts'], cwd=s['cwd']))
    c = collections.Counter((l['type'], l['rule']) for l in allloops)
    print('\nloops by rule:'); [print(' ', k, v) for k, v in sorted(c.items())]
    print('versions:', collections.Counter(s['version'] for s in sess).most_common(4))
    if a.json: json.dump(dict(sessions=len(sess), loops=allloops), open(a.json, 'w'), indent=1)
