# Branch protection

This document explains how to protect the `main` branch of
`ghstwhl/ghstwhl-munin` so the pull request checks from
`.github/workflows/ci.yml` must pass before a change can be merged.

## Required checks

The `CI` workflow reports one check per job. All three must be required:

| Job ID      | Check name shown on the pull request |
| ----------- | ------------------------------------ |
| `authorize` | `Authorize pipeline`                 |
| `spec`      | `Puppet ~> 8.0`                      |
| `puppet9`   | `Puppet 9 agent`                     |

`Puppet ~> 8.0` comes from the matrix value in the workflow. The name must
match exactly, including the space, tilde, and greater-than sign.

Requiring `authorize` matters: when that job fails, the two test jobs are
skipped, and GitHub treats a skipped check as satisfying a required check.
Requiring `authorize` makes its failure block the merge.

## Before you begin

- You need admin access to the repository (the repository owner has it).
- `.github/workflows/ci.yml` must exist on `main`.
- The ruleset picker only lists checks that have reported recently. Open a
  pull request and let the workflow run once before configuring protection.
  The classic UI and the REST API accept the names without a prior run.
- Required status checks only constrain pull request merges. To also block
  direct pushes to `main`, enable the pull request rule described below.

## Option 1: repository ruleset (recommended)

Repository rulesets are GitHub's current mechanism.

1. Open <https://github.com/ghstwhl/ghstwhl-munin/settings/rules>, or go to
   **Settings** → **Code, planning, and automation** → **Rulesets**, then
   **Rulesets**.
2. Click **New ruleset**, then **New branch ruleset**.
3. Set **Ruleset name** to `Require PR checks`.
4. Set **Enforcement status** to **Active**. Use **Evaluate** first if you
   want to observe the ruleset without blocking merges.
5. Leave **Bypass list** empty so the rules apply to everyone. Adding the
   **Repository admin** role here lets admins bypass the checks; add it only
   if you need an emergency bypass.
6. Under **Target branches**, click **Add a target**, then choose the default
   branch (`main`). Alternatively, include the branch pattern `main`.
7. Under **Branch protections**:
   - Select **Require a pull request before merging**. Set **Required
     approvals** to `0` (see the notes about approvals below).
   - Select **Require status checks before merging**. Add these three checks:
     - `Authorize pipeline`
     - `Puppet ~> 8.0`
     - `Puppet 9 agent`

     Optionally select **Require branches to be up to date before merging**.
     This forces the checks to run again after `main` moves, but it also
     makes stale pull requests require an update before merging.
   - Select **Block force pushes**.
   - Optionally select **Restrict deletions**.
8. Click **Create**.

## Option 2: classic branch protection

Use this if the repository already uses classic branch protection rules or
you prefer that UI.

1. Open <https://github.com/ghstwhl/ghstwhl-munin/settings/branches>.
2. Click **Add branch protection rule** (the button may be labelled
   **Add classic branch protection rule**).
3. Set **Branch name pattern** to `main`.
4. Select **Require a pull request before merging**. Set **Required
   approvals** to `0` (see the notes about approvals below).
5. Select **Require status checks to pass before merging**. Search for and
   add:
   - `Authorize pipeline`
   - `Puppet ~> 8.0`
   - `Puppet 9 agent`

   Optionally select **Require branches to be up to date before merging**.
6. Optionally select **Do not allow bypassing the above settings** to apply
   the rule to administrators as well.
7. Click **Create** (or **Save changes**).

## Option 3: create the ruleset with the REST API

The ruleset API requires a token with administration write access to the
repository. The repository owner's token has this. `gh` is not installed in
the development container, so use `curl` there or run `gh` from a machine
that has it.

Create `required-checks-ruleset.json` with exactly this content:

```json
{
  "name": "Require PR checks",
  "target": "branch",
  "enforcement": "active",
  "conditions": {
    "ref_name": {
      "include": ["~DEFAULT_BRANCH"],
      "exclude": []
    }
  },
  "bypass_actors": [],
  "rules": [
    {
      "type": "pull_request",
      "parameters": {
        "required_approving_review_count": 0,
        "dismiss_stale_reviews_on_push": false,
        "require_code_owner_review": false,
        "require_last_push_approval": false,
        "required_review_thread_resolution": false
      }
    },
    {
      "type": "required_status_checks",
      "parameters": {
        "strict_required_status_checks_policy": true,
        "do_not_enforce_on_create": false,
        "required_status_checks": [
          { "context": "Authorize pipeline" },
          { "context": "Puppet ~> 8.0" },
          { "context": "Puppet 9 agent" }
        ]
      }
    },
    { "type": "non_fast_forward" }
  ]
}
```

The JSON requires pull requests, blocks force pushes, and enables strict mode
(`strict_required_status_checks_policy`). Set that field to `false` if you do
not want to require branches to be up to date before merging.

Submit it with `gh`:

```sh
gh api --method POST repos/ghstwhl/ghstwhl-munin/rulesets \
  --input required-checks-ruleset.json
```

Or with `curl`:

```sh
export GITHUB_TOKEN=<token-with-administration-write>

curl -fsS --method POST \
  -H "Accept: application/vnd.github+json" \
  -H "Authorization: Bearer ${GITHUB_TOKEN}" \
  -H "X-GitHub-Api-Version: 2022-11-28" \
  https://api.github.com/repos/ghstwhl/ghstwhl-munin/rulesets \
  --data @required-checks-ruleset.json
```

The API returns the new ruleset ID. Check the result with:

```sh
gh api repos/ghstwhl/ghstwhl-munin/rulesets \
  --jq '.[] | {id, name, enforcement, target}'

gh api repos/ghstwhl/ghstwhl-munin/rulesets/<id> \
  --jq '.rules[] | {type, parameters}'
```

## Verify the protection

1. Open a pull request against `main` and let CI run.
2. Confirm the checks appear with these exact names:
   - `Authorize pipeline`
   - `Puppet ~> 8.0`
   - `Puppet 9 agent`
3. While the checks are running or failing, the merge button must be
   disabled with a message that required status checks must pass.
4. Push a new commit to the pull request and confirm the checks run again
   and are still required.

## Notes and caveats

### Skipped checks satisfy required checks

GitHub allows required checks to be satisfied by `successful`, `skipped`, or
`neutral` results. The CI workflow sets `trusted=false` for pull requests
from authors who are not `OWNER`, `MEMBER`, or `COLLABORATOR`, which skips
`Puppet ~> 8.0` and `Puppet 9 agent`. Such a pull request can therefore
satisfy the required checks without running the tests.

If that is a concern, either:

- Require an approving review as well (set **Required approvals** to `1`).
  You need at least two maintainers, because GitHub does not allow you to
  approve your own pull request. Approval triggers the `pull_request_review`
  event, which re-runs the workflow with the tests enabled.
- Change the workflow so the Puppet 8 tests always run and only the
  secret-bearing Puppet 9 job is gated on authorization.

### Check names are part of the contract

Required checks are matched by name. If a job is renamed in
`.github/workflows/ci.yml`, update the ruleset or branch protection rule at
the same time. Until then, pull requests are blocked with an expected status
that never reports.

### Other branches

The ruleset above targets only the default branch. To protect `uplift` the
same way, add it as a second include target (`uplift`) in the ruleset, or
create a second ruleset. Do not use `~ALL` unless every branch, including
short-lived feature branches, should require a pull request.
