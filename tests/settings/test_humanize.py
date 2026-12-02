import unittest
from pathlib import Path

from rigger_settings import humanize as h


def bind(dispatcher, keys="SUPER + Q", action=None, source="rig"):
    return {"keys": keys, "dispatcher": dispatcher, "action": action,
            "source": source, "owner": "x"}


class Describe(unittest.TestCase):
    def test_directions(self):
        self.assertEqual(h.describe(bind("focus({direction=left})")), "Focus window left")
        self.assertEqual(h.describe(bind("window.move({direction=l})")), "Move window left")
        self.assertEqual(h.describe(bind("window.move({direction=d})")), "Move window down")

    def test_workspaces(self):
        self.assertEqual(h.describe(bind("focus({workspace=3})")), "Go to workspace 3")
        self.assertEqual(h.describe(bind("focus({workspace=+1})")), "Next workspace")
        self.assertEqual(h.describe(bind("focus({workspace=-1})")), "Previous workspace")
        self.assertEqual(h.describe(bind("window.move({workspace=4})")), "Move window to workspace 4")
        self.assertEqual(h.describe(bind("workspace.toggle_special(music)")),
                         "Toggle special workspace music")

    def test_window_verbs(self):
        self.assertEqual(h.describe(bind("window.close()")), "Close window")
        self.assertEqual(h.describe(bind("window.float()")), "Toggle floating")
        self.assertEqual(h.describe(bind("window.fullscreen({mode=maximized})")), "Maximize window")
        self.assertEqual(h.describe(bind("window.fullscreen({mode=fullscreen})")), "Toggle fullscreen")
        self.assertEqual(h.describe(bind("window.resize({relative=true, x=50, y=0})")), "Resize window")
        self.assertEqual(h.describe(bind("window.drag()")), "Drag window")

    def test_exec_cuts_paths(self):
        self.assertEqual(
            h.describe(bind("exec_cmd(/home/u/dots/hypr/scripts/specialcycle.sh next)")),
            "Run: specialcycle.sh next")
        self.assertEqual(h.describe(bind("exec_cmd(caelestia record -s)")),
                         "Run: caelestia record -s")

    def test_rigger_quoted_paths_read_plainly(self):
        # rigger's own binds shell-quote the path; the quotes aren't the point.
        self.assertEqual(
            h.describe(bind("exec_cmd('/home/u/.config/hypr-shared/bin/rigger' menu)")),
            "Run: rigger menu")
        # A quoted argument with a space in it is the command as written.
        self.assertEqual(h.describe(bind("exec_cmd(sh -c 'a b')")), "Run: sh -c 'a b'")

    def test_named_action_wins(self):
        b = bind("exec_cmd(/x/rigdo launcher)", action="launcher", source="contract")
        self.assertEqual(h.describe(b), "Launcher")

    def test_unknown_is_shown_as_written(self):
        self.assertEqual(h.describe(bind("something.new({a=1})")), "something.new({a=1})")

    def test_every_real_dispatcher_reads_as_words(self):
        path = Path(__file__).with_name("dispatchers.txt")
        for line in path.read_text().splitlines():
            if not line.strip():
                continue
            with self.subTest(line=line):
                self.assertNotEqual(h.describe(bind(line)), line)


class Combo(unittest.TestCase):
    def test_split(self):
        self.assertEqual(h.split_combo("SUPER + SHIFT + Left"), ("SUPER + SHIFT", "Left"))
        self.assertEqual(h.split_combo("Print"), ("", "Print"))

    def test_pretty_key(self):
        self.assertEqual(h.pretty_key("mouse:272"), "Left click")
        self.assertEqual(h.pretty_key("grave"), "`")
        self.assertEqual(h.pretty_key("Q"), "Q")


class Category(unittest.TestCase):
    def test_categories(self):
        self.assertEqual(h.category(bind("window.close()")), "Windows")
        self.assertEqual(h.category(bind("focus({direction=up})")), "Focus")
        self.assertEqual(h.category(bind("focus({workspace=2})")), "Workspaces")
        self.assertEqual(h.category(bind("window.move({workspace=2})")), "Workspaces")
        self.assertEqual(h.category(bind("exec_cmd(kitty)")), "Apps & scripts")
        self.assertEqual(h.category(bind("window.drag()", keys="SUPER + mouse:272")), "Mouse")
        self.assertEqual(h.category(bind("weird()")), "Other")
