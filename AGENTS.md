# ops-triage-zammad

Triage: the Zammad where volunteers review portal issues and route them to the
responsible subject. Customisations live in `zammad/` (migrations, `lib/ops/*`
patches, jobs) and `hacks/`.

## How it works docs

The flows between the portal, Triage and Backoffice are documented in
[`ops-portal/docs/how-it-works/`](https://github.com/slovensko-digital/ops-portal/tree/main/docs/how-it-works).
When you change a flow here, open a PR in `ops-portal` that updates the
matching file:

| Change | Doc |
|---|---|
| triggers, webhooks, `ops_state`, routing (700 rules), core workflows | `03-submission-and-triage.md`, `02-issue-lifecycle.md` |
| responsible subject change, R/U tickets | `04-resolution.md` |
| article or user webhooks (`zammad/app/jobs/*`, `zammad/lib/ops/*`) | `06-comments-likes-routing.md` |
| trigger emails, notification patches | `09-emails.md` |
| schedulers | `10-scheduled.md` |
| roles, groups, users | `08-onboarding.md` |

Triggers and rules changed in the Zammad admin UI count too: they are not in
this repo, so the docs are their only record.

## PR preview environments

A preview environment is made only for an `ops-portal` PR. It runs Triage and
the Backoffice Malacky from the branch with the same name in their repos (`main`
when there is none). To try a change from this repo in a preview, open the
`ops-portal` PR (the docs update, or an empty commit) from a branch with exactly
the same name as this one.

Locally, the portal's `bin/worktree` (see "Work on several branches at once" in the
[ops-portal README](https://github.com/slovensko-digital/ops-portal#work-on-several-branches-at-once)) follows the
same rule: an environment for a branch gets a worktree of this repo on the branch of the same name, `bin/worktree new
<branch> --triage` or `bin/worktree add triage` makes one.
