import json
from collections.abc import Callable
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
    squeezed = q.replace(" ", "")
    return bool(squeezed) and squeezed in row.keys.lower().replace(" ", "")


def remap_for(rig, keys):
    for r in rig.remaps:
        if not r.get("drop") and r.get("applied") and r.get("to") == keys:
            return r
    return None


def editable_in(row, rig_name):
    bind = row.per.get(rig_name)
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
    label: str | None = None
    argv: list | None = None


def dropped_in(rig, keys):
    for r in rig.remaps:
        if r.get("drop") and r.get("applied") and r.get("from") == keys:
            return r
    return None


def notices(rigs):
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


MODIFIERS = ("SUPER", "CTRL", "ALT", "SHIFT")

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
    row = by_keys.get(keys)
    if row is None or (rig is not None and rig not in row.per):
        return "free", None
    if rig is not None or row.mark == "same":
        return "taken", row
    return "differs", row


def density(by_keys, key, rig):
    return sum(1 for keys, row in by_keys.items()
               if humanize.split_combo(keys)[1] == key and (rig is None or rig in row.per))


def pick_outcome(by_keys, keys, rig, own):
    if keys == own:
        return "same", None
    state, row = key_state(by_keys, keys, rig)
    return ("free", None) if state == "free" else ("taken", row)


def move_cmd(rig, row, to):
    return ["kbm", "remap", rig.name, _source(rig, row), to]


def set_cmd(action, to):
    return ["kbm", "set", action, to]


def apply_cmd(argv):
    return ["kbm", "apply"] if argv[:2] == ["kbm", "set"] else ["kbm", "reload"]


@dataclass
class Line:
    rigs: list[str]
    bind: dict | None


def rig_lines(row, names):
    lines = {}
    for name in names:
        bind = row.per.get(name)
        kind = None
        if bind:
            owner = bind.get("owner")
            kind = (bind["dispatcher"], owner if owner in ("shared", "machine") else "rig")
            if kind == ("function", "rig"):
                kind += (name,)
        lines.setdefault(kind, Line([], bind)).rigs.append(name)
    return list(lines.values())


def where_label(rigs, names):
    if len(rigs) == len(names) and len(names) > 1:
        return "in both rigs" if len(names) == 2 else "in every rig"
    return "in " + ", ".join(rigs)


def panel_lines(by_keys, rigs, keys, rig_filter):
    row = by_keys.get(keys)
    if row is None:
        return None
    if rig_filter is not None and rig_filter not in row.per:
        rig = next((r for r in rigs if r.name == rig_filter), None)
        if not (rig and dropped_in(rig, keys)):
            return None
    return rig_lines(row, [r.name for r in rigs])


@dataclass
class Offer:
    kind: str
    rig: str | None
    argv: list | None = None
    to_argv: Callable | None = None
    tip: str = ""
    does: tuple = ()


@dataclass
class LineOffers:
    offers: list
    change_in: str = ""
    note: str = ""


MACHINE_NOTE = ("Set in hypr-local, this machine's own settings. "
                "Change it in ~/.config/hypr-local/hyprland.lua")


def line_offers(row, rigs, line, target):
    by_name = {r.name: r for r in rigs}
    order = sorted(line.rigs, key=lambda n: n != target)
    if line.bind is None:
        name = next((n for n in order if dropped_in(by_name[n], row.keys)), None)
        if name is None:
            return LineOffers([])
        offers = [Offer("restore", name, ["kbm", "unremap", name, row.keys],
                        tip=f"{row.keys} was removed in {name}")]
    else:
        name = next((n for n in order if editable_in(row, n)), None)
        if name is None:
            owner = line.bind.get("owner")
            if owner == "machine":
                return LineOffers([], note=MACHINE_NOTE)
            if owner == "shared" and row.action:
                action = row.action
                return LineOffers(
                    [Offer("change_key", None, to_argv=lambda to: set_cmd(action, to),
                           does=(action,))],
                    note=f"“{action}” is shared by every rig")
            return LineOffers([])
        rig = by_name[name]
        offers = [Offer("move", name, to_argv=lambda to: move_cmd(rig, row, to),
                        tip=f"Move to another key in {name}",
                        does=(line.bind["dispatcher"], _source(rig, row))),
                  Offer("remove", name, remove_cmd(rig, row),
                        tip=f"{row.keys} stops doing anything in {name}")]
        undo = undo_cmd(rig, row)
        if undo:
            offers.append(Offer("undo", name, undo, tip=f"Moved here from {undo[3]}"))
    return LineOffers(offers, change_in=name if len(line.rigs) > 1 else "")


def find_offer(by_keys, rigs, keys, rig, kind, target, does):
    row = by_keys.get(keys)
    if row is None:
        return None
    for line in rig_lines(row, [r.name for r in rigs]):
        for offer in line_offers(row, rigs, line, rig or target).offers:
            if (offer.kind, offer.rig, offer.does) == (kind, rig, does):
                return offer
    return None


KEYS_WIDE = 15.0
KEY_ASPECT = 0.9
KEY_ROWS = len(LAYOUT) * KEY_ASPECT
UNIT_MIN, UNIT_MAX = 28, 140
UNIT_BESIDE = 36
BELOW_GAIN = 1.3
PANEL_MIN = 160
GAP = 8


def _clamp(value, low, high):
    return max(low, min(value, high))


def key_unit(width, height):
    return _clamp(min(width / KEYS_WIDE, height / KEY_ROWS), UNIT_MIN, UNIT_MAX)


def margin(width):
    return _clamp(round(width / 60), 8, 40)


def panel_width(width):
    return _clamp(round(width * 0.26), 270, 640)


def narrow(width):
    return (width - panel_width(width) - 3 * margin(width)) / KEYS_WIDE < UNIT_BESIDE


def below_panel(height):
    return max(round(height / 3), PANEL_MIN)


def foot_reserve(u):
    return max(28, round(u * 0.45))


def arrange(width, height, panel=True):
    m = margin(width)

    def unit(across, down):
        u = key_unit(across, down - foot_reserve(UNIT_MIN))
        return key_unit(across, down - foot_reserve(u))

    down = height - 2 * m - GAP
    if not panel:
        return False, unit(width - 2 * m, down)
    beside = unit(width - panel_width(width) - 3 * m, down)
    under = unit(width - 2 * m, down - below_panel(height) - GAP)
    if narrow(width) or under >= beside * BELOW_GAIN:
        return True, under
    return False, beside


def key_font(u):
    return _clamp(round(u * 0.27), 9, 34)


def panel_font(u):
    return _clamp(round(u * 0.22) + 3, 12, 26)


def header_font(width):
    return 0 if width < 1600 else _clamp(15 + (width - 1600) // 300, 15, 20)


def bar_rows(width, mods, tools, title):
    return 1 if width >= mods + tools + title else 2
