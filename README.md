# PR Score

A GitHub Action that scores how hard a pull request is to review.

- It adds the label **easy review** to the pull requests that look easy. When new commits make a
  pull request harder, it removes the label.
- It explains the score in a comment: the score of each commit, the suggestions, and how the score
  is calculated. New commits update the same comment, so there is only one per pull request.

The comment starts like this:

> ### PR Score: Moderate (7.68)
>
> | Commit | Complexity | Message clarity | Effective lines | Subject |
> |---|---|--:|--:|---|
> | f438740d9d | Moderate (7.64) | 100% | 153 of 245 | Explain the score in a comment on the pull request |
> | 3eb7c4aff8 | Very easy (4.32) | 100% | 19 of 23 | Score the pull requests of this repository |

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
      - uses: nebulab/pr-score-action@v1
        with:
          threshold: 6
          label: easy review
          comment: true
```

There is no checkout step: the action reads the commits from GitHub. It needs Ruby 3.2 or later
and `gh`, and the Ubuntu runners of GitHub have both.

| Input | Default | |
|---|---|---|
| `threshold` | `6` | Adds the label when the complexity is **below** this number |
| `label` | `easy review` | The label to add and remove |
| `comment` | `true` | `false` to only use the label |
| `token` | `github.token` | A token that can write the labels and comments |

| Output | |
|---|---|
| `complexity` | The score, empty when there is none |
| `easy` | `true` when the pull request has the label |

The score and the suggestions are also in the summary of the run.

## Good to know

- **The label follows the score.** If you add it by hand to a hard pull request, the next push
  removes it.
- **Very large pull requests never get the label**, and the comment says that there is no score.
  GitHub gives no patch above 300 files.
- **Very long comments** lose the calculation first, then the list of commits. GitHub accepts at
  most 65,536 characters.
- **Other errors** make the run fail. Without a score, the label and the comment stay as they are.
- **Pull requests from forks** have a read-only token, so the label and the comment can't be
  written. The `pull_request_target` event solves it, and this action is safe there: it reads the
  patch as text and never runs the code of the pull request. Don't add a checkout of the pull
  request to the same job. Public repositories may also have to
  [allow that event](https://docs.github.com/en/actions/reference/security/securely-using-pull_request_target).

## Development

The tests use a fake `gh`, so they need no network:

```sh
gem install pr_score minitest
ruby test/label_test.rb
```
