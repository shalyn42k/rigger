"""What the Rigs and Health dialogs decide, without a display.

Ported from the QML panes. The registry itself — rigs.conf, the exclude files —
belongs to lib/rigreg.lua; this only says which `rigger rigs` command an act is.
"""

import re
from pathlib import Path


def dirs(rig):
    """Every directory a rig could hand to ~/.config: (name, handed over?)."""
    excluded = set(rig.get("exclude") or [])
    names = set(rig.get("links") or []) | excluded
    return [(d, d not in excluded) for d in sorted(names)]


def add_cmd(path):
    return ["rigger", "rigs", "add", path]


def added(said):
    """What `rigs add` said, as (heading, text) for a message. The text is
    rigger's own (lib/answers.sh, lib/adopt.sh); only the heading is picked here."""
    lines = [line.strip() for line in said.splitlines() if line.strip()]
    first = lines[0] if lines else ""
    if first.startswith(("copied your config", "linked to ")):
        heading = "Your config is a rig now"
    elif first.startswith("this is already the rig"):
        heading = "Already on the list"
    else:
        heading = "Rig added"
    # Every step a paragraph of its own; what is indented deeper belongs to the
    # step above it. In one block the dialog is a wall of centred text.
    text = ""
    for line in said.splitlines():
        if line.strip():
            text += ("\n" if line.startswith("    ") else "\n\n") + line.strip()
    return heading, text.strip()


def rename_cmd(old, new):
    return ["rigger", "rigs", "rename", old, new]


def toggle_cmd(rig, d, on):
    return ["rigger", "rigs", "include" if on else "exclude", rig, d]


def has_problems(report):
    """The same verdict as the QML badge. Strays are listed, not a problem: a
    badge that is always on is a badge nobody reads. No report at all — the
    command failed — is a problem."""
    if not report:
        return True
    if report.get("problems"):
        return True
    if report.get("hyprIsOurs") is False:
        return True
    if "norigs" in report or report.get("lastError"):
        return True
    return any(rig.get("warnings") or rig.get("needs") for rig in report.get("rigs") or [])


# ── a rig's logo and wallpaper ────────────────────────────────────────────

def parse_scan(text):
    """`rigger scan` -> {name: {"wallpaper": path, "logo": path}}; "" when none."""
    out = {}
    for line in text.splitlines():
        if not line.strip():
            continue
        f = (line.split("\t") + [""] * 5)[:5]
        out[f[0]] = {"wallpaper": f[2], "logo": f[4]}
    return out


def art_cmd(rig, kind, path):
    """Choose a logo or wallpaper for a rig; None forgets the choice."""
    return ["rigger", "rigs", kind, rig, path if path else "-"]


def chosen(path, rig, kind, config_home):
    """Whether `path` is the person's own choice rather than something found in
    the rig — only then is there a choice to reset."""
    return bool(path) and path.startswith(f"{config_home}/rigger/rigs/{rig}/{kind}.")


# ── the switcher's transition ─────────────────────────────────────────────
#
# One word in a file: ~/.config/rigger/rigs/<rig>/transition for a rig,
# ~/.config/rigger/transition for all of them. `rigger transition <rig>` is what
# resolves them (the rig author's own file sits between the two); this only reads
# the two the person owns, to show the choice, and says which command writes it.

_KNOWN_TRANSITIONS = ("sweep", "snap", "stages", "none")


def transition_names(root):
    """The transitions that exist: the plain-word names of the files in
    src/switch/transitions/, the known four first and in their usual order."""
    found = set()
    folder = Path(root) / "src" / "switch" / "transitions"
    if folder.is_dir():
        for f in folder.glob("*.qml"):
            if re.fullmatch(r"[a-z0-9-]+", f.stem):
                found.add(f.stem)
    known = [n for n in _KNOWN_TRANSITIONS if n in found]
    return known + sorted(found - set(known))


def parse_transition(text):
    """The first line that is neither blank nor a # comment, trimmed; "" if none.
    The same reading as `rigger transition`."""
    for line in text.splitlines():
        line = line.strip()
        if line and not line.startswith("#"):
            return line
    return ""


def transition_file(rig, config_home):
    """Where a rig's own choice lives; with rig=None, the one for all rigs.
    None for a name that is not a plain folder name."""
    base = Path(config_home) / "rigger"
    if rig is None:
        return base / "transition"
    if rig in ("", ".", "..") or "/" in rig:
        return None
    return base / "rigs" / rig / "transition"


def read_transition(rig, config_home):
    """The word chosen in that file, or "" when there is none or it can't be read."""
    path = transition_file(rig, config_home)
    if path is None:
        return ""
    try:
        return parse_transition(path.read_text(encoding="utf-8", errors="replace"))
    except OSError:
        return ""


def transition_cmd(rig, name):
    """Choose a transition for a rig, or with rig=None for all of them; name=None
    ("Default") removes the file. `rigger` writes it through a temporary file."""
    return ["rigger", "rigs", "transition", rig if rig is not None else "--global",
            name if name else "-"]


def transition_index(value, names):
    """Where `value` sits in the choices [Default, *names]; 0 (Default) for none
    or for a word that is not a transition."""
    return names.index(value) + 1 if value in names else 0
