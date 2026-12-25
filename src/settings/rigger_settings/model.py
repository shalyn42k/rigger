"""Rig dumps turned into table rows, and the decisions the window makes on them.

Ported from the QML surface's Binds.qml, keeping the two things it learned the
hard way:

- A row's `keys` is where a bind ENDED UP. A moved key is filed under the
  rule's destination, while the rule itself is keyed on the combo the rig
  writes. An edit has to name the rig's combo, or it writes a second rule the
  rig never triggers.
- A rig that died mid-load applied no rules, so "which rules matched" is
  unknown, not "none". Its load error is reported instead of orphans.
"""

import json
from dataclasses import dataclass

from . import humanize


@dataclass
class Rig:
    name: str
    binds: list
    remaps: list
    remap_error: str = ""
    partial: str = ""


def parse_dump(text):
    try:
        d = json.loads(text)
    except json.JSONDecodeError as e:
        raise ValueError(f"not JSON: {e}") from e
    if not isinstance(d, dict) or "rig" not in d:
        raise ValueError("no rig in the output")
    return Rig(d["rig"], d.get("binds") or [], d.get("remaps") or [],
               d.get("remapError") or "", d.get("partial") or "")


@dataclass
class Row:
    keys: str
    per: dict
    mark: str
    action: str | None

    @property
    def mods(self):
        return humanize.split_combo(self.keys)[0]

    @property
    def key(self):
        return humanize.split_combo(self.keys)[1]


def build_rows(rigs):
    by_keys = {}
    for r in rigs:
        for bind in r.binds:
            per = by_keys.setdefault(bind["keys"], {})
            # A submap reuses combos: it never hides the global bind.
            old = per.get(r.name)
            if old is None or not bind.get("submap") or old.get("submap"):
                per[r.name] = bind
    rows = []
    for keys in sorted(by_keys):
        per = by_keys[keys]
        dispatchers = {b["dispatcher"] for b in per.values()}
        if len(per) < len(rigs):
            mark = "only"
        elif len(dispatchers) > 1:
            mark = "differs"
        else:
            mark = "same"
        action = next((b["action"] for b in per.values()
                       if b.get("source") == "contract" and b.get("action")
                       and b.get("owner") != "machine"), None)
        rows.append(Row(keys, per, mark, action))
    return rows


def bind_for(row, prefer):
    if prefer in row.per:
        return row.per[prefer]
    return row.per[sorted(row.per)[0]]


def rigs_label(row, names):
    if row.mark == "differs":
        return "differs ≠"
    if row.mark == "only":
        return ", ".join(n for n in names if n in row.per)
    return "both" if len(names) == 2 else "all"


def visible(row, rig, cat, query):
    if rig is not None and rig not in row.per:
        return False
    binds = [row.per[rig]] if rig is not None else list(row.per.values())
    if cat != "All" and not any(humanize.category(b) == cat for b in binds):
        return False
    q = query.strip().lower()
    if not q:
        return True
    hay = [row.keys.lower()]
    for b in binds:
        hay.append(humanize.describe(b).lower())
        hay.append((b.get("dispatcher") or "").lower())
    if any(q in h for h in hay):
        return True
    # A combo is typed the way it is pressed — "super+q" — and stored spaced
    # out, so the keys are also compared with every space gone.
    squeezed = q.replace(" ", "")
    return bool(squeezed) and squeezed in row.keys.lower().replace(" ", "")


def remap_for(rig, keys):
    for r in rig.remaps:
        if not r.get("drop") and r.get("applied") and r.get("to") == keys:
            return r
    return None


def editable_in(row, rig_name):
    bind = row.per.get(rig_name)
    # "machine" is hypr-local: no remap rule reaches it, so there is nothing to offer.
    return bind is not None and bind.get("owner") not in ("shared", "machine")


def _source(rig, row):
    moved = remap_for(rig, row.keys)
    return moved["from"] if moved else row.keys


def remove_cmd(rig, row):
    return ["kbm", "remap", rig.name, _source(rig, row), "-"]


def undo_cmd(rig, row):
    moved = remap_for(rig, row.keys)
    return ["kbm", "unremap", rig.name, moved["from"]] if moved else None


@dataclass
class Notice:
    text: str
    label: str | None = None     # the button that undoes it, when one can
    argv: list | None = None


def dropped_in(rig, keys):
    """The rule that took `keys` away in this rig, or None."""
    for r in rig.remaps:
        if r.get("drop") and r.get("applied") and r.get("from") == keys:
            return r
    return None


def notices(rigs):
    """What is off about each rig, each with its way back where there is one.

    A removed key has no row left to click, so its notice is the only place
    the removal can be undone from.
    """
    out = []
    for r in rigs:
        if r.partial:
            out.append(Notice(f"{r.name} failed to load halfway, so its binds are incomplete: "
                              f"{r.partial}"))
        if r.remap_error:
            out.append(Notice(f"{r.name}'s remap table is broken, so none of its moves are in "
                              f"effect: {r.remap_error}"))
        if not r.partial:
            for x in r.remaps:
                if not x.get("applied") and not x.get("drop"):
                    out.append(Notice(f"{r.name}: {x['from']} was moved, but the rig no longer "
                                      "has that key", "Forget the move",
                                      ["kbm", "unremap", r.name, x["from"]]))
        for x in r.remaps:
            if x.get("drop") and x.get("applied"):
                out.append(Notice(f"{r.name}: {x['from']} is removed", "Put it back",
                                  ["kbm", "unremap", r.name, x["from"]]))
    return out


# ── the keyboard ──────────────────────────────────────────────────────────

MODIFIERS = ("SUPER", "CTRL", "ALT", "SHIFT")

# ANSI, in the key names rigbinds-dump prints — TAB and RETURN upper-case,
# punctuation by keysym name — or a picked combo would miss its row. Widths are
# in key units; "" is a gap where a key rigger can't bind (Caps, Shift) would be.
LAYOUT = [
    [("Escape", 1), ("", 0.5), *((f"F{i}", 1) for i in range(1, 13)), ("", 0.5), ("Print", 1)],
    [("grave", 1), *((str(i), 1) for i in [1, 2, 3, 4, 5, 6, 7, 8, 9, 0]),
     ("minus", 1), ("equal", 1), ("BackSpace", 2)],
    [("TAB", 1.5), *((k, 1) for k in "QWERTYUIOP"), ("bracketleft", 1),
     ("bracketright", 1), ("backslash", 1.5)],
    [("", 1.75), *((k, 1) for k in "ASDFGHJKL"), ("semicolon", 1), ("apostrophe", 1),
     ("RETURN", 2.25)],
    [("", 2.25), *((k, 1) for k in "ZXCVBNM"), ("comma", 1), ("period", 1), ("slash", 1),
     ("", 1.75), ("Up", 1)],
    [("", 3.75), ("space", 6.25), ("", 2), ("Left", 1), ("Down", 1), ("Right", 1)],
]


def combo(mods, key):
    return " + ".join([x for x in MODIFIERS if x in mods] + [key])


def index(rows):
    return {r.keys: r for r in rows}


def key_state(by_keys, keys, rig):
    """free / taken / differs — under one rig, or across all of them (rig None)."""
    row = by_keys.get(keys)
    if row is None or (rig is not None and rig not in row.per):
        return "free", None
    if rig is not None or row.mark == "same":
        return "taken", row
    return "differs", row


def density(by_keys, key, rig):
    """How many modifier combinations use this key."""
    return sum(1 for keys, row in by_keys.items()
               if humanize.split_combo(keys)[1] == key and (rig is None or rig in row.per))


def pick_outcome(by_keys, keys, rig, own):
    """What choosing `keys` for a bind that sits on `own` amounts to."""
    if keys == own:
        return "same", None
    state, row = key_state(by_keys, keys, rig)
    return ("free", None) if state == "free" else ("taken", row)


def move_cmd(rig, row, to):
    return ["kbm", "remap", rig.name, _source(rig, row), to]


def set_cmd(action, to):
    return ["kbm", "set", action, to]


def apply_cmd(argv):
    """A contract edit is applied by re-running the contract; a rig edit is
    applied while the config is read, so it needs a re-read."""
    return ["kbm", "apply"] if argv[:2] == ["kbm", "set"] else ["kbm", "reload"]
