import json
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

rows = [line.split() for line in open(sys.argv[1]) if line.strip()]
cache = {}


def state(repo, num):
    r = subprocess.run(["gh", "api", f"repos/{repo}/issues/{num}"], capture_output=True, text=True)
    cache[(repo, num)] = json.loads(r.stdout)["state"].upper() if r.returncode == 0 else "ERR:" + r.stderr.strip()[:80]


with ThreadPoolExecutor(8) as ex:
    list(ex.map(lambda k: state(*k), sorted({(r[1], r[2]) for r in rows})))
for tid, repo, num in rows:
    print(tid, cache[(repo, num)], f"{repo}#{num}")
