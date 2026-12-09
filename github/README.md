# GitHub repository governance

Repository-level ruleset definitions are maintained here as infrastructure
configuration for both repositories in the example.

| Directory | Target repository | Required checks |
| --- | --- | --- |
| `rulesets/example-app/` | `ugns/example-app` | Python validation, Podman runtime validation, Conventional Commits validation |
| `rulesets/example-infrastructure/` | `ugns/example-infrastructure` | Pending infrastructure CI implementation |

Both repositories use the same baseline default branch and version tag
protections. The infrastructure default branch definition deliberately omits
required status checks until its own workflows exist and have successfully run.
Add the actual always-running check contexts in a reviewed PR before public
launch; do not substitute application-specific checks.

## Apply after public visibility

Under the organization's current GitHub Free plan, rulesets require public
repositories. Complete the pre-publication audit for each repository before
changing its visibility. From the root of this repository, select the target
explicitly (use `example-infrastructure` only when it is ready):

```sh
repo=example-app
gh api "repos/ugns/$repo/rulesets"
```

Review existing rulesets before creating the two definitions once:

```sh
gh api --method POST "repos/ugns/$repo/rulesets" \
  --input "github/rulesets/$repo/protect-default-branch.json"
gh api --method POST "repos/ugns/$repo/rulesets" \
  --input "github/rulesets/$repo/protect-release-tags.json"
```

Alternatively use Settings → Rules → Rulesets → New ruleset → Import a ruleset
in the target repository. Review the imported rules and enable enforcement.
If a ruleset already exists, inspect its ID and use PUT on that ruleset endpoint
rather than creating another.

## Verify

```sh
gh api "repos/ugns/$repo/rulesets"
gh api "repos/ugns/$repo/rules/branches/main"
```

Inspect both full ruleset definitions using their returned IDs. Confirm active
enforcement, targets, conditions, required checks (where configured) and empty
bypass lists. Confirm check names against actual successful GitHub Actions check
runs. Repository settings should also enforce squash-only merging and automatic
merged-branch deletion.

Both default branch rulesets require pull requests, resolved review conversations,
linear history, and prohibit force pushes and branch deletion. Zero required
approvals supports a sole maintainer. For configured status checks, strict
up-to-date checks are disabled to avoid redundant runner use; maintainers must
review integration risk before merging. The conditional application Release
workflow is intentionally not required because it does not run on every PR.

Version tags matching `v*` may be created but not updated or deleted. No bypass
actors are configured. The infrastructure tag policy is prepared in advance
without committing to an infrastructure release cadence. These rules protect Git
refs, not registry tags or release assets; consumers must deploy using immutable
OCI index digests. Changes to rulesets and release creation remain
maintainer-controlled.

Reference: https://docs.github.com/en/rest/repos/rules
