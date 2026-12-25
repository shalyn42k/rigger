"""The table's dialog: one key's panel, on its own."""

from gi.repository import Adw, Gtk

from . import keyboard
from .key_panel import KeyPanel, pick_title


class BindDialog(Adw.Dialog):
    def __init__(self, win, row, rigs, target):
        super().__init__(title=row.keys, content_width=600)
        self.win = win
        keyboard.load_css()

        self.panel = KeyPanel(on_run=self._run, on_pick=self._pick)
        self.panel.wide = True
        self.panel.show_row(row, rigs, target)
        # The header above is room enough at the top.
        for side in ("bottom", "start", "end"):
            getattr(self.panel, f"set_margin_{side}")(16)
        scroll = Gtk.ScrolledWindow(child=self.panel, hscrollbar_policy=Gtk.PolicyType.NEVER,
                                    overlay_scrolling=False,
                                    propagate_natural_height=True)

        # The panel names the combo itself; the header only closes.
        view = Adw.ToolbarView(content=scroll)
        view.add_top_bar(Adw.HeaderBar(show_title=False))
        self.set_child(view)
        # Else the focus lands on the command, and it opens selected.
        if self.panel.first_button:
            self.set_focus(self.panel.first_button)

    def _pick(self, offer, row, line):
        self.close()
        pick = keyboard.Pick(pick_title(offer, row, line), row.keys, offer.rig,
                             lambda to: self.win.edit(offer.to_argv(to)))
        keyboard.KeyboardWindow(self.win, pick).present()

    def _run(self, argv):
        self.close()
        self.win.edit(argv)
