# Article companion snapshots

This repository accompanies the Infrastructure as Code Without the
Overengineering series. The default branch evolves; published examples refer
to validated historical commits.

## Naming

- `article/part-NN/final`: final snapshot for a numbered article.
- `article/part-NN/<checkpoint>`: intermediate snapshot, with a lowercase,
  hyphen-separated checkpoint name.
- `v*`: reserved for versioned releases, not article milestones.

**Git ref naming constraint:** Git cannot store a tag and a nested tag under
that same name. Use `article/part-NN/final` consistently; do not create the bare
`article/part-NN` tag.

## Lifecycle

After a checkpoint PR is squash-merged, verify the main-branch checks and
perform the relevant deployment validation. Record the full commit SHA.
The maintainer creates an annotated tag at that exact commit, not at an
unverified moving branch tip. For example, with an already reviewed commit:

```sh
git fetch origin --prune --tags
git merge-base --is-ancestor "$verified_commit" origin/main &&
  git tag -a article/part-02/baseline "$verified_commit" -m "Part 2: baseline deployment" &&
  git push origin refs/tags/article/part-02/baseline
```

Never move or delete a published checkpoint. If corrections are needed,
publish a new checkpoint with a distinct name and document the correction.
The [snapshot ruleset](../github/rulesets/example-infrastructure/protect-article-snapshots.json)
will be activated when the repository becomes public.

## Companion documents

Use `articles/part-NN.md` for the article title and published URL, prerequisites,
ordered checkpoints, full commit SHA references, application versions and OCI
index digests where relevant, and reproduction and verification instructions.
Link individual files or lines using full commit SHA permalinks. Do not link
readers to moving branch tips for historical examples. Do not publish links
to uncreated tags as if they already exist.

Application releases remain in the separate example-app repository. Deploy
using immutable image digests; article tags identify infrastructure commits,
not application artifacts.

## Index

- [Part 2 — Running Production Containers Without Kubernetes](part-02.md) (operational checkpoints validated; publication pending).

Maintainers: see the [publication checklist](publication.md).
