
def dirs(rig):
    excluded = set(rig.get("exclude") or [])
    names = set(rig.get("links") or []) | excluded
    return [(d, d not in excluded) for d in sorted(names)]


def add_cmd(path):
    return ["rigger", "rigs", "add", path]


def added(said):
    lines = [line.strip() for line in said.splitlines() if line.strip()]
    first = lines[0] if lines else ""
    if first.startswith(("copied your config", "linked to ")):
        heading = "Your config is a rig now"
    elif first.startswith("this is already the rig"):
        heading = "Already on the list"
    else:
        heading = "Rig added"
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
    if not report:
        return True
    if report.get("problems"):
        return True
    if report.get("hyprIsOurs") is False:
        return True
    if "norigs" in report or report.get("lastError"):
        return True
    return any(rig.get("warnings") or rig.get("needs") for rig in report.get("rigs") or [])


def parse_scan(text):
    out = {}
    for line in text.splitlines():
        if not line.strip():
            continue
        f = (line.split("\t") + [""] * 5)[:5]
        out[f[0]] = {"wallpaper": f[2], "logo": f[4]}
    return out


def art_cmd(rig, kind, path):
    return ["rigger", "rigs", kind, rig, path if path else "-"]


def chosen(path, rig, kind, config_home):
    return bool(path) and path.startswith(f"{config_home}/rigger/rigs/{rig}/{kind}.")
