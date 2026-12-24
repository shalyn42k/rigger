"""The rigs rigger knows about: add one, rename it, choose what it hands over,
and give it a logo and a wallpaper for the switcher."""

import json
import os
import threading

from gi.repository import Adw, Gdk, GdkPixbuf, GLib, Gtk

from . import commands, registry


def _plain(row):
    row.set_use_markup(False)
    return row


CONFIG_HOME = os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config")

_TRANSITION_HELP = "Default: the rig's own choice, else the one for every rig, else sweep"

_NONE = {
    "logo": "none found — the switcher shows the rig's first letter",
    "wallpaper": "none found — the switch reveals no wallpaper",
}


# Decoded thumbnails by (path, size, mtime). The dialog is rebuilt on every
# open and after every write, and a changed file has a new mtime, so a cached
# one is never stale.
_thumbs = {}


def _thumbnail(widget, path, w, h):
    """Show a small copy of the image once it's decoded, off the main thread.

    Decoding on the main thread, even from an idle callback, froze the window
    for the whole of it: 166 ms for one 4K PNG wallpaper, ~250 ms for the
    dialog with two rigs, right during its opening animation."""
    try:
        key = (path, w, h, os.stat(path).st_mtime_ns)
    except OSError:
        return   # a missing file keeps the placeholder; the path is shown anyway
    if key in _thumbs:
        widget.set_from_paintable(_thumbs[key])
        return

    def show(pix):
        texture = _thumbs[key] = Gdk.Texture.new_for_pixbuf(pix)
        widget.set_from_paintable(texture)
        return False

    def decode():
        try:
            # Twice the size it is shown at, for a scale-2 screen.
            pix = GdkPixbuf.Pixbuf.new_from_file_at_scale(path, w * 2, h * 2, True)
        except GLib.Error:
            return   # an unreadable file keeps the placeholder
        GLib.idle_add(show, pix)

    threading.Thread(target=decode, daemon=True).start()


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
        self.global_group = None
        self.names = registry.transition_names(commands._root())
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

    def tell(self, heading, text):
        """For what has to be read to the end: a toast is one line, cut off."""
        dialog = Adw.AlertDialog(heading=heading, body=text)
        dialog.add_response("ok", "OK")
        dialog.present(self)

    def reload(self):
        # The list first, then what scan found for each rig's logo and wallpaper.
        def listed(code, out, err):
            commands.run(["rigger", "scan"], lambda c, o, _e: self._listed(
                code, out, err, registry.parse_scan(o) if c == 0 else {}))
        commands.run(["rigger", "rigs", "list"], listed)

    def _listed(self, code, out, err, art=None):
        art = art or {}
        if self.global_group:
            self.page.remove(self.global_group)
        if self.group:
            self.page.remove(self.group)
        self.global_group = Adw.PreferencesGroup(
            title="Switching",
            description="How the switcher changes from one rig to another. A rig can "
                        "choose its own below; the rig's author may have chosen one too.")
        self.global_group.add(self._transition_row(None))
        self.page.add(self.global_group)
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
            self.group.add(self._rig_row(rig, art.get(rig["name"], {})))

    def _rig_row(self, rig, art):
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

        # Gtk.Image, not Gtk.Picture: a picture asks for its file's own size and
        # ignores a requested one; an image keeps to pixel_size.
        logo = Gtk.Image(pixel_size=32, valign=Gtk.Align.CENTER,
                         icon_name="image-missing-symbolic")
        if art.get("logo"):
            _thumbnail(logo, art["logo"], 32, 32)
        row.add_prefix(logo)

        rename = Adw.EntryRow(title="Name", text=name, show_apply_button=True)
        rename.connect("apply", lambda e: self._rename(name, e.get_text().strip()))
        row.add_row(rename)
        row.add_row(self._art_row(name, "logo", art.get("logo", "")))
        row.add_row(self._art_row(name, "wallpaper", art.get("wallpaper", "")))
        row.add_row(self._transition_row(name))

        for d, on in registry.dirs(rig):
            sw = _plain(Adw.SwitchRow())
            sw.set_title(d)
            sw.set_subtitle("goes to ~/.config" if on else "stays where it is")
            sw.set_active(on)
            sw.connect("notify::active",
                       lambda s, _p, d=d: self._toggled(s, name, d))
            row.add_row(sw)
        return row

    def _transition_row(self, rig):
        """The look of the switch: for one rig, or with rig=None for all of them.
        "Default" removes the file, so the next one down the line decides."""
        row = _plain(Adw.ComboRow())
        row.set_title("Transition" if rig else "Transition for every rig")
        row.set_subtitle(_TRANSITION_HELP if rig else "Default: sweep")
        choices = ["Default"] + self.names
        row.set_model(Gtk.StringList.new(choices))
        row.set_selected(registry.transition_index(
            registry.read_transition(rig, CONFIG_HOME), self.names))
        who = f"{rig}'s" if rig else "every rig's"

        def changed(r, _p):
            i = r.get_selected()
            if i == Gtk.INVALID_LIST_POSITION:
                return
            name = self.names[i - 1] if i > 0 else None
            self._write(registry.transition_cmd(rig, name),
                        f"{who} transition is {name}" if name else f"{who} transition is the default")
        row.connect("notify::selected", changed)
        return row

    def _art_row(self, name, kind, path):
        row = _plain(Adw.ActionRow())
        row.set_title(kind.capitalize())
        row.set_subtitle(path or _NONE[kind])
        row.set_subtitle_lines(1)
        w, h = (32, 32) if kind == "logo" else (64, 36)
        preview = Gtk.Image(pixel_size=w, valign=Gtk.Align.CENTER,
                            icon_name="image-missing-symbolic")
        if path:
            _thumbnail(preview, path, w, h)
        row.add_prefix(preview)

        if registry.chosen(path, name, kind, CONFIG_HOME):
            reset = Gtk.Button(label="Reset", valign=Gtk.Align.CENTER, css_classes=["flat"],
                               tooltip_text="Forget the chosen one and use what the rig has")
            reset.connect("clicked", lambda *_: self._write(
                registry.art_cmd(name, kind, None), f"{name}'s {kind} is the rig's own again"))
            row.add_suffix(reset)
        choose = Gtk.Button(label="Choose…", valign=Gtk.Align.CENTER)
        choose.connect("clicked", lambda *_: self._pick_image(name, kind))
        row.add_suffix(choose)
        return row

    def _pick_image(self, name, kind):
        images = Gtk.FileFilter(name="Images")
        for mime in ("image/png", "image/jpeg", "image/webp"):
            images.add_mime_type(mime)
        if kind == "logo":
            images = Gtk.FileFilter(name="SVG or PNG")
            images.add_mime_type("image/svg+xml")
            images.add_mime_type("image/png")
        dialog = Gtk.FileDialog(title=f"Pick {name}'s {kind}", default_filter=images)

        def picked(d, result):
            try:
                f = d.open_finish(result)
            except GLib.Error:   # cancelled
                return
            if f and f.get_path():
                self._write(registry.art_cmd(name, kind, f.get_path()),
                            f"{name}'s {kind} is set")
        dialog.open(self.win, None, picked)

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
                adopted = registry.adopted(message) if argv[2] == "add" else None
                if adopted:
                    self.tell("Your config is a rig now", adopted)
                else:
                    self.toast(said or (("added: " if argv[2] == "add" else "") + message))
            else:
                self.tell("That didn't work", message.removeprefix("rigger: "))
            self._pump()
        commands.write(argv, done)

    def _switch(self, name):
        # Through the switcher, pointed at this rig: it asks about what the rig
        # needs, shows the overlay and reports a failure. Detached, then quit:
        # this window must not sit on top of the overlay.
        commands.detach(["rigger", "menu", name])
        self.win.get_application().quit()
