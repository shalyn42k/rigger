"""The rigs rigger knows about: add one, rename it, choose what it hands over."""

import json

from gi.repository import Adw, Gtk

from . import commands, registry


def _plain(row):
    row.set_use_markup(False)
    return row


class RigsDialog(Adw.Dialog):
    def __init__(self, win):
        super().__init__(title="Rigs", content_width=620, content_height=560)
        self.win = win
        self.page = Adw.PreferencesPage()
        view = Adw.ToolbarView(content=self.page)
        header = Adw.HeaderBar()
        add = Gtk.Button(label="Add rig…", css_classes=["suggested-action"])
        add.connect("clicked", self._pick_folder)
        header.pack_start(add)
        view.add_top_bar(header)
        self.toasts = Adw.ToastOverlay(child=view)
        self.set_child(self.toasts)
        self.group = None
        # Writes run one at a time, in the order they were asked for: five
        # quick clicks on one switch are five include/exclude commands, and run
        # side by side they finish in any order and leave the state of
        # whichever came last, not of the last click.
        self.queue, self.busy, self.wrote = [], False, False
        # Which rigs are open survives a redraw; otherwise every toggle
        # collapsed the rig it was made in.
        self.expanded = set()
        self.reload()

    def toast(self, text):
        self.toasts.add_toast(Adw.Toast(title=text, use_markup=False, timeout=5))

    def reload(self):
        commands.run(["rigger", "rigs", "list"], self._listed)

    def _listed(self, code, out, err):
        if self.group:
            self.page.remove(self.group)
        self.group = Adw.PreferencesGroup(
            description="A rig is a folder with a Hyprland config inside. "
                        "Switches on mark which of its directories go to ~/.config.")
        self.page.add(self.group)
        try:
            rigs = json.loads(out) if code == 0 else None
        except json.JSONDecodeError:
            rigs = None
        if rigs is None:
            self.group.add(_plain(Adw.ActionRow(title="Couldn't read the rigs",
                                                subtitle=err.strip() or out.strip())))
            return
        if not rigs:
            self.group.add(_plain(Adw.ActionRow(title="No rigs yet",
                                                subtitle="Add one: pick the folder it lives in")))
        for rig in rigs:
            self.group.add(self._rig_row(rig))

    def _rig_row(self, rig):
        name = rig["name"]
        active = name == self.win.active
        row = _plain(Adw.ExpanderRow())
        row.set_expanded(name in self.expanded)
        row.connect("notify::expanded", lambda r, _p: (self.expanded.add if r.get_expanded()
                                                        else self.expanded.discard)(name))
        row.set_title(name + ("  ·  active" if active else ""))
        row.set_subtitle(rig.get("path", ""))
        if not active:
            go = Gtk.Button(label="Switch", valign=Gtk.Align.CENTER)
            go.connect("clicked", lambda *_: self._switch(name))
            row.add_suffix(go)

        rename = Adw.EntryRow(title="Name", text=name, show_apply_button=True)
        rename.connect("apply", lambda e: self._rename(name, e.get_text().strip()))
        row.add_row(rename)

        for d, on in registry.dirs(rig):
            sw = _plain(Adw.SwitchRow())
            sw.set_title(d)
            sw.set_subtitle("goes to ~/.config" if on else "stays where it is")
            sw.set_active(on)
            sw.connect("notify::active",
                       lambda s, _p, d=d: self._toggled(s, name, d))
            row.add_row(sw)
        return row

    def _pick_folder(self, *_):
        dialog = Gtk.FileDialog(title="Pick the rig's folder")
        dialog.select_folder(self.win, None, self._picked)

    def _picked(self, dialog, result):
        try:
            folder = dialog.select_folder_finish(result)
        except Exception:  # cancelled
            return
        if folder and folder.get_path():
            self._write(registry.add_cmd(folder.get_path()))

    def _rename(self, old, new):
        if not new:
            self.toast("A rig needs a name")
            return
        if new != old:
            self.expanded.discard(old)
            self.expanded.add(new)
            self._write(registry.rename_cmd(old, new), f"{old} is now {new}")

    def _toggled(self, switch, rig, d):
        on = switch.get_active()
        switch.set_subtitle("goes to ~/.config" if on else "stays where it is")
        self._write(registry.toggle_cmd(rig, d, on),
                    f"{d} {'goes to' if on else 'no longer goes to'} ~/.config in {rig}")

    def _write(self, argv, said=None):
        """Queue a write; `said` replaces the command's own output on success
        (an exclude prints the list it now holds, which means nothing here)."""
        self.queue.append((argv, said))
        self._pump()

    def _pump(self):
        if self.busy:
            return
        if not self.queue:
            if self.wrote:
                self.wrote = False
                self.reload()
                self.win.reload()
            return
        argv, said = self.queue.pop(0)
        self.busy = True

        def done(ok, message):
            self.busy, self.wrote = False, True
            if ok:
                self.toast(said or (("added: " if argv[2] == "add" else "") + message))
            else:
                self.toast(message)
            self._pump()
        commands.write(argv, done)

    def _switch(self, name):
        # Detached, then quit: the switch shows its own full-screen overlay, and
        # this window must not sit on top of it.
        commands.detach(["rigger", "switch", name])
        self.win.get_application().quit()
