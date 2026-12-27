# Working on rigger

Development happens in the private `rigger-dev` repo; the public `rigger` repo
gets only `main` and release tags. On a new machine:

```bash
git clone https://github.com/shalyn42k/rigger-dev.git rigger && cd rigger
git remote add public https://github.com/shalyn42k/rigger.git
git config core.hooksPath .githooks   # the two hooks below
git switch develop
```

- `pre-push` lets only `main` and tags go to the public repo.
- `commit-msg` refuses a message with a co-author line or a "Generated with Claude" line.

Release: merge `develop` into `main`, tag, then `git push public main --tags`.
