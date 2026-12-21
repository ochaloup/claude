#!/usr/bin/env python3
import concurrent.futures
import datetime
import json
import subprocess

ORG = "marinade-finance"
STALE_DAYS = 2
BATCH = 10
SEARCH = """
query($q: String!) {
  viewer { login }
  search(query: $q, type: ISSUE, first: 100) { issueCount nodes { ... on PullRequest { id } } }
}
"""
DETAIL = """
query($ids: [ID!]!) {
  nodes(ids: $ids) {
    ... on PullRequest {
      number title url isDraft createdAt reviewDecision mergeStateStatus
      repository { name }
      reactions(content: EYES, first: 100) { nodes { user { login } } }
      timelineItems(itemTypes: [READY_FOR_REVIEW_EVENT], last: 1) { nodes { ... on ReadyForReviewEvent { createdAt } } }
      reviews(last: 100) { nodes { author { login __typename } state body submittedAt } }
      comments(last: 100) { nodes { author { login __typename } createdAt } }
      reviewThreads(first: 100) {
        nodes {
          isResolved resolvedBy { login }
          comments(last: 30) { nodes { author { login __typename } createdAt } }
        }
      }
    }
  }
}
"""
MERGE_NOTE = {"BEHIND": "update branch", "DIRTY": "resolve conflicts", "BLOCKED": "blocked (checks or rules)",
              "UNSTABLE": "checks failing", "UNKNOWN": "merge state unknown"}


def login(node):
    return (node.get("author") or {}).get("login") or "ghost"


def is_bot(comment):
    a = comment.get("author") or {}
    return a.get("__typename") == "Bot" or a.get("login", "").endswith("[bot]")


def pending_thread(thread, me):
    comments = thread["comments"]["nodes"]
    if not thread["isResolved"]:
        return bool(comments) and login(comments[-1]) != me
    # A resolved thread has no resolution time, so a human reply after it stays pending until I answer.
    humans = [c for c in comments if not is_bot(c)]
    return bool(humans) and login(humans[-1]) not in (me, (thread["resolvedBy"] or {}).get("login"))


def classify(pr, me, now):
    threads = pr["reviewThreads"]["nodes"]
    reviews = [r for r in pr["reviews"]["nodes"] if r["state"] != "PENDING"]
    issue = pr["comments"]["nodes"]
    mine = [c["createdAt"] for c in issue if login(c) == me]
    mine += [r["submittedAt"] for r in reviews if login(r) == me]
    mine += [c["createdAt"] for t in threads for c in t["comments"]["nodes"] if login(c) == me]
    last_mine = max(mine, default="")
    # Bots put findings in threads; their PR-level comments and review bodies are summaries.
    top = [c["createdAt"] for c in issue if login(c) != me and not is_bot(c)]
    top += [r["submittedAt"] for r in reviews
            if login(r) != me and not is_bot(r) and r["state"] != "APPROVED" and r["body"].strip()]
    open_threads = sum(pending_thread(t, me) for t in threads)
    new_top = sum(t > last_mine for t in top)
    reacted = any(login(c) != me for c in issue) or any(login(r) != me for r in reviews) or any(
        login(c) != me for t in threads for c in t["comments"]["nodes"])
    ready = pr["timelineItems"]["nodes"]
    since = datetime.datetime.fromisoformat((ready[-1]["createdAt"] if ready else pr["createdAt"]).replace("Z", "+00:00"))
    age = (now - since).days
    if any((r["user"] or {}).get("login") == me for r in pr["reactions"]["nodes"]):
        return "PARKED", "parked (my 👀 on the description)"
    if pr["isDraft"]:
        return "DRAFT", "finish draft"
    if open_threads or new_top:
        parts = ["%d thread(s)" % open_threads] if open_threads else []
        parts += ["%d PR comment(s)" % new_top] if new_top else []
        return "REPLY", "answer " + ", ".join(parts)
    if pr["reviewDecision"] == "CHANGES_REQUESTED":
        return "CHANGES", "address requested changes, re-request review"
    if pr["reviewDecision"] == "APPROVED":
        note = MERGE_NOTE.get(pr["mergeStateStatus"])
        return "MERGE", "merge" + (" — " + note if note else "")
    if not reacted and age >= STALE_DAYS:
        return "STALE", "no reaction for %d days, ping reviewers" % age
    return "WAITING", "waiting for reviewers"


def graphql(query, variables):
    body = json.dumps({"query": query, "variables": variables})
    p = subprocess.run(["gh", "api", "graphql", "--input", "-"], input=body, capture_output=True, text=True)
    if p.returncode != 0:
        raise SystemExit("gh api graphql: " + p.stderr.strip())
    return json.loads(p.stdout)["data"]


def main():
    found = graphql(SEARCH, {"q": "is:pr is:open archived:false author:@me org:" + ORG})
    ids = [n["id"] for n in found["search"]["nodes"]]
    if found["search"]["issueCount"] > len(ids):
        raise SystemExit("more than %d open PRs; paging not implemented" % len(ids))
    chunks = [ids[i:i + BATCH] for i in range(0, len(ids), BATCH)]
    with concurrent.futures.ThreadPoolExecutor() as pool:
        prs = [pr for d in pool.map(lambda c: graphql(DETAIL, {"ids": c}), chunks) for pr in d["nodes"]]
    me, now = found["viewer"]["login"], datetime.datetime.now(datetime.timezone.utc)
    order = ["REPLY", "CHANGES", "MERGE", "STALE", "WAITING", "DRAFT", "PARKED"]
    rows = []
    for pr in prs:
        status, action = classify(pr, me, now)
        rows.append({"status": status, "pr": "%s#%d" % (pr["repository"]["name"], pr["number"]),
                     "title": pr["title"], "action": action, "url": pr["url"]})
    rows.sort(key=lambda r: order.index(r["status"]))
    print(json.dumps(rows, indent=1))


if __name__ == "__main__":
    main()
