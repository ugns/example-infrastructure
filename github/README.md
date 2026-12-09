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

## Repository settings (private or public)

The `settings/` directory contains the desired repository configuration for
each target. Both repositories use squash-only merging, PR title and body as
the default squash commit message, automatic deletion of merged branches,
enabled Issues, and disabled Wiki and Projects.

Select the target explicitly and review its current settings before applying
the definition. From the root of this repository:

```sh
repo=example-app
gh api "repos/ugns/$repo"
gh api --method PATCH "repos/ugns/$repo" \
  --input "github/settings/$repo.json"
gh api "repos/ugns/$repo" --jq '{allow_squash_merge, allow_merge_commit, allow_rebase_merge, squash_merge_commit_title, squash_merge_commit_message, delete_branch_on_merge, has_issues, has_wiki, has_projects}'
```

Compare the returned fields with the selected definition. These settings can
be applied while the repositories are private. Visibility is intentionally
excluded and must be changed separately after the publication audit.
The commit title/body settings define defaults, not immutable commit-message
content; Conventional Commits validation remains a separate CI requirement.

The application repository already uses these settings. Apply the infrastructure
settings as its initialization step, not as part of this governance PR.

## GitHub Actions security settings

The `actions/<repository>/` definitions configure both repositories with
read-only default workflow token permissions, no automated PR approvals,
and full-length commit SHA pinning for actions. Actions remain enabled and
all actions are allowed, subject to SHA pinning and any stricter organization
policy. Individual workflows must explicitly request necessary permissions.

Use API version `2026-03-10`: the application SHA-pinning update did not persist
with the previous default API version, but succeeded using this version.
Select the target explicitly. From the root of this repository:

```sh
repo=example-app
api_version=2026-03-10

gh api -H "X-GitHub-Api-Version: $api_version" \
  "repos/ugns/$repo/actions/permissions"
gh api -H "X-GitHub-Api-Version: $api_version" \
  "repos/ugns/$repo/actions/permissions/workflow"

gh api --method PUT -H "X-GitHub-Api-Version: $api_version" \
  "repos/ugns/$repo/actions/permissions" \
  --input "github/actions/$repo/permissions.json"
gh api --method PUT -H "X-GitHub-Api-Version: $api_version" \
  "repos/ugns/$repo/actions/permissions/workflow" \
  --input "github/actions/$repo/workflow-permissions.json"
```

Repeat the GET commands and compare all configured fields with the definitions.
A successful PUT alone does not establish that the setting persisted.
These two settings can be applied while private.

### External fork contributor approval (public only)

After the target repository becomes public, require approval for workflows
from all external contributors. The endpoint returns HTTP 422 for private
repositories; do not apply it during private initialization.

```sh
gh api --method PUT -H "X-GitHub-Api-Version: $api_version" \
  "repos/ugns/$repo/actions/permissions/fork-pr-contributor-approval" \
  --input "github/actions/$repo/fork-pr-contributor-approval.json"
gh api -H "X-GitHub-Api-Version: $api_version" \
  "repos/ugns/$repo/actions/permissions/fork-pr-contributor-approval"
```

Confirm the returned approval policy is `all_external_contributors`.
This is a workflow-run approval policy, not a PR review requirement.
Do not approve untrusted workflow changes without reviewing their code.

The application private-compatible settings have already been applied and
verified. Apply the infrastructure settings during its initialization phase.
No visibility change is included in these definitions.

Reference: https://docs.github.com/en/rest/actions/permissions

## Apply rulesets after public visibility

Under the organization's current GitHub Free plan, rulesets require public
repositories. Complete the pre-publication audit for each repository before
changing its visibility. From the root of this repository, select the target
explicitly (use `example-infrastructure` only when it is ready):

```sh
repo=example-app
gh api "repos/ugns/$repo/rulesets"
```

Review existing rulesets before creating the baseline definitions once:

```sh
gh api --method POST "repos/ugns/$repo/rulesets" \
  --input "github/rulesets/$repo/protect-default-branch.json"
gh api --method POST "repos/ugns/$repo/rulesets" \
  --input "github/rulesets/$repo/protect-release-tags.json"
```

For the infrastructure repository only, also create the article snapshot ruleset:

```sh
if [ "$repo" = example-infrastructure ]; then
  gh api --method POST "repos/ugns/$repo/rulesets" \\
    --input "github/rulesets/$repo/protect-article-snapshots.json"
fi
```

The article ruleset protects both final and intermediate checkpoint tags from
updates and deletion, without restricting creation or granting bypass access.
See [article snapshot conventions](../articles/README.md). Until the repository
is public, maintainers must preserve those tags manually.

Alternatively use Settings → Rules → Rulesets → New ruleset → Import a ruleset
in the target repository. Review the imported rules and enable enforcement.
If a ruleset already exists, inspect its ID and use PUT on that ruleset endpoint
rather than creating another.

## Verify

```sh
gh api "repos/ugns/$repo/rulesets"
gh api "repos/ugns/$repo/rules/branches/main"
```

Inspect all applicable full ruleset definitions using their returned IDs. Confirm active
enforcement, targets, conditions, required checks (where configured) and empty
bypass lists. Confirm check names against actual successful GitHub Actions check
runs. Repository settings should also enforce squash-only merging and automatic
merged-branch deletion.

Both default branch rulesets require pull requests with squash as the only
allowed merge method, resolved review conversations, linear history, and
prohibit force pushes and branch deletion. Zero required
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
