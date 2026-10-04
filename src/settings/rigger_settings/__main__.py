"""rigger settings — `python3 -m rigger_settings`, started by bin/rigger."""

import sys

import gi

gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")

from gi.repository import Adw  # noqa: E402

from .window import Window  # noqa: E402

APP_ID = "dev.rigger.Settings"


class App(Adw.Application):
    def __init__(self):
        super().__init__(application_id=APP_ID)

    def do_activate(self):
        win = self.props.active_window or Window(self)
        win.present()
        win.search.grab_focus()


def main():
    return App().run(sys.argv)


if __name__ == "__main__":
    sys.exit(main())
