# GitHub repository governance

These repository-level ruleset definitions are intended for `ugns/example-app`.
They are maintained here as infrastructure configuration, not application code.
The infrastructure repository will need its own required check names once its CI
is established; do not blindly apply the application ruleset to it.

## Apply after public visibility

GitHub Free organization repositories must be public to use these rulesets.
Complete the pre-publication audit before changing visibility. Review existing
rulesets first to avoid duplicates:

```sh
gh api repos/ugns/example-app/rulesets
```

From the root of this repository, create the two rulesets once:

```sh
gh api --method POST repos/ugns/example-app/rulesets \
  --input github/rulesets/protect-default-branch.json
gh api --method POST repos/ugns/example-app/rulesets \
  --input github/rulesets/protect-release-tags.json
```

Alternatively use Settings → Rules → Rulesets → New ruleset → Import a ruleset.
Review the imported rules and enable enforcement. If a ruleset already exists,
review its ID and use PUT on the existing ruleset endpoint rather than creating
another.

## Verify

```sh
gh api repos/ugns/example-app/rulesets
gh api repos/ugns/example-app/rules/branches/main
```

Inspect both full ruleset definitions using their returned IDs. Confirm active
enforcement, targets, conditions, required checks and empty bypass lists.
Confirm the application required check names against actual successful GitHub
Actions check runs. Repository settings must also retain squash-only merging
and automatic merged-branch deletion.

The default branch requires pull requests, resolved review conversations,
linear history and three always-running checks. Zero required approvals allows
a sole maintainer to merge their own reviewed PRs. Strict up-to-date checks are
disabled to avoid redundant runner use; maintainers must review integration
risk before merging. The conditional Release workflow is intentionally not a
required check because it does not run on every PR.

Version tags matching `v*` may be created but not updated or deleted. No bypass
actors are configured. This protects Git refs, not registry tags or release
assets; consumers must deploy using immutable OCI index digests. Changes to
rulesets and release creation remain maintainer-controlled.

Reference: https://docs.github.com/en/rest/repos/rules
