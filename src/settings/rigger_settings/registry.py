"""What the Rigs and Health dialogs decide, without a display.

Ported from the QML panes. The registry itself — rigs.conf, the exclude files —
belongs to lib/rigreg.lua; this only says which `rigger rigs` command an act is.
"""


def dirs(rig):
    """Every directory a rig could hand to ~/.config: (name, handed over?)."""
    excluded = set(rig.get("exclude") or [])
    names = set(rig.get("links") or []) | excluded
    return [(d, d not in excluded) for d in sorted(names)]


def add_cmd(path):
    return ["rigger", "rigs", "add", path]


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
