import json, sys, time, urllib.request

order = json.load(open('/inputs/normal.json'))
base = 'http://bench-go-api:8000'
for _ in range(90):
    try:
        urllib.request.urlopen(base + '/health', timeout=2); break
    except Exception:
        time.sleep(1)
bad = []
for row in order:
    case = json.load(open('/inputs/normal/%s/input.json' % row['name']))
    req = urllib.request.Request(base + case['path'], data=json.dumps(case['body']).encode(), method=case['method'], headers={'Content-Type': 'application/json'})
    try:
        with urllib.request.urlopen(req, timeout=120) as r:
            st = r.status; d = json.load(r)
    except urllib.error.HTTPError as e:
        st = e.code; d = json.load(e)
    if st != 200 or 'portfolio_statistics' not in d.get('data', {}):
        bad.append((row['name'], st))
print('go scenarios', len(order), 'ok', len(order) - len(bad), 'failed', bad, flush=True)
sys.exit(1 if bad else 0)
