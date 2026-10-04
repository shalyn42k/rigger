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
    return any(rig.get("warnings") for rig in report.get("rigs") or [])
