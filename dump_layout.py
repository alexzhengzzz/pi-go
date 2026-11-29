import json, sys
d = json.load(open(sys.argv[1]))
def walk(n, depth=0):
    a = n.get('attributes', n) if isinstance(n, dict) else {}
    t = (a.get('text') or a.get('content') or '')
    print('  '*depth + f"{a.get('type','?')} | {t!r} | {a.get('key','')} | {a.get('bounds','')}")
    for c in (n.get('children') or []):
        walk(c, depth+1)
walk(d)
