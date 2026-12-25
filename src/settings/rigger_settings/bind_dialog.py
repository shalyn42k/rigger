"""What a combo does in every rig, and what can be done to it in one."""

from gi.repository import Adw, GLib, Gtk

from . import humanize, model
from .keyboard import KeyboardWindow, Pick


def _row(title, subtitle=""):
    # Rig text is never markup: a dispatcher may hold `<` or `&`.
    # use_markup off BEFORE the text goes in: set together in the constructor,
    # the title arrives first and is parsed as markup anyway.
    r = Adw.ActionRow(use_markup=False)
    r.set_title(title)
    r.set_subtitle(subtitle)
    r.set_subtitle_selectable(True)
    return r


class BindDialog(Adw.Dialog):
    def __init__(self, win, row, rigs, target):
        super().__init__(title=f"{row.keys}", content_width=620)
        self.win = win

        page = Adw.PreferencesPage()
        per_rig = Adw.PreferencesGroup(title="What it does")
        for r in rigs:
            bind = row.per.get(r.name)
            if bind:
                line = _row(f"{r.name} — {humanize.describe(bind)}", bind["dispatcher"])
            else:
                line = _row(f"{r.name} — not bound")
            per_rig.add(line)
        page.add(per_rig)

        here = Adw.PreferencesGroup(title=GLib.markup_escape_text(f"In {target}"))
        rig = next((r for r in rigs if r.name == target), None)
        if rig and model.editable_in(row, target):
            here.add(self._pick_button(
                "Move to another key", "Move…",
                Pick(f"{humanize.describe(row.per[target])} in {target}", row.keys, target,
                     lambda to: self.win.edit(model.move_cmd(rig, row, to)))))
            here.add(self._button(f"{row.keys} stops doing anything in {target}",
                                  "Remove", "destructive-action",
                                  model.remove_cmd(rig, row)))
            undo = model.undo_cmd(rig, row)
            if undo:
                here.add(self._button(f"Moved here from {undo[3]}", "Put it back",
                                      "suggested-action", undo))
        elif row.action:
            here.add(self._pick_button(
                f"“{row.action}” is shared by every rig", "Change key…",
                Pick(f"{row.action}, in every rig", row.keys, None,
                     lambda to: self.win.edit(model.set_cmd(row.action, to)))))
        elif rig and model.dropped_in(rig, row.keys):
            here.add(self._button(f"{row.keys} was removed in {target}", "Put it back",
                                  "suggested-action", ["kbm", "unremap", target, row.keys]))
        elif row.per.get(target, {}).get("owner") == "machine":
            here.add(_row("Set in hypr-local, this machine's own settings",
                          "Change it in ~/.config/hypr-local/hyprland.lua"))
        else:
            here.add(_row(f"Not bound in {target}"))
        page.add(here)

        view = Adw.ToolbarView(content=page)
        view.add_top_bar(Adw.HeaderBar())
        self.set_child(view)

    def _button(self, title, label, style, argv):
        b = Gtk.Button(label=label, valign=Gtk.Align.CENTER, css_classes=[style])
        b.connect("clicked", lambda *_: self._run(argv))
        r = _row(title)
        r.add_suffix(b)
        return r

    def _pick_button(self, title, label, pick):
        b = Gtk.Button(label=label, valign=Gtk.Align.CENTER, css_classes=["suggested-action"])
        b.connect("clicked", lambda *_: (self.close(), KeyboardWindow(self.win, pick).present()))
        r = _row(title)
        r.add_suffix(b)
        return r

    def _run(self, argv):
        self.close()
        self.win.edit(argv)
