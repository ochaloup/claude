You review a snapshot of a PUBLIC GitHub repo of Claude Code skills, scripts and config.
The author works at a company whose GitHub org is `marinade-finance`. Find anything that
should not be public about the company's internal infrastructure or the author's accounts.

Inputs in the current directory:
- `.leak-check/files.txt` — the files to review (paths relative to the current directory).
- `.leak-check/private-repos.txt` — names of the org's PRIVATE repos.
- `.leak-check/pattern-hits.txt` — hard-pattern grep hits over the whole snapshot.

Read every file listed in files.txt in full. Skip nothing in that list.

Report as a finding:
- Credentials, tokens, keys, account IDs (AWS, Notion, Google Drive, Slack, user IDs).
- Infrastructure maps: cluster, namespace, registry, region, hostname, network, ingress,
  secret-handling or deploy-pipeline details of a private repo.
- Capacity and limits (memory, pod limits, rate limits, payload sizes) of a service:
  they help a denial-of-service attack.
- Security-relevant internals of a private repo: auth flows, access rules, weaknesses.
- Internal hostnames and URLs that are not public websites.
- Every pattern-hits.txt line, unless it is a placeholder or a public documentation example.

Accepted, do NOT report:
- Names of private repos and links to their PRs, on their own.
- `~/marinade/<repo>` local paths, the primary AWS region, the mayfly URL in CLAUDE.md.
- Generic engineering advice that names no private system.
- Content of third-party vendor skills (cloudflare*, agents-sdk, solana-dev, sandbox-sdk,
  durable-objects, workers-best-practices, wrangler, turnstile-spin, web-perf).

Output plain text, nothing else. First line exactly `CLEAN` or `FINDINGS <n>`.
Then one line per finding: `<severity high|medium|low> <path>:<line> — <what leaks, ≤20 words>`.
