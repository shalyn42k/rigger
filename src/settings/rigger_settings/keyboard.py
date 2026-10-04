"""The drawn keyboard: what's free, what's taken, and picking a new key."""

from gi.repository import Adw, Gdk, Gtk

from . import humanize, model

UNIT = 44  # one key unit, in pixels

_CSS = b"""
.kb-swatch { min-width: 14px; min-height: 14px; border-radius: 4px;
             background: alpha(@view_fg_color, 0.1); }
.kb-key { min-height: 40px; padding: 0 4px; font-size: 0.85em; }
.kb-taken { background: alpha(@accent_bg_color, 0.55); color: @accent_fg_color; }
.kb-differs { background: alpha(@warning_bg_color, 0.55); color: @warning_fg_color; }
.kb-d1 { background: alpha(@accent_bg_color, 0.20); }
.kb-d2 { background: alpha(@accent_bg_color, 0.40); }
.kb-d3 { background: alpha(@accent_bg_color, 0.60); }
.kb-d4 { background: alpha(@accent_bg_color, 0.85); color: @accent_fg_color; }
"""
_STATES = ("kb-taken", "kb-differs", "kb-d1", "kb-d2", "kb-d3", "kb-d4")
_css_loaded = False


def _load_css():
    global _css_loaded
    if _css_loaded:
        return
    provider = Gtk.CssProvider()
    provider.load_from_data(_CSS)
    Gtk.StyleContext.add_provider_for_display(
        Gdk.Display.get_default(), provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
    _css_loaded = True


class Pick:
    """What pick mode is choosing a key for."""

    def __init__(self, what, own, rig, on_pick):
        self.what = what          # shown in the title: "Move window left in serpantinum"
        self.own = own            # the combo the bind sits on now
        self.rig = rig            # the rig whose keys count as taken; None = every rig
        self.on_pick = on_pick    # on_pick(combo)


class KeyboardWindow(Adw.Window):
    def __init__(self, win, pick=None):
        super().__init__(transient_for=win, modal=pick is not None,
                         default_width=int(UNIT * 15.5 + 48),
                         title="Pick a key" if pick else "Keyboard")
        _load_css()
        self.win, self.pick = win, pick
        self.by_keys = model.index(model.build_rows(win.rigs))
        self.mods = set(humanize.split_combo(pick.own)[0].split(" + ")) - {""} if pick else {"SUPER"}

        header = Adw.HeaderBar()
        header.set_decoration_layout(":close")
        self.mod_buttons = {}
        for name in model.MODIFIERS:
            t = Gtk.ToggleButton(label=name, active=name in self.mods)
            t.connect("toggled", self._mods_changed, name)
            header.pack_start(t)
            self.mod_buttons[name] = t

        if pick:
            header.set_title_widget(Adw.WindowTitle(title="Pick a key", subtitle=pick.what))
        else:
            self.names = list(win.names)
            self.rig_drop = Gtk.DropDown.new_from_strings(["All rigs", *self.names])
            current = win._rig()
            if current in win.names:
                self.rig_drop.set_selected(win.names.index(current) + 1)
            self.rig_drop.connect("notify::selected", lambda *_: self._paint())
            header.pack_end(self.rig_drop)
            self.density = Gtk.ToggleButton(label="Density map")
            self.density.connect("toggled", lambda *_: self._paint())
            header.pack_end(self.density)

        grid = Gtk.Grid(column_spacing=4, row_spacing=4, halign=Gtk.Align.CENTER,
                        margin_top=16, margin_bottom=8, margin_start=16, margin_end=16)
        self.keys = {}
        for y, row in enumerate(model.LAYOUT):
            x = 0
            for name, width in row:
                span = round(width * 4)
                if name:
                    btn = Gtk.Button(label=humanize.pretty_key(name), css_classes=["kb-key"])
                    btn.set_size_request(int(UNIT * width), -1)
                    btn.connect("clicked", self._clicked, name)
                    grid.attach(btn, x, y, span, 1)
                    self.keys[name] = btn
                x += span

        # The colours mean nothing until something says what they are.
        # Built once, worded by _paint: what "taken" means depends on whether
        # one rig or all of them are being looked at.
        legend = Gtk.Box(spacing=8, halign=Gtk.Align.CENTER, margin_bottom=6)
        self.legend = {}
        for css in ("kb-taken", "kb-differs", ""):
            swatch = Gtk.Box(css_classes=["kb-swatch"] + ([css] if css else []),
                             valign=Gtk.Align.CENTER)
            label = Gtk.Label(css_classes=["dim-label"], margin_end=10)
            legend.append(swatch)
            legend.append(label)
            self.legend[css] = (swatch, label)
        self.hint = Gtk.Label(label="Hover a key to see what it does",
                              css_classes=["dim-label"], margin_bottom=12, ellipsize=3)
        body = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        body.append(grid)
        body.append(legend)
        body.append(self.hint)
        view = Adw.ToolbarView(content=body)
        view.add_top_bar(header)
        self.toasts = Adw.ToastOverlay(child=view)
        self.set_content(self.toasts)

        esc = Gtk.ShortcutController()
        esc.add_shortcut(Gtk.Shortcut.new(Gtk.ShortcutTrigger.parse_string("Escape"),
                                          Gtk.CallbackAction.new(lambda *_: self.close() or True)))
        self.add_controller(esc)
        self._paint()

    # ── state ─────────────────────────────────────────────────────────────

    def _rig(self):
        if self.pick:
            return self.pick.rig
        item = self.rig_drop.get_selected_item()
        name = item.get_string() if item else "All rigs"
        return None if name == "All rigs" else name

    def _prefer(self):
        return self._rig() or self.win.active

    def refresh(self):
        """Re-read the binds from the main window, after it reloaded them."""
        self.by_keys = model.index(model.build_rows(self.win.rigs))
        if not self.pick and self.names != self.win.names:
            # A rig renamed or added while the map was open.
            keep = self._rig()
            self.names = list(self.win.names)
            self.rig_drop.set_model(Gtk.StringList.new(["All rigs", *self.names]))
            self.rig_drop.set_selected(self.names.index(keep) + 1 if keep in self.names else 0)
        self._paint()

    def _mods_changed(self, button, name):
        (self.mods.add if button.get_active() else self.mods.discard)(name)
        self._paint()

    def _paint(self):
        rig = self._rig()
        self._word_legend(rig)
        dense = not self.pick and self.density.get_active()
        for name, btn in self.keys.items():
            for c in _STATES:
                btn.remove_css_class(c)
            keys = model.combo(self.mods, name)
            state, row = model.key_state(self.by_keys, keys, rig)
            if dense:
                n = model.density(self.by_keys, name, rig)
                if n:
                    btn.add_css_class(f"kb-d{min(n, 4)}")
                btn.set_tooltip_text(f"{humanize.pretty_key(name)}: used by {n} combination"
                                     + ("" if n == 1 else "s"))
                continue
            if state != "free":
                btn.add_css_class("kb-" + state)
            btn.set_tooltip_text(self._says(keys, row))

    def _word_legend(self, rig):
        if rig is None:
            words = {"kb-taken": "same in every rig",
                     "kb-differs": "different per rig, or only in some", "": "free"}
        else:
            words = {"kb-taken": f"taken in {rig}", "kb-differs": None, "": "free"}
        for css, (swatch, label) in self.legend.items():
            shown = words[css] is not None
            swatch.set_visible(shown)
            label.set_visible(shown)
            label.set_text(words[css] or "")

    def _says(self, keys, row):
        if row is None:
            return f"{keys}: free"
        if self._rig() is None and row.mark != "same":
            parts = [f"{n}: {humanize.describe(row.per[n])}" if n in row.per else f"{n}: —"
                     for n in self.win.names]
            return f"{keys}\n" + "\n".join(parts)
        return f"{keys}: {humanize.describe(model.bind_for(row, self._prefer()))}"

    # ── clicks ────────────────────────────────────────────────────────────

    def _clicked(self, _btn, name):
        keys = model.combo(self.mods, name)
        if not self.pick:
            state, row = model.key_state(self.by_keys, keys, self._rig())
            self.hint.set_text(self._says(keys, row).replace("\n", "   "))
            if row is not None:
                from .bind_dialog import BindDialog
                BindDialog(self.win, row, self.win.rigs, self._rig() or self.win.active).present(self)
            return

        outcome, row = model.pick_outcome(self.by_keys, keys, self.pick.rig, self.pick.own)
        if outcome == "same":
            self.toasts.add_toast(Adw.Toast(title=f"It is already on {keys}", use_markup=False))
            return
        if outcome == "free":
            self._choose(keys)
            return
        ask = Adw.AlertDialog(heading=f"{keys} is taken",
                              body=f"It does: {humanize.describe(model.bind_for(row, self._prefer()))}. "
                                   "Both binds will fire. Use it anyway?")
        ask.set_body_use_markup(False)
        ask.add_response("cancel", "Cancel")
        ask.add_response("use", "Use it anyway")
        ask.set_response_appearance("use", Adw.ResponseAppearance.DESTRUCTIVE)
        ask.connect("response", lambda _d, r: r == "use" and self._choose(keys))
        ask.present(self)

    def _choose(self, keys):
        self.close()
        self.pick.on_pick(keys)
