# PR Score label

A GitHub Action that adds the label **easy review** to the pull requests that look easy to
review. When new commits make a pull request harder, it removes the label.

The score comes from [pr_score](https://github.com/nebulab/pr_score). Lower is better, and below 6
is a good score. It is an estimate from the shape of the commits, not a judgment on the code.

## Usage

```yaml
# .github/workflows/pr-score.yml
name: PR Score

on:
  pull_request:
    types: [opened, reopened, synchronize]

permissions:
  pull-requests: write
  issues: write # only to create the label the first time

concurrency:
  group: pr-score-${{ github.event.pull_request.number }}
  cancel-in-progress: true

jobs:
  label:
    runs-on: ubuntu-latest
    steps:
      - uses: nebulab/pr-score-action@main
        with:
          threshold: 6
          label: easy review
```

There is no checkout step: the action reads the commits from GitHub. It needs Ruby 3.2 or later
and `gh`, and the Ubuntu runners of GitHub have both.

| Input | Default | |
|---|---|---|
| `threshold` | `6` | Adds the label when the complexity is **below** this number |
| `label` | `easy review` | The label to add and remove |
| `token` | `github.token` | A token that can write the labels |

| Output | |
|---|---|
| `complexity` | The score, empty when there is none |
| `easy` | `true` when the pull request has the label |

The score and the suggestions are also in the summary of the run.

## Good to know

- **The label follows the score.** If you add it by hand to a hard pull request, the next push
  removes it.
- **Very large pull requests never get the label.** GitHub gives no patch above 300 files.
- **Other errors** make the run fail, and leave the label as it is.
- **Pull requests from forks** have a read-only token, so the label can't be written. The
  `pull_request_target` event solves it, and this action is safe there: it reads the patch as text
  and never runs the code of the pull request. Don't add a checkout of the pull request to the
  same job. Public repositories may also have to
  [allow that event](https://docs.github.com/en/actions/reference/security/securely-using-pull_request_target).

## Development

The tests use a fake `gh`, so they need no network:

```sh
gem install pr_score minitest
ruby test/label_test.rb
```
