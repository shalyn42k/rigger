"""The settings window: a toolbar over a table of binds."""

import json

from gi.repository import Adw, Gio, GLib, GObject, Gtk, Pango

from . import commands, humanize, model, registry
from .bind_dialog import BindDialog
from .health_dialog import HealthDialog
from .keyboard import KeyboardWindow
from .rigs_dialog import RigsDialog

ALL_RIGS = "All rigs"


class RowItem(GObject.Object):
    def __init__(self, row):
        super().__init__()
        self.row = row


class Window(Adw.ApplicationWindow):
    def __init__(self, app):
        super().__init__(application=app, title="Rigger", default_width=960,
                         default_height=680)
        self.rigs, self.names, self.active = [], [], ""
        self.keyboard = None

        self.rig_drop = Gtk.DropDown.new_from_strings([ALL_RIGS])
        self.cat_drop = Gtk.DropDown.new_from_strings(["All", *humanize.CATEGORIES])
        self.search = Gtk.SearchEntry(placeholder_text="Search binds…", hexpand=True)
        for w, sig in ((self.rig_drop, "notify::selected"),
                       (self.cat_drop, "notify::selected"),
                       (self.search, "search-changed")):
            w.connect(sig, self._refilter)
        self.search.connect("stop-search", self._stop_search)
        # Escape from anywhere, not only from the search field: the table keeps
        # focus after a click, and a window that only closes from one widget
        # reads as one that doesn't close. The field handles its own Escape
        # first (stop-search), so this runs only when it didn't.
        esc = Gtk.ShortcutController()
        esc.add_shortcut(Gtk.Shortcut.new(
            Gtk.ShortcutTrigger.parse_string("Escape"),
            Gtk.CallbackAction.new(lambda *_: self._stop_search(self.search) or True)))
        self.add_controller(esc)
        self.search.set_key_capture_widget(self)

        header = Adw.HeaderBar()
        # Close only: a floating settings window has nothing to minimise into,
        # and maximising it is what the window rule exists to prevent.
        header.set_decoration_layout(":close")
        header.pack_start(self.rig_drop)
        header.pack_start(self.cat_drop)
        header.set_title_widget(self.search)
        keyboard = Gtk.Button(icon_name="input-keyboard-symbolic", tooltip_text="Keyboard map")
        keyboard.connect("clicked", lambda *_: self.open_keyboard())
        header.pack_end(keyboard)
        rigs_btn = Gtk.Button(icon_name="folder-symbolic", tooltip_text="Rigs")
        rigs_btn.connect("clicked", lambda *_: RigsDialog(self).present(self))
        header.pack_end(rigs_btn)
        self.health_btn = Gtk.Button(icon_name="emblem-ok-symbolic", tooltip_text="Health")
        self.health_btn.connect("clicked", lambda *_: HealthDialog(self.report, self.report_error)
                                .present(self))
        header.pack_end(self.health_btn)
        self.report, self.report_error = None, ""

        self.notice_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)

        self.store = Gio.ListStore(item_type=RowItem)
        self.filter = Gtk.CustomFilter.new(self._visible)
        self.table = Gtk.ColumnView(show_row_separators=True, single_click_activate=False)
        filtered = Gtk.FilterListModel(model=self.store, filter=self.filter)
        self.filtered = filtered
        sorted_ = Gtk.SortListModel(model=filtered, sorter=self.table.get_sorter())
        self.table.set_model(Gtk.SingleSelection(model=sorted_))
        self.table.append_column(self._column("Modifiers", lambda r: r.mods))
        self.table.append_column(self._column("Key", lambda r: humanize.pretty_key(r.key)))
        self.table.append_column(self._column(
            "Does", lambda r: humanize.describe(model.bind_for(r, self._prefer())), expand=True))
        self.rigs_col = self._column("Rigs", lambda r: model.rigs_label(r, self.names))
        self.table.append_column(self.rigs_col)
        self.table.connect("activate", self._open)

        self.stack = Gtk.Stack()
        # The table as a card inset from the window's edges, with corners of its
        # own: run edge to edge, its rows and separators went under the
        # compositor's rounded corners and were cut off along the curve.
        scroll = Gtk.ScrolledWindow(child=self.table, vexpand=True,
                                    margin_start=12, margin_end=12, margin_bottom=12,
                                    overflow=Gtk.Overflow.HIDDEN, css_classes=["card"])
        self.stack.add_named(scroll, "table")
        self.stack.add_named(Adw.Spinner(), "loading")
        self.error_page = Adw.StatusPage(icon_name="dialog-error-symbolic",
                                         title="Couldn't read the binds")
        retry = Gtk.Button(label="Try again", halign=Gtk.Align.CENTER, css_classes=["pill"])
        retry.connect("clicked", lambda *_: self.reload())
        self.error_page.set_child(retry)
        self.stack.add_named(self.error_page, "error")
        # A fresh install: nothing is wrong, there is just nothing to show yet.
        add = Gtk.Button(label="Add a rig…", halign=Gtk.Align.CENTER,
                         css_classes=["pill", "suggested-action"])
        add.connect("clicked", lambda *_: self.add_rig())
        self.stack.add_named(Adw.StatusPage(
            icon_name="folder-new-symbolic", title="No rigs yet",
            description="A rig is a folder with a Hyprland config inside — "
                        "someone's dotfiles, or your own. Pick its folder to add it.",
            child=add), "norigs")
        self.stack.add_named(Adw.StatusPage(icon_name="edit-find-symbolic",
                                            title="No binds match"), "empty")
        filtered.connect("items-changed", lambda *_: self._show_table_or_empty())

        body = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        body.append(self.notice_box)
        body.append(self.stack)
        view = Adw.ToolbarView(content=body)
        view.add_top_bar(header)
        self.toasts = Adw.ToastOverlay(child=view)
        self.set_content(self.toasts)

        self.reload()

    # ── data ──────────────────────────────────────────────────────────────

    def reload(self):
        self.stack.set_visible_child_name("loading")
        commands.load(self._loaded)
        commands.run(["rigger", "doctor", "--json"], self._doctored)

    def _doctored(self, code, out, err):
        # doctor exits non-zero when it found something; that is a report, not a failure.
        try:
            self.report, self.report_error = json.loads(out), ""
        except json.JSONDecodeError:
            self.report, self.report_error = None, err.strip() or "rigger doctor produced no output"
        bad = registry.has_problems(self.report)
        self.health_btn.set_icon_name("dialog-warning-symbolic" if bad else "emblem-ok-symbolic")
        (self.health_btn.add_css_class if bad else self.health_btn.remove_css_class)("warning")

    def _loaded(self, rigs, active, error):
        if error:
            # StatusPage.description is markup; the error is a command's text.
            self.error_page.set_description(GLib.markup_escape_text(error))
            self.stack.set_visible_child_name("error")
            return
        self.rigs, self.active = rigs, active
        if not rigs:
            self.names = []
            self.rig_drop.set_model(Gtk.StringList.new([ALL_RIGS]))
            self.store.remove_all()
            self.stack.set_visible_child_name("norigs")
            if self.keyboard is not None:
                self.keyboard.refresh()
            return
        names = [r.name for r in rigs]
        if names != self.names:
            self.names = names
            keep = self._rig()
            self.rig_drop.set_model(Gtk.StringList.new([ALL_RIGS, *names]))
            self.rig_drop.set_selected(names.index(keep) + 1 if keep in names else 0)

        self.store.remove_all()
        for row in model.build_rows(rigs):
            self.store.append(RowItem(row))

        child = self.notice_box.get_first_child()
        while child:
            self.notice_box.remove(child)
            child = self.notice_box.get_first_child()
        for notice in model.notices(rigs):
            line = Gtk.Box(spacing=8, margin_start=12, margin_end=12, margin_top=6)
            line.append(Gtk.Label(label=notice.text, wrap=True, xalign=0, hexpand=True,
                                  css_classes=["warning"]))
            if notice.argv:
                undo = Gtk.Button(label=notice.label, valign=Gtk.Align.CENTER,
                                  css_classes=["flat"])
                undo.connect("clicked", lambda _b, argv=notice.argv: self.edit(argv))
                line.append(undo)
            self.notice_box.append(line)
        # An open map shows what the table shows, after an edit too.
        if self.keyboard is not None:
            self.keyboard.refresh()

        # Out of "loading" by hand: _show_table_or_empty only moves between
        # table and empty, so that a filter change can't hide an error page.
        self.stack.set_visible_child_name("table")
        self._refilter()

    # ── filters ───────────────────────────────────────────────────────────

    def _rig(self):
        item = self.rig_drop.get_selected_item()
        name = item.get_string() if item else ALL_RIGS
        return None if name == ALL_RIGS else name

    def _prefer(self):
        return self._rig() or self.active

    def _visible(self, item):
        cat = self.cat_drop.get_selected_item()
        return model.visible(item.row, self._rig(),
                             cat.get_string() if cat else "All", self.search.get_text())

    def _refilter(self, *_):
        self.rigs_col.set_visible(self._rig() is None)
        self.filter.changed(Gtk.FilterChange.DIFFERENT)
        self._show_table_or_empty()

    def _show_table_or_empty(self):
        if self.stack.get_visible_child_name() in ("table", "empty"):
            self.stack.set_visible_child_name("table" if self.filtered.get_n_items() else "empty")

    def _stop_search(self, entry):
        if entry.get_text():
            entry.set_text("")
        else:
            self.close()

    def add_rig(self):
        dialog = RigsDialog(self)
        dialog.present(self)
        dialog._pick_folder()

    # ── the keyboard map ──────────────────────────────────────────────────

    def open_keyboard(self):
        # One map, brought forward on a second click rather than stacked.
        if self.keyboard is None:
            self.keyboard = KeyboardWindow(self)
            self.keyboard.connect("close-request", self._keyboard_closed)
        self.keyboard.present()

    def _keyboard_closed(self, *_):
        self.keyboard = None
        return False

    # ── table ─────────────────────────────────────────────────────────────

    def _column(self, title, text_of, expand=False):
        factory = Gtk.SignalListItemFactory()
        factory.connect("setup", lambda _f, li: li.set_child(
            Gtk.Label(xalign=0, ellipsize=Pango.EllipsizeMode.END)))

        def bind(_f, li):
            row = li.get_item().row
            label = li.get_child()
            label.set_text(text_of(row))
            label.set_tooltip_text(model.bind_for(row, self._prefer())["dispatcher"])

        factory.connect("bind", bind)
        col = Gtk.ColumnViewColumn(title=title, factory=factory, expand=expand, resizable=True)
        col.set_sorter(Gtk.CustomSorter.new(
            lambda a, b, *_: (text_of(a.row) > text_of(b.row)) - (text_of(a.row) < text_of(b.row))))
        return col

    def _open(self, table, position):
        row = table.get_model().get_item(position).row
        target = self._rig() or self.active
        BindDialog(self, row, self.rigs, target).present(self)

    # ── edits ─────────────────────────────────────────────────────────────

    def toast(self, text):
        self.toasts.add_toast(Adw.Toast(title=text, use_markup=False, timeout=5))

    def edit(self, argv):
        self.toast("working…")
        commands.edit(argv, lambda ok, message: (self.toast(message), self.reload()))
