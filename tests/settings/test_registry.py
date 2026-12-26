import unittest

from rigger_settings import registry as r


class Dirs(unittest.TestCase):
    def test_dirs(self):
        rig = {"links": ["kitty", "gtk-4.0"], "exclude": ["shell", "kitty"]}
        self.assertEqual(r.dirs(rig), [("gtk-4.0", True), ("kitty", False), ("shell", False)])
        self.assertEqual(r.dirs({"links": [], "exclude": []}), [])


class Added(unittest.TestCase):
    def test_an_ordinary_add(self):
        self.assertEqual(r.added('added the rig "work": ~/work\n  a step\n    more of it\n  another\n'),
                         ("Rig added", 'added the rig "work": ~/work\n\na step\nmore of it\n\nanother'))
        self.assertEqual(r.added(""), ("Rig added", ""))

    def test_the_running_config_taken_as_a_copy(self):
        said = ("copied your config to ~/x/my/hypr\n"
                "  from now on edit it there; ~/.config/hypr itself was not changed\n")
        self.assertEqual(r.added(said),
                         ("Your config is a rig now",
                          "copied your config to ~/x/my/hypr\n\nfrom now on edit it there; "
                          "~/.config/hypr itself was not changed"))

    def test_already_added(self):
        said = 'this is already the rig "my"; nothing was added'
        self.assertEqual(r.added(said), ("Already on the list", said))


class Commands(unittest.TestCase):
    def test_cmds(self):
        self.assertEqual(r.add_cmd("/x/rig"), ["rigger", "rigs", "add", "/x/rig"])
        self.assertEqual(r.rename_cmd("a", "b"), ["rigger", "rigs", "rename", "a", "b"])
        self.assertEqual(r.toggle_cmd("a", "kitty", True), ["rigger", "rigs", "include", "a", "kitty"])
        self.assertEqual(r.toggle_cmd("a", "kitty", False), ["rigger", "rigs", "exclude", "a", "kitty"])


class Health(unittest.TestCase):
    def test_has_problems(self):
        ok = {"problems": [], "hyprIsOurs": True, "lastError": None,
              "rigs": [{"warnings": []}], "stray": ["x.lua"]}
        self.assertFalse(r.has_problems(ok))
        for change in ({"problems": ["p"]}, {"hyprIsOurs": False}, {"norigs": True},
                       {"lastError": "boom"}, {"rigs": [{"warnings": ["w"]}]},
                       {"rigs": [{"warnings": [], "needs": [{"kind": "bin"}]}]}):
            with self.subTest(change=change):
                self.assertTrue(r.has_problems({**ok, **change}))
        self.assertTrue(r.has_problems(None))


class Art(unittest.TestCase):
    def test_parse_scan(self):
        text = "a\tlua\t/w/a.png\twork\t/l/a.svg\nb\tlua\t\t\t\n\n"
        self.assertEqual(r.parse_scan(text), {
            "a": {"wallpaper": "/w/a.png", "logo": "/l/a.svg"},
            "b": {"wallpaper": "", "logo": ""},
        })

    def test_art_cmd(self):
        self.assertEqual(r.art_cmd("a", "logo", "/x/l.png"), ["rigger", "rigs", "logo", "a", "/x/l.png"])
        self.assertEqual(r.art_cmd("a", "wallpaper", None), ["rigger", "rigs", "wallpaper", "a", "-"])

    def test_chosen(self):
        cfg = "/home/u/.config"
        self.assertTrue(r.chosen(cfg + "/rigger/rigs/a/logo.png", "a", "logo", cfg))
        self.assertFalse(r.chosen("/rigs/a/logo.svg", "a", "logo", cfg))
        self.assertFalse(r.chosen(cfg + "/rigger/rigs/b/logo.png", "a", "logo", cfg))
        self.assertFalse(r.chosen("", "a", "logo", cfg))


class Transition(unittest.TestCase):
    def setUp(self):
        import tempfile
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.cfg = self.tmp.name + "/config"

    def put(self, rig, text):
        path = r.transition_file(rig, self.cfg)
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")

    def test_names_are_the_files(self):
        from pathlib import Path
        folder = Path(self.tmp.name) / "src" / "switch" / "transitions"
        folder.mkdir(parents=True)
        for n in ("none", "zoom", "sweep", "snap", "Bad", "has space", "a.b"):
            (folder / f"{n}.qml").write_text("")
        (folder / "notes.txt").write_text("")
        self.assertEqual(r.transition_names(self.tmp.name), ["sweep", "snap", "none", "zoom"])
        self.assertEqual(r.transition_names(self.tmp.name + "/missing"), [])

    def test_the_real_repo_has_the_four(self):
        from rigger_settings import commands
        self.assertEqual(r.transition_names(commands._root())[:4],
                         ["sweep", "snap", "stages", "none"])

    def test_parse(self):
        self.assertEqual(r.parse_transition("snap\n"), "snap")
        self.assertEqual(r.parse_transition("\n# why\n\n  stages  \n# more\nnone\n"), "stages")
        self.assertEqual(r.parse_transition("# only a comment\n\n"), "")
        self.assertEqual(r.parse_transition(""), "")

    def test_files(self):
        self.assertEqual(str(r.transition_file(None, "/c")), "/c/rigger/transition")
        self.assertEqual(str(r.transition_file("a", "/c")), "/c/rigger/rigs/a/transition")
        for bad in ("", ".", "..", "a/b", "../x"):
            with self.subTest(rig=bad):
                self.assertIsNone(r.transition_file(bad, "/c"))

    def test_read(self):
        self.assertEqual(r.read_transition("a", self.cfg), "")      # no file
        self.put("a", "# mine\nsnap\n")
        self.assertEqual(r.read_transition("a", self.cfg), "snap")
        self.assertEqual(r.read_transition("b", self.cfg), "")      # another rig
        self.put(None, "none\n")
        self.assertEqual(r.read_transition(None, self.cfg), "none")
        self.assertEqual(r.read_transition("..", self.cfg), "")     # not a folder name
        self.put("c", "")
        self.assertEqual(r.read_transition("c", self.cfg), "")
        # A directory where the file should be reads as no choice, not as a crash.
        r.transition_file("d", self.cfg).mkdir(parents=True)
        self.assertEqual(r.read_transition("d", self.cfg), "")

    def test_cmd(self):
        self.assertEqual(r.transition_cmd("a", "snap"), ["rigger", "rigs", "transition", "a", "snap"])
        self.assertEqual(r.transition_cmd("a", None), ["rigger", "rigs", "transition", "a", "-"])
        self.assertEqual(r.transition_cmd(None, "none"), ["rigger", "rigs", "transition", "--global", "none"])
        self.assertEqual(r.transition_cmd(None, None), ["rigger", "rigs", "transition", "--global", "-"])

    def test_index(self):
        names = ["sweep", "snap", "stages", "none"]
        self.assertEqual(r.transition_index("", names), 0)
        self.assertEqual(r.transition_index("sweep", names), 1)
        self.assertEqual(r.transition_index("none", names), 4)
        self.assertEqual(r.transition_index("bogus", names), 0)

    def test_written_by_rigger_and_read_back(self):
        """The window's write command and its read agree, through the real bin."""
        import os, subprocess
        from rigger_settings import commands
        env = {**os.environ, "HOME": self.tmp.name, "XDG_CONFIG_HOME": self.cfg,
               "XDG_STATE_HOME": self.tmp.name + "/state"}
        os.makedirs(self.cfg + "/rigger", exist_ok=True)
        rig = self.tmp.name + "/rig"
        os.makedirs(rig + "/hypr")
        open(rig + "/hypr/hyprland.lua", "w").close()
        with open(self.cfg + "/rigger/rigs.conf", "w") as f:
            f.write(f"a = {rig}\n")

        def run(cmd):
            return subprocess.run([str(commands.BIN / cmd[0]), *cmd[1:]], env=env,
                                  capture_output=True, text=True)
        self.assertEqual(run(r.transition_cmd("a", "snap")).returncode, 0)
        self.assertEqual(r.read_transition("a", self.cfg), "snap")
        self.assertEqual(run(r.transition_cmd(None, "none")).returncode, 0)
        self.assertEqual(r.read_transition(None, self.cfg), "none")
        self.assertEqual(run(r.transition_cmd("a", None)).returncode, 0)
        self.assertEqual(r.read_transition("a", self.cfg), "")


class SwitchButton(unittest.TestCase):
    def test_switch_goes_through_the_switcher(self):
        # rigs_dialog imports Gtk, so it can't load without a display; read the
        # source instead, and fail if _switch stops opening the switcher.
        import pathlib
        src = (pathlib.Path(__file__).resolve().parents[2]
               / "src/settings/rigger_settings/rigs_dialog.py").read_text()
        body = src.split("def _switch(self, name):")[1].split("\n    def ")[0]
        self.assertIn('commands.detach(["rigger", "menu", name])', body)
        self.assertNotIn('"switch"', body)
