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
            by_keys.setdefault(bind["keys"], {})[r.name] = bind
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
                       if b.get("source") == "contract" and b.get("action")), None)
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
    return any(q in h for h in hay)


def remap_for(rig, keys):
    for r in rig.remaps:
        if not r.get("drop") and r.get("applied") and r.get("to") == keys:
            return r
    return None


def editable_in(row, rig_name):
    bind = row.per.get(rig_name)
    return bind is not None and bind.get("owner") != "shared"


def _source(rig, row):
    moved = remap_for(rig, row.keys)
    return moved["from"] if moved else row.keys


def remove_cmd(rig, row):
    return ["kbm", "remap", rig.name, _source(rig, row), "-"]


def undo_cmd(rig, row):
    moved = remap_for(rig, row.keys)
    return ["kbm", "unremap", rig.name, moved["from"]] if moved else None


def notices(rigs):
    out = []
    for r in rigs:
        if r.partial:
            out.append(f"{r.name} failed to load halfway, so its binds are incomplete: {r.partial}")
        if r.remap_error:
            out.append(f"{r.name}'s remap table is broken, so none of its moves are in effect: "
                       f"{r.remap_error}")
        if not r.partial:
            for x in r.remaps:
                if not x.get("applied") and not x.get("drop"):
                    out.append(f"{r.name}: {x['from']} was moved, but the rig no longer has that key")
        for x in r.remaps:
            if x.get("drop") and x.get("applied"):
                out.append(f"{r.name}: {x['from']} is removed")
    return out
