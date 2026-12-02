"""A bind in words.

The dump writes dispatchers the way Hyprland's lua API does —
`window.move({direction=l})`, `exec_cmd(/home/…/rigdo launcher)`. This is the
one place that knows what those mean to a person. It imports nothing from GTK,
so it is tested without a display.

Anything not in the table below is returned as written: an unknown dispatcher
shown raw is honest, one hidden or guessed at is not.
"""

import re

CATEGORIES = ["Windows", "Focus", "Workspaces", "Apps & scripts", "Mouse", "Other"]

_DIRECTIONS = {"l": "left", "r": "right", "u": "up", "d": "down",
               "left": "left", "right": "right", "up": "up", "down": "down"}

_KEYS = {"mouse:272": "Left click", "mouse:273": "Right click",
         "mouse:274": "Middle click", "mouse_down": "Scroll down",
         "mouse_up": "Scroll up", "grave": "`", "minus": "-", "equal": "=",
         "comma": ",", "period": ".", "slash": "/", "semicolon": ";",
         "apostrophe": "'", "backslash": "\\", "bracketleft": "[",
         "bracketright": "]", "space": "Space", "Return": "Enter",
         "Escape": "Esc", "TAB": "Tab", "Tab": "Tab"}

_CALL = re.compile(r"^([\w.]+)\((.*)\)$", re.S)
# Any absolute path inside a command, cut to its last component: the person
# needs `specialcycle.sh`, not the five directories in front of it.
_PATH = re.compile(r"(?<![\w.])/(?:[^\s'\"/]+/)+([^\s'\"/]+)")
# A single word in shell quotes, as rigger's own binds write their paths and
# action names: 'rigger' menu reads as rigger menu.
_QUOTED = re.compile(r"'([^'\s]+)'")


def split_combo(keys):
    parts = [p.strip() for p in keys.split(" + ")]
    return " + ".join(parts[:-1]), parts[-1]


def pretty_key(key):
    return _KEYS.get(key, key)


def _args(text):
    """`{direction=l, x=5}` -> {"direction": "l", "x": "5"}; anything else -> {"": text}."""
    text = text.strip()
    if not (text.startswith("{") and text.endswith("}")):
        return {"": text} if text else {}
    out, depth, cur = {}, 0, ""
    for ch in text[1:-1] + ",":
        if ch in "({[<":
            depth += 1
        elif ch in ")}]>":
            depth -= 1
        if ch == "," and depth == 0:
            if "=" in cur:
                k, v = cur.split("=", 1)
                out[k.strip()] = v.strip()
            cur = ""
        else:
            cur += ch
    return out


def _call(dispatcher):
    m = _CALL.match(dispatcher.strip())
    if not m:
        return dispatcher.strip(), {}
    return m.group(1), _args(m.group(2))


def _workspace(ws):
    if ws == "+1":
        return "Next workspace"
    if ws == "-1":
        return "Previous workspace"
    return f"Go to workspace {ws}"


def describe(bind):
    if bind.get("action"):
        return bind["action"][:1].upper() + bind["action"][1:]

    dispatcher = bind.get("dispatcher") or ""
    name, a = _call(dispatcher)
    direction = _DIRECTIONS.get(a.get("direction", ""))

    if name == "focus":
        if direction:
            return f"Focus window {direction}"
        if "workspace" in a:
            return _workspace(a["workspace"])
    if name == "window.move":
        if direction:
            return f"Move window {direction}"
        if "workspace" in a:
            return f"Move window to workspace {a['workspace']}"
    if name == "window.fullscreen":
        return "Maximize window" if a.get("mode") == "maximized" else "Toggle fullscreen"
    if name == "workspace.toggle_special":
        which = a.get("", "")
        return "Toggle special workspace" + ("" if which in ("", "special") else f" {which}")
    if name == "exec_cmd":
        return "Run: " + _QUOTED.sub(r"\1", _PATH.sub(r"\1", a.get("", "")))
    if name == "global":
        return "Shell action: " + a.get("", "").replace(":", " ")
    if name == "function" and not a:
        return "Custom lua function"

    fixed = {"window.close": "Close window", "window.float": "Toggle floating",
             "window.pin": "Pin window", "window.resize": "Resize window",
             "window.drag": "Drag window", "group.toggle": "Toggle window group",
             "group.next": "Next window in group", "group.prev": "Previous window in group"}
    return fixed.get(name, dispatcher)


def category(bind):
    if "mouse" in (bind.get("keys") or ""):
        return "Mouse"
    name, a = _call(bind.get("dispatcher") or "")
    if "workspace" in a or name.startswith("workspace."):
        return "Workspaces"
    if name == "focus":
        return "Focus"
    if name.startswith(("window.", "group.")):
        return "Windows"
    if name in ("exec_cmd", "global"):
        return "Apps & scripts"
    return "Other"
