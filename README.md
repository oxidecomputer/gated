# gated

gated allows to "close the gate" in a repository, preventing PRs from being
merged until the gate is re-opened. It can be used with one-off invocations of
`gated.sh`, no persistent service is needed.

## Usage

To use gated, you need admin permissions on the GitHub repository you want to
interact with, and a fine-grained personal access token with the following
permissions (in the `GITHUB_TOKEN` environment variable):

| Permission      | Access         |
| --------------- | -------------- |
| Administration  | Read and write |
| Commit statuses | Read and write |
| Pull requests   | Read-only      |

If you use the `gh` CLI, you can extract your token with `gh auth token`.

**Close the gate:**

```
./gated.sh close ORG/REPO
```

**Open the gate:**

```
./gated.sh open ORG/REPO
```

**Check the status of the gate:**

```
./gated.sh status ORG/REPO
```

**Allow merging a PR when the gate is closed:**

```
./gated.sh bypass ORG/REPO PR_NUMBER
```

## How it works

gated is a thin layer on top of the GitHub API, automating the creation of a
[GitHub ruleset] (the new generation of branch protection) that only allows
merging PRs with the "gate closed" CI check passing.

Closing the gate creates that ruleset (from the template in `ruleset.json`), and
opening the gate deletes it. As we have no CI with that name, in practice this
prevents merging PRs while the ruleset is enabled.

To allow merging a PR when the gate is closed, gated uses the [commit status API]
to create a CI check with the required name, allowing that PR to be merged. Due
to limitations of the GitHub API, the check has to be manually created every
time a new commit is pushed on the PR.

[GitHub ruleset]: https://docs.github.com/en/enterprise-cloud@latest/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/about-rulesets
[commit status API]: https://docs.github.com/en/rest/commits/statuses
