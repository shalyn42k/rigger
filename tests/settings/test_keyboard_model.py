import unittest

from rigger_settings import model as m


def b(keys, dispatcher, owner="a", source="rig", action=None):
    return {"keys": keys, "dispatcher": dispatcher, "owner": owner,
            "source": source, "action": action}


A = m.Rig("a", [b("SUPER + Q", "window.close()"), b("SUPER + J", "exec_cmd(x)"),
                b("SUPER + K", "exec_cmd(k)"), b("SUPER + SHIFT + Q", "exec_cmd(q)")], [])
B = m.Rig("b", [b("SUPER + Q", "window.close()", owner="b"),
                b("SUPER + J", "exec_cmd(y)", owner="b")], [])
BY = m.index(m.build_rows([A, B]))


class Keyboard(unittest.TestCase):
    def test_combo_order(self):
        self.assertEqual(m.combo({"SHIFT", "SUPER"}, "X"), "SUPER + SHIFT + X")
        self.assertEqual(m.combo(set(), "Print"), "Print")

    def test_layout_uses_dump_names(self):
        names = {k for row in m.LAYOUT for k, _ in row}
        for k in ("TAB", "RETURN", "grave", "space", "Escape", "Print", "Left", "F12"):
            self.assertIn(k, names)

    def test_key_state_all_rigs(self):
        self.assertEqual(m.key_state(BY, "SUPER + Q", None)[0], "taken")
        self.assertEqual(m.key_state(BY, "SUPER + J", None)[0], "differs")
        self.assertEqual(m.key_state(BY, "SUPER + K", None)[0], "differs")
        self.assertEqual(m.key_state(BY, "SUPER + Z", None), ("free", None))

    def test_key_state_per_rig(self):
        self.assertEqual(m.key_state(BY, "SUPER + K", "b"), ("free", None))
        self.assertEqual(m.key_state(BY, "SUPER + K", "a")[0], "taken")

    def test_density(self):
        self.assertEqual(m.density(BY, "Q", None), 2)
        self.assertEqual(m.density(BY, "Q", "b"), 1)
        self.assertEqual(m.density(BY, "Z", None), 0)

    def test_pick_own_key_is_same(self):
        self.assertEqual(m.pick_outcome(BY, "SUPER + K", "a", "SUPER + K")[0], "same")
        self.assertEqual(m.pick_outcome(BY, "SUPER + Z", "a", "SUPER + K")[0], "free")
        self.assertEqual(m.pick_outcome(BY, "SUPER + Q", "a", "SUPER + K")[0], "taken")


class Commands(unittest.TestCase):
    def test_move_names_the_rigs_own_combo(self):
        moved = m.Rig("a", [b("SUPER + P", "exec_cmd(x)")],
                      [{"from": "SUPER + J", "to": "SUPER + P", "drop": False, "applied": True}])
        row = m.build_rows([moved])[0]
        self.assertEqual(m.move_cmd(moved, row, "SUPER + O"),
                         ["kbm", "remap", "a", "SUPER + J", "SUPER + O"])

    def test_set_and_apply_cmd(self):
        self.assertEqual(m.set_cmd("launcher", "SUPER + L"), ["kbm", "set", "launcher", "SUPER + L"])

    def test_apply_cmd(self):
        self.assertEqual(m.apply_cmd(["kbm", "set", "launcher", "SUPER + L"]), ["kbm", "apply"])
        self.assertEqual(m.apply_cmd(["kbm", "remap", "a", "X", "-"]), ["kbm", "reload"])
        self.assertEqual(m.apply_cmd(["kbm", "unremap", "a", "X"]), ["kbm", "reload"])
