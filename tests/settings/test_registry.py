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
                       {"lastError": "boom"}, {"rigs": [{"warnings": ["w"]}]}):
            with self.subTest(change=change):
                self.assertTrue(r.has_problems({**ok, **change}))
        self.assertTrue(r.has_problems(None))
