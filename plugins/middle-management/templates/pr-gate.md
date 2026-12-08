# PR gate: <PR title>

Created: <YYYY-MM-DD HH:MM> · <model-id> · direct
Last updated: <YYYY-MM-DD HH:MM> · <model-id>

Branch: <head branch>

Copy this file as `pr-gate.md` into the folder that holds the PR body file, set `Branch:` to the
PR's head branch, and tick a box (`[x]`) only once it is true. One PR = one pr-gate.md; a second
PR from the same folder overwrites it. With `prGate: true` the PR gate hook holds `gh pr create`
until all seven boxes are ticked and `Branch:` names the branch being opened (review-loop step 7).

The PR body follows the repo's own pull request template (as GitHub reads it: `pull_request_template.md`
in `.github/`, the repo root or `docs/`, any letter case, or several in a `PULL_REQUEST_TEMPLATE/`
folder: the one that fits the change). What the boxes want in the body goes into its review
section; with no template, or no such section, add `## Review notes`. CUSTOMIZE: that heading (the
copy is made per PR, so set it in each copy). The body carries no internal links: no review report,
no review page, no internal host.

- [ ] Every `AGENTS.md` above a touched file walked rule by rule by a fresh reviewer, zero broken; the rules walked are listed in the PR body's review section.
- [ ] The last review-loop round on this tip came back CLEAN (no medium or heavy finding): <report path> (stays in this file, never in the PR body)
- [ ] Every confirmed medium or heavy finding is fixed or decided by the user, low ones are fixed or listed as open points (one line each in the PR body's review section); none is left to the maintainer as "if you prefer".
- [ ] Every async path named in the plan (race, retry, late or stale answer, duplicate job, per-call timeout) has a test, or a written reason in the PR body's review section.
- [ ] Checks ran one at a time, capped, touched packages only (or the full suite on the coordinator's call): <command> -> <result>
- [ ] Every new public method, export and published field is listed in the PR body's review section.
- [ ] If stacked: the base PR has no unanswered maintainer review. Not stacked: tick it.
