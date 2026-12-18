# Working on rigger

Development happens in the private `rigger-dev` repo; the public `rigger` repo
gets only `main` and release tags. On a new machine:

```bash
git clone https://github.com/shalyn42k/rigger-dev.git rigger && cd rigger
git remote add public https://github.com/shalyn42k/rigger.git
git config core.hooksPath .githooks   # blocks pushing anything but main/tags to public
git switch develop
```

Release: merge `develop` into `main`, tag, then `git push public main --tags`.
