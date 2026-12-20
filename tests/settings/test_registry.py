import unittest

from rigger_settings import registry as r


class Dirs(unittest.TestCase):
    def test_dirs(self):
        rig = {"links": ["kitty", "gtk-4.0"], "exclude": ["shell", "kitty"]}
        self.assertEqual(r.dirs(rig), [("gtk-4.0", True), ("kitty", False), ("shell", False)])
        self.assertEqual(r.dirs({"links": [], "exclude": []}), [])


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
