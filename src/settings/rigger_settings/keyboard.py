"""The drawn keyboard: what's free, what's taken, one key's details, and
picking a new key."""

from dataclasses import dataclass

from gi.repository import Adw, Gdk, GLib, Gtk, Pango

from . import humanize, model
from .key_panel import KeyPanel, pick_title


_CSS = """
.kb-swatch { min-width: 1em; min-height: 1em; border-radius: 0.3em;
             background: alpha(@view_fg_color, 0.1); }
.kb-key { min-width: 0; min-height: 0; padding: 0; font-weight: 600; }
.kb-legend flowboxchild { padding: 0; }
.kb-compact button { padding-left: 8px; padding-right: 8px; }
.kb-picked { outline: 2px solid @accent_color; outline-offset: 1px; }
.kb-taken { background: alpha(@accent_bg_color, 0.55); color: @accent_fg_color; }
.kb-differs { background: alpha(@warning_bg_color, 0.55); color: @warning_fg_color; }
.kb-d1 { background: alpha(@accent_bg_color, 0.20); }
.kb-d2 { background: alpha(@accent_bg_color, 0.40); }
.kb-d3 { background: alpha(@accent_bg_color, 0.60); }
.kb-d4 { background: alpha(@accent_bg_color, 0.85); color: @accent_fg_color; }
.kb-panel { background: alpha(@view_fg_color, 0.06); border-radius: 12px; }
.kp { padding: 1em 1.1em; }
.kp button { min-height: 0; padding: 0.4em 0.9em; border-radius: 0.6em; }
.kp-combo { font-weight: 800; font-size: 1.15em; }
.kp-small { font-size: 0.85em; }
.kp .heading { font-size: 1em; }
"""
# One class per size the keys and the panel can take, so that a resize only
# swaps a class. Corners and the outline grow with the type.
def _sizes(size):
    return range(size(model.UNIT_MIN), size(model.UNIT_MAX) + 1)


_CSS += "".join(f".kb-f{n} {{ font-size: {n}px; border-radius: {max(6, n // 2)}px; }}\n"
                f".kb-f{n}.kb-picked {{ outline-width: {max(2, n // 8)}px; }}\n"
                for n in _sizes(model.key_font))
_CSS += "".join(f".kp-f{n} {{ font-size: {n}px; }}\n"
                f".kb-panel.kp-r{n} {{ border-radius: {n}px; }}\n"
                for n in _sizes(model.panel_font))
# The header only in large windows, and by less.
_CSS += "".join(f".kh-f{n} {{ font-size: {n}px; }}\n" for n in range(15, 21))
_STATES = ("kb-taken", "kb-differs", "kb-d1", "kb-d2", "kb-d3", "kb-d4")
_css_loaded = False


def load_css():
    global _css_loaded
    if _css_loaded:
        return
    provider = Gtk.CssProvider()
    provider.load_from_string(_CSS)
    Gtk.StyleContext.add_provider_for_display(
        Gdk.Display.get_default(), provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
    _css_loaded = True


def _place(widget, x, y, width, height):
    # GTK wants a child measured before it is given a place.
    widget.measure(Gtk.Orientation.HORIZONTAL, -1)
    widget.measure(Gtk.Orientation.VERTICAL, width)
    box = Gdk.Rectangle()
    box.x, box.y, box.width, box.height = x, y, width, height
    widget.size_allocate(box, -1)


def _size(widget, orientation, for_size=-1):
    """(minimum, natural)"""
    return widget.measure(orientation, for_size)[:2]


class _Arranged(Gtk.Widget):
    """A widget that places its own children and lets go of them."""

    def __init__(self, *children, **kw):
        super().__init__(**kw)
        self._children = [c for c in children if c is not None]
        for child in self._children:
            child.set_parent(self)

    def do_dispose(self):
        for child in self._children:
            child.unparent()
        self._children = []
        Gtk.Widget.do_dispose(self)


class KeyGrid(_Arranged):
    """The keys, as large as the width it is given allows. What it asks for is
    fixed: a minimum that followed the keys' size would grow the window."""

    def __init__(self, on_unit):
        self.buttons, self.places = {}, []
        for y, row in enumerate(model.LAYOUT):
            x = 0
            for name, width in row:
                if name:
                    button = Gtk.Button(label=humanize.pretty_key(name), css_classes=["kb-key"])
                    button.get_child().set_ellipsize(Pango.EllipsizeMode.END)
                    self.buttons[name] = button
                    self.places.append((button, x, y, width))
                x += width
        super().__init__(*self.buttons.values())
        self.on_unit, self.unit, self._font, self._queued = on_unit, 0, "", False

    def do_measure(self, orientation, for_size):
        units = model.KEYS_WIDE if orientation == Gtk.Orientation.HORIZONTAL else model.KEY_ROWS
        least = round(units * model.UNIT_MIN)
        return least, least, -1, -1

    def do_size_allocate(self, width, height, baseline):
        u = width / model.KEYS_WIDE
        gap = max(2, round(u * 0.08))
        tall = u * model.KEY_ASPECT
        for button, x, y, span in self.places:
            left, top = round(x * u), round(y * tall)
            _place(button, left, top, round((x + span) * u) - left - gap,
                   round((y + 1) * tall) - top - gap)
        self.unit = u
        if not self._queued:
            self._queued = True
            # Styles must not change while GTK is placing widgets.
            GLib.idle_add(self._restyle)

    def _restyle(self):
        self._queued = False
        font = f"kb-f{model.key_font(self.unit)}"
        if font != self._font:
            for button in self.buttons.values():
                if self._font:
                    button.remove_css_class(self._font)
                button.add_css_class(font)
            self._font = font
        self.on_unit(self.unit)
        return GLib.SOURCE_REMOVE


class MapBody(_Arranged):
    """The keys with their legend, and the panel beside them or below them,
    whichever leaves the keys larger (model.arrange)."""

    def __init__(self, grid, foot, panel=None, on_arranged=None):
        super().__init__(grid, foot, panel)
        self.grid, self.foot, self.panel = grid, foot, panel
        self.on_arranged = on_arranged
        self.arranged = None          # (below, narrow)

    def do_get_request_mode(self):
        return Gtk.SizeRequestMode.HEIGHT_FOR_WIDTH

    def do_measure(self, orientation, for_size):
        keys_w = round(model.KEYS_WIDE * model.UNIT_MIN)
        if orientation == Gtk.Orientation.HORIZONTAL:
            least = keys_w + 2 * model.margin(0)
            return least, least, -1, -1
        width = for_size if for_size > 0 else keys_w + 2 * model.margin(0)
        # Reckoned from the width and the smallest unit only: nothing here may
        # follow the size the keys happen to have now.
        least = (round(model.KEY_ROWS * model.UNIT_MIN) + model.GAP
                 + 2 * model.foot_reserve(model.UNIT_MIN) + 2 * model.margin(width))
        if self.panel is not None and model.narrow(width):
            least += model.PANEL_MIN + model.GAP
        return least, least, -1, -1

    def do_size_allocate(self, width, height, baseline):
        m = model.margin(width)
        below, u = model.arrange(width, height, self.panel is not None)
        side = 0 if self.panel is None or below else model.panel_width(width)
        room = width - 2 * m - (side + m if side else 0)
        foot_h = _size(self.foot, Gtk.Orientation.VERTICAL, room)[0]
        keys_w, keys_h = int(model.KEYS_WIDE * u), int(model.KEY_ROWS * u)
        block = keys_h + model.GAP + foot_h

        x = (width - keys_w - (m + side if side else 0)) // 2
        y = m if below else max(m, (height - block) // 2)
        _place(self.grid, x, y, keys_w, keys_h)
        # The legend may be wider than small keys, so it gets the whole column.
        _place(self.foot, x - (room - keys_w) // 2, y + keys_h + model.GAP, room, foot_h)

        if below:
            # Everything that is left.
            top = y + block + model.GAP
            wide = max(keys_w, min(width - 2 * m, 640))
            _place(self.panel, (width - wide) // 2, top, wide, height - m - top)
        elif side:
            _place(self.panel, x + keys_w + m, m, side, height - 2 * m)
        state = (below, model.narrow(width))
        if self.panel is not None and state != self.arranged:
            self.arranged = state
            # Not while GTK is placing widgets.
            GLib.idle_add(self._tell)

    def _tell(self):
        self.on_arranged(*self.arranged)
        return GLib.SOURCE_REMOVE


class TopBar(_Arranged):
    """Modifiers, title and tools in one row, or modifiers on a row of their
    own when the window is too narrow: a header bar would cut them off."""

    PAD, GAP = 8, 6
    TITLE = 180          # the most room a title is owed before it gives way

    def __init__(self, mods, title, tools):
        super().__init__(mods, title, tools)
        self.mods, self.title, self.tools = mods, title, tools
        self._font = 0

    def do_get_request_mode(self):
        return Gtk.SizeRequestMode.HEIGHT_FOR_WIDTH

    def _rows(self, width):
        title = min(_size(self.title, Gtk.Orientation.HORIZONTAL)[1], self.TITLE)
        return model.bar_rows(width - 2 * self.PAD - 2 * self.GAP,
                              _size(self.mods, Gtk.Orientation.HORIZONTAL)[1],
                              _size(self.tools, Gtk.Orientation.HORIZONTAL)[1], title)

    def _height(self):
        return max(_size(w, Gtk.Orientation.VERTICAL)[1] for w in self._children)

    def do_measure(self, orientation, for_size):
        if orientation == Gtk.Orientation.HORIZONTAL:
            mods = _size(self.mods, orientation)
            title = _size(self.title, orientation)
            tools = _size(self.tools, orientation)
            least = max(mods[0], tools[0] + self.GAP + title[0]) + 2 * self.PAD
            return (least, max(least, mods[1] + title[1] + tools[1] + 2 * self.GAP
                               + 2 * self.PAD), -1, -1)
        rows = 2 if for_size <= 0 else self._rows(for_size)
        tall = rows * self._height() + (rows - 1) * self.GAP + 2 * self.PAD
        return tall, tall, -1, -1

    def _restyle(self, font):
        if self._font:
            self.remove_css_class(f"kh-f{self._font}")
        self._font = font
        if font:
            self.add_css_class(f"kh-f{font}")
        return GLib.SOURCE_REMOVE

    def do_size_allocate(self, width, height, baseline):
        # By the width alone, which the header's own size cannot change.
        if model.header_font(width) != self._font:
            GLib.idle_add(self._restyle, model.header_font(width))
        pad, gap, row = self.PAD, self.GAP, self._height()
        mods = _size(self.mods, Gtk.Orientation.HORIZONTAL)[1]
        tools = _size(self.tools, Gtk.Orientation.HORIZONTAL)[1]
        title_min, title = _size(self.title, Gtk.Orientation.HORIZONTAL)
        _place(self.tools, width - pad - tools, pad, tools, row)
        if not self.title.get_visible():
            title = title_min = 0
        if self._rows(width) == 1:
            _place(self.mods, pad, pad, mods, row)
            left, right = pad + mods + gap, width - pad - tools - gap
        else:
            _place(self.mods, max(pad, (width - mods) // 2), pad + row + gap,
                   min(mods, width - 2 * pad), row)
            left, right = pad, width - pad - tools - gap
        if not self.title.get_visible():
            return
        title = max(title_min, min(title, right - left))
        # In the middle of the window when nothing is in the way there.
        x = max(left, min((width - title) // 2, right - title))
        _place(self.title, x, pad, title, row)


@dataclass
class Move:
    """A move started from the panel, waiting for the new key."""
    keys: str
    rig: str | None
    kind: str
    what: str
    does: tuple


class Pick:
    """What pick mode is choosing a key for."""

    def __init__(self, what, own, rig, on_pick):
        self.what = what          # shown in the title: "Move window left in serpantinum"
        self.own = own            # the combo the bind sits on now
        self.rig = rig            # the rig whose keys count as taken; None = every rig
        self.on_pick = on_pick    # on_pick(combo)


class KeyboardWindow(Adw.Window):
    def __init__(self, win, pick=None):
        # The map opens wide enough for the panel; picking a key has none.
        # Not added to the application on purpose: its class then stays
        # python3, so entry.lua's rule does not force 960x680 on it.
        super().__init__(transient_for=win, modal=pick is not None,
                         default_width=730 if pick else 1050,
                         default_height=390 if pick else 420,
                         title="Pick a key" if pick else "Keyboard")
        load_css()
        self.win, self.pick = win, pick
        self.by_keys = model.index(model.build_rows(win.rigs))
        self.mods = set(humanize.split_combo(pick.own)[0].split(" + ")) - {""} if pick else {"SUPER"}
        self.selected = None          # the key whose details the panel shows
        self.moving = None
        self._shown = None

        mods = Gtk.Box(spacing=6)
        self.mod_buttons = {}
        for name in model.MODIFIERS:
            t = Gtk.ToggleButton(label=name, active=name in self.mods)
            t.connect("toggled", self._mods_changed, name)
            mods.append(t)
            self.mod_buttons[name] = t

        tools = Gtk.Box(spacing=6)
        if pick:
            title = Adw.WindowTitle(title="Pick a key", subtitle=pick.what)
            title.set_tooltip_text(pick.what)
        else:
            title = Adw.WindowTitle(title="Keyboard")
            self.density = Gtk.ToggleButton(label="Density map")
            self.density.connect("toggled", lambda *_: self._paint())
            tools.append(self.density)
            self.names = list(win.names)
            self.rig_drop = Gtk.DropDown.new_from_strings(["All rigs", *self.names])
            self.rig_drop.set_factory(self._names_factory(max_chars=16))
            self.rig_drop.set_list_factory(self._names_factory())
            current = win._rig()
            if current in win.names:
                self.rig_drop.set_selected(win.names.index(current) + 1)
            self.rig_drop.connect("notify::selected", lambda *_: self._paint())
            tools.append(self.rig_drop)
        self.mods_box, self.title_widget = mods, title
        tools.append(Gtk.WindowControls(side=Gtk.PackType.END, decoration_layout=":close"))
        bar = Gtk.WindowHandle(child=TopBar(mods, title, tools))

        self.grid = KeyGrid(self._sized)
        self.keys = self.grid.buttons
        for name, btn in self.keys.items():
            btn.connect("clicked", self._clicked, name)

        # The colours mean nothing until something says what they are.
        # Built once, worded by _paint: what "taken" means depends on whether
        # one rig or all of them are being looked at.
        self.legend_box = legend = Gtk.FlowBox(selection_mode=Gtk.SelectionMode.NONE, halign=Gtk.Align.CENTER,
                             max_children_per_line=3, column_spacing=12)
        self.legend = {}
        for css in ("kb-taken", "kb-differs", ""):
            entry = Gtk.Box(spacing=8)
            entry.append(Gtk.Box(css_classes=["kb-swatch"] + ([css] if css else []),
                                 valign=Gtk.Align.CENTER))
            label = Gtk.Label(css_classes=["dim-label"])
            entry.append(label)
            child = Gtk.FlowBoxChild(child=entry, focusable=False)
            legend.append(child)
            self.legend[css] = (child, label)
        self.foot = foot = Gtk.Box(orientation=Gtk.Orientation.VERTICAL,
                                   valign=Gtk.Align.START, css_classes=["kb-legend"])
        foot.add_css_class(f"kp-f{model.panel_font(model.UNIT_MIN)}")
        self._foot_font = model.panel_font(model.UNIT_MIN)
        foot.append(legend)

        self.panel = scroll = None
        if pick:
            foot.append(Gtk.Label(label="Hover a key to see what it does",
                                  css_classes=["dim-label"], ellipsize=Pango.EllipsizeMode.END))
        else:
            self.panel = KeyPanel(on_run=self.win.edit, on_pick=self._start_move)
            # A scrollbar that stays while there is more below: a row cut at
            # the edge must not look like the last one.
            scroll = Gtk.ScrolledWindow(child=self.panel, css_classes=["kb-panel"],
                                        hscrollbar_policy=Gtk.PolicyType.NEVER,
                                        overlay_scrolling=False,
                                        overflow=Gtk.Overflow.HIDDEN)
        self.scroll = scroll
        self.body = MapBody(self.grid, foot, scroll, self._arranged)
        # Scrolls only when the window is smaller than the smallest layout.
        view = Adw.ToolbarView(content=Gtk.ScrolledWindow(child=self.body, vexpand=True))
        view.add_top_bar(bar)
        self.toasts = Adw.ToastOverlay(child=view)
        self.set_content(self.toasts)

        esc = Gtk.ShortcutController()
        esc.add_shortcut(Gtk.Shortcut.new(Gtk.ShortcutTrigger.parse_string("Escape"),
                                          Gtk.CallbackAction.new(self._escape)))
        self.add_controller(esc)
        self._paint()

    @staticmethod
    def _names_factory(max_chars=-1):
        factory = Gtk.SignalListItemFactory()
        factory.connect("setup", lambda _f, li: li.set_child(Gtk.Label(
            xalign=0, max_width_chars=max_chars,
            ellipsize=Pango.EllipsizeMode.END if max_chars > 0 else Pango.EllipsizeMode.NONE)))
        factory.connect("bind", lambda _f, li: li.get_child().set_text(li.get_item().get_string()))
        return factory

    def _arranged(self, below, narrow):
        """The panel is beside or below the keys; the header is short or not."""
        self.panel.set_wide(below)
        # One short row of header, to leave the height to the panel.
        self.title_widget.set_visible(not narrow)
        (self.mods_box.add_css_class if narrow else self.mods_box.remove_css_class)("kb-compact")
        if narrow:
            self.density.set_icon_name("view-grid-symbolic")
        else:
            self.density.set_label("Density map")
        self.density.set_tooltip_text("Density map")

    def _sized(self, unit):
        font = model.panel_font(unit)
        self.foot.remove_css_class(f"kp-f{self._foot_font}")
        self.foot.add_css_class(f"kp-f{font}")
        self._foot_font = font
        self.legend_box.set_column_spacing(font)
        if self.panel is not None:
            self.panel.set_font(font)
            for c in self.scroll.get_css_classes():
                if c.startswith("kp-r"):
                    self.scroll.remove_css_class(c)
            self.scroll.add_css_class(f"kp-r{font}")

    # ── state ─────────────────────────────────────────────────────────────

    def _rig(self):
        """The rig whose keys count; None = every rig."""
        if self.pick:
            return self.pick.rig
        if self.moving:
            return self.moving.rig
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
            item = self.rig_drop.get_selected_item()
            keep = item.get_string() if item else None
            self.names = list(self.win.names)
            self.rig_drop.set_model(Gtk.StringList.new(["All rigs", *self.names]))
            self.rig_drop.set_selected(self.names.index(keep) + 1 if keep in self.names else 0)
        if self.moving and self._moving_offer() is None:
            self._end_move()
            self._say("The binds changed; the move is cancelled")
        self._paint()

    def _mods_changed(self, button, name):
        (self.mods.add if button.get_active() else self.mods.discard)(name)
        self._paint()

    def _paint(self):
        rig = self._rig()
        if not self.pick:
            # A long name is shortened on the button.
            item = self.rig_drop.get_selected_item()
            self.rig_drop.set_tooltip_text(item.get_string() if item else None)
        self._word_legend(rig)
        dense = not self.pick and not self.moving and self.density.get_active()
        for name, btn in self.keys.items():
            for c in (*_STATES, "kb-picked"):
                btn.remove_css_class(c)
            if name == self.selected:
                btn.add_css_class("kb-picked")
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
        self._show_panel()

    def _show_panel(self):
        if self.panel is None:
            return
        focus = self.get_focus()
        had_focus = focus is not None and focus.is_ancestor(self.panel)
        keys = model.combo(self.mods, self.selected) if self.selected else None
        if self.moving:
            self.panel.moving(self.moving.what, self._cancel_move)
        elif keys is None:
            self.panel.hint()
        elif model.panel_lines(self.by_keys, self.win.rigs, keys, self._rig()) is None:
            self.panel.free(keys)
        else:
            self.panel.show_row(self.by_keys[keys], self.win.rigs, self._prefer())
        if keys != self._shown:
            self._shown = keys
            self.panel.get_parent().get_parent().get_vadjustment().set_value(0)
        # The button that had the focus is gone with the old panel.
        if had_focus:
            self.keys[self.selected].grab_focus()

    def _word_legend(self, rig):
        if rig is None:
            words = {"kb-taken": "same in every rig",
                     "kb-differs": "different per rig, or only in some", "": "free"}
        else:
            words = {"kb-taken": f"taken in {rig}", "kb-differs": None, "": "free"}
        for css, (child, label) in self.legend.items():
            child.set_visible(words[css] is not None)
            label.set_text(words[css] or "")

    def _says(self, keys, row):
        if row is None:
            return f"{keys}: free"
        if self._rig() is None and row.mark != "same":
            parts = [f"{n}: {humanize.describe(row.per[n])}" if n in row.per else f"{n}: —"
                     for n in self.win.names]
            return f"{keys}\n" + "\n".join(parts)
        return f"{keys}: {humanize.describe(model.bind_for(row, self._prefer()))}"

    def _say(self, text):
        self.toasts.add_toast(Adw.Toast(title=text, use_markup=False))

    # ── moving from the panel ─────────────────────────────────────────────

    def _start_move(self, offer, row, line):
        self.moving = Move(row.keys, offer.rig, offer.kind, pick_title(offer, row, line),
                           offer.does)
        self.rig_drop.set_sensitive(False)
        self.density.set_sensitive(False)
        self._paint()
        self.keys[self.selected].grab_focus()

    def _moving_offer(self):
        m = self.moving
        return model.find_offer(self.by_keys, self.win.rigs, m.keys, m.rig, m.kind,
                                self.win.active, m.does)

    def _end_move(self):
        keys, self.moving = self.moving.keys, None
        self.rig_drop.set_sensitive(True)
        self.density.set_sensitive(True)
        # Modifiers were free to change while choosing; the panel goes back to
        # the combo it was showing.
        before = set(humanize.split_combo(keys)[0].split(" + "))
        for name, button in self.mod_buttons.items():
            button.set_active(name in before)

    def _cancel_move(self):
        self._end_move()
        self._paint()
        self.keys[self.selected].grab_focus()

    def _escape(self, *_):
        if self.moving:
            self._cancel_move()
        else:
            self.close()
        return True

    # ── clicks ────────────────────────────────────────────────────────────

    def _clicked(self, _btn, name):
        keys = model.combo(self.mods, name)
        if self.pick:
            own = self.pick.own
        elif self.moving:
            own = self.moving.keys
        else:
            self.selected = name
            self._paint()
            return

        outcome, row = model.pick_outcome(self.by_keys, keys, self._rig(), own)
        if outcome == "same":
            self._say(f"It is already on {keys}")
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
        if self.pick:
            self.close()
            self.pick.on_pick(keys)
            return
        # A reload may have cancelled the move while the question was open.
        if not self.moving:
            return
        offer = self._moving_offer()
        self._cancel_move()
        if offer:
            self.win.edit(offer.to_argv(keys))
