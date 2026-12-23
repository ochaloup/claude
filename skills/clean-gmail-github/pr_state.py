import json
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

rows = [line.split() for line in open(sys.argv[1]) if line.strip()]
cache = {}


def api(path):
    return subprocess.run(["gh", "api", path], capture_output=True, text=True)


def state(repo, num):
    r = api(f"repos/{repo}/issues/{num}")
    if r.returncode == 0:
        cache[(repo, num)] = json.loads(r.stdout)["state"].upper()
    elif ("HTTP 404" in r.stderr or "HTTP 410" in r.stderr) and api(f"repos/{repo}").returncode == 0:
        cache[(repo, num)] = "GONE"
    else:
        cache[(repo, num)] = "ERR:" + r.stderr.strip()[:80]


with ThreadPoolExecutor(8) as ex:
    list(ex.map(lambda k: state(*k), sorted({(r[1], r[2]) for r in rows})))
for tid, repo, num in rows:
    print(tid, cache[(repo, num)], f"{repo}#{num}")
