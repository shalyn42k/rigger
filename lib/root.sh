# Where rigger is, in RIGGER: the folder above this file's own, with every link
# followed, so the repository can be moved and any path to it works. Everything in
# bin/ loads this first. Loaded with source.
RIGGER="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd)"
