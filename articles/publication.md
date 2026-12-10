# Part 2 publication checklist (maintainer only)

This is not a reader deployment prerequisite. All visibility changes,
tag creation and release publication are explicit maintainer actions.
Do not publish until the audit and final review pass.

## Before changing visibility

- Confirm both repositories' main-branch CI is green, no unexpected PRs,
  and all three historical annotated snapshot tags resolve to the recorded
  commits. Create the final annotated snapshot at the reviewed, merged
  documentation/governance commit only after verifying its runtime files
  match the validated upgrade checkpoint.
- Audit all material that becomes public: Git history (including accessible
  historical PR refs), issue and PR content/comments, Actions logs and
  downloadable artifacts, release assets, and published image layers.
  Keep audit output outside the repositories. Resolve findings before
  publication; do not commit credentials or audit archives.
- Check the application audit remains valid for the exact release digests.
  Confirm temporary workflow artifacts have expired or have been reviewed
  and explicitly approved for disclosure. Repeat the artifact inventory
  immediately before visibility changes.
- Verify private-compatible settings in [repository governance](../github/README.md).
  Freeze unnecessary dependency updates until launch. Confirm release drafts,
  assets, checksums and immutable image references; do not rebuild or retag
  images just to change visibility.
- Inspect organization policies and visibility consequences. Public repository
  visibility and package visibility are independent. Public GHCR package
  visibility cannot be reverted to private; treat disclosure as irreversible.

## Publication sequence

1. After maintainer approval, change the two repository visibilities to public
   and verify the resulting settings. Do not change visibility in CI.
2. Immediately apply or reconcile the reviewed default-branch and release-tag
   rulesets for both repositories and the article-snapshot ruleset for
   infrastructure. Verify enforcement and actual required check contexts.
   Enable the public-only external fork contributor approval policy for both.
   Check available secret scanning, push protection and private vulnerability
   reporting settings. See [repository governance](../github/README.md).
3. Separately make the GHCR example-app package public using the package
   settings. Verify both pinned OCI indexes are accessible anonymously.
4. Publish the existing v1.0.0 draft first and v1.1.0 second (latest).
   Verify release titles, notes, assets and checksums. No release rebuild.
5. Complete the anonymous acceptance checks below before distributing the
   article or repository links. Record the article URL once published and
   resume normal dependency updates after launch. Do not move existing tags.

## Anonymous acceptance

Use a clean disposable environment with no GitHub credentials, registry
logins, credential helpers, or injected authentication tokens. These
commands should work without any login:

```bash
git ls-remote https://github.com/ugns/example-app.git HEAD
git ls-remote https://github.com/ugns/example-infrastructure.git HEAD
git ls-remote https://github.com/ugns/example-infrastructure.git 'refs/tags/article/part-02/*'
podman pull ghcr.io/ugns/example-app@sha256:73d177696c72b64097456054a801d2f49532202943b19579ea53e073f30d59be
podman pull ghcr.io/ugns/example-app@sha256:c343ff76c0ef62451648f1895693eadd1ebdefb0545fc205c17c54eda966cfc3
```

Check the returned image metadata against the pinned indexes and expected
versions. Inspect both indexes for linux/amd64 and linux/arm64. Verify
release pages and assets from an unauthenticated browser or HTTP client.
Check that the final snapshot and historical checkpoint links resolve
anonymously. Record evidence and any limitations outside the repositories.

If any public-access check fails, do not announce readiness. Resolve access
or governance problems before the article is published. Never upload a
registry credential or CA private key to make an example reproducible.
