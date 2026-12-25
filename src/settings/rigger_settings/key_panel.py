"""One key: its combo, what each rig does with it, and what can be changed.

The keyboard map shows it beside the keys, the table's dialog shows it alone.
Which rigs share a line and what a button runs is decided in model.py.
"""

from gi.repository import Gtk, Pango

from . import humanize, model

_LABELS = {"move": "Move", "change_key": "Change key", "remove": "Remove",
           "undo": "Put it back", "restore": "Put it back"}
_STYLES = {"remove": "destructive-action"}


def pick_title(offer, row, line):
    """What is being moved, for whoever now has to choose the new key."""
    if offer.kind == "change_key":
        return f"{row.action}, in every rig"
    return f"{humanize.describe(line.bind)} in {offer.rig}"


def _label(text, *css, lines=0, **kw):
    # Gtk.Label takes its text literally unless told otherwise, and it must
    # stay so: names and commands come out of a rig.
    label = Gtk.Label(label=text, xalign=0, wrap=True, css_classes=list(css),
                      wrap_mode=Pango.WrapMode.WORD_CHAR,
                      # A long command must not ask for a panel as wide as itself.
                      max_width_chars=24, **kw)
    if lines:
        label.set_lines(lines)
        label.set_ellipsize(Pango.EllipsizeMode.END)
        label.set_tooltip_text(text)
    return label


class KeyPanel(Gtk.Box):
    def __init__(self, on_run, on_pick):
        """on_run(argv) for an edit that is complete, on_pick(offer, row, line)
        for one that still needs a key."""
        super().__init__(orientation=Gtk.Orientation.VERTICAL, spacing=8,
                         css_classes=["kp"])
        self.on_run, self.on_pick = on_run, on_pick
        self.wide = False
        self._lines = []
        self.first_button = None
        self._font = ""

    def set_font(self, px):
        if self._font:
            self.remove_css_class(self._font)
        self._font = f"kp-f{px}"
        self.add_css_class(self._font)
        self.set_spacing(round(px * 0.6))

    def set_wide(self, wide):
        """Wide: a line's buttons sit beside its text instead of under it."""
        self.wide = wide
        for box in self._lines:
            box.set_orientation(Gtk.Orientation.HORIZONTAL if wide
                                else Gtk.Orientation.VERTICAL)

    def _clear(self):
        self._lines = []
        self.first_button = None
        while self.get_first_child():
            self.remove(self.get_first_child())

    def hint(self):
        self._clear()
        self.append(_label("Click a key to see what it does, or hover for a quick look.",
                           "dim-label"))

    def free(self, keys):
        self._clear()
        self.append(_label(keys, "kp-combo"))
        self.append(_label("Free", "dim-label"))

    def moving(self, what, on_cancel):
        self._clear()
        self.append(_label("Press the new key on the map", "kp-combo"))
        self.append(_label(what, "dim-label", lines=4))
        cancel = Gtk.Button(label="Cancel", halign=Gtk.Align.START)
        cancel.connect("clicked", lambda *_: on_cancel())
        self.append(cancel)

    def show_row(self, row, rigs, target):
        self._clear()
        self.append(_label(row.keys, "kp-combo"))
        names = [r.name for r in rigs]
        for i, line in enumerate(model.rig_lines(row, names)):
            if i:
                self.append(Gtk.Separator())
            self.append(self._line(row, names, line,
                                   model.line_offers(row, rigs, line, target)))
        self.set_wide(self.wide)

    def _line(self, row, names, line, offers):
        text = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2, hexpand=True,
                       valign=Gtk.Align.CENTER)
        if line.bind:
            text.append(_label(humanize.describe(line.bind), "heading", lines=2))
        else:
            text.append(_label("Not bound", "heading"))
        text.append(_label(model.where_label(line.rigs, names), "kp-small"))
        if line.bind:
            # Selectable, to copy a command out.
            text.append(_label(line.bind["dispatcher"], "dim-label", "kp-small", lines=2,
                               selectable=True))

        side = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6,
                       valign=Gtk.Align.CENTER)
        if offers.note:
            side.append(_label(offers.note, "dim-label", "kp-small"))
        if offers.change_in:
            side.append(_label(f"Change in {offers.change_in}:", "dim-label", "kp-small"))
        buttons = Gtk.Box(spacing=8, homogeneous=True)
        for offer in offers.offers:
            button = Gtk.Button(label=_LABELS[offer.kind], tooltip_text=offer.tip or None,
                                css_classes=[_STYLES.get(offer.kind, "suggested-action")])
            button.offer = offer
            self.first_button = self.first_button or button
            button.connect("clicked", self._clicked, row, line)
            if offer.kind == "undo":
                side.append(buttons)
                side.append(_label(offer.tip, "dim-label", "kp-small"))
                side.append(button)
                continue
            buttons.append(button)
        if buttons.get_parent() is None and buttons.get_first_child():
            side.append(buttons)

        box = Gtk.Box(spacing=10)
        box.append(text)
        if side.get_first_child():
            box.append(side)
        self._lines.append(box)
        return box

    def _clicked(self, button, row, line):
        offer = button.offer
        if offer.to_argv:
            self.on_pick(offer, row, line)
        else:
            self.on_run(offer.argv)
