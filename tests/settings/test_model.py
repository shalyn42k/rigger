import json
import unittest

from rigger_settings import model as m


def b(keys, dispatcher, owner="a", source="rig", action=None):
    return {"keys": keys, "dispatcher": dispatcher, "owner": owner,
            "source": source, "action": action}


def rig(name, binds, remaps=(), partial="", remap_error=""):
    return m.Rig(name, list(binds), list(remaps), remap_error, partial)


A = rig("a", [b("SUPER + Q", "window.close()"),
              b("SUPER + J", "exec_cmd(x)"),
              b("SUPER + K", "exec_cmd(only-a)")])
B = rig("b", [b("SUPER + Q", "window.close()", owner="b"),
              b("SUPER + J", "exec_cmd(y)", owner="b")])


class Rows(unittest.TestCase):
    def test_marks(self):
        rows = {r.keys: r for r in m.build_rows([A, B])}
        self.assertEqual(rows["SUPER + Q"].mark, "same")
        self.assertEqual(rows["SUPER + J"].mark, "differs")
        self.assertEqual(rows["SUPER + K"].mark, "only")
        self.assertEqual([r.keys for r in m.build_rows([A, B])],
                         ["SUPER + J", "SUPER + K", "SUPER + Q"])

    def test_labels(self):
        rows = {r.keys: r for r in m.build_rows([A, B])}
        self.assertEqual(m.rigs_label(rows["SUPER + Q"], ["a", "b"]), "both")
        self.assertEqual(m.rigs_label(rows["SUPER + J"], ["a", "b"]), "differs ≠")
        self.assertEqual(m.rigs_label(rows["SUPER + K"], ["a", "b"]), "a")

    def test_contract_action(self):
        c = rig("a", [b("SHIFT + TAB", "exec_cmd(rigdo launcher)", owner="shared",
                        source="contract", action="launcher")])
        self.assertEqual(m.build_rows([c])[0].action, "launcher")


class Filters(unittest.TestCase):
    def setUp(self):
        self.rows = {r.keys: r for r in m.build_rows([A, B])}

    def test_filter_by_rig(self):
        self.assertTrue(m.visible(self.rows["SUPER + K"], "a", "All", ""))
        self.assertFalse(m.visible(self.rows["SUPER + K"], "b", "All", ""))

    def test_filter_by_category(self):
        self.assertTrue(m.visible(self.rows["SUPER + Q"], None, "Windows", ""))
        self.assertFalse(m.visible(self.rows["SUPER + J"], None, "Windows", ""))

    def test_search_matches_words_and_raw(self):
        self.assertTrue(m.visible(self.rows["SUPER + Q"], None, "All", "close"))
        self.assertTrue(m.visible(self.rows["SUPER + K"], None, "All", "only-a"))
        self.assertTrue(m.visible(self.rows["SUPER + K"], None, "All", "super + k"))
        self.assertFalse(m.visible(self.rows["SUPER + K"], None, "All", "nothing"))

    def test_search_combo_without_spaces(self):
        # People type combos the way they press them: "super+k", "Super + K".
        self.assertTrue(m.visible(self.rows["SUPER + K"], None, "All", "super+k"))
        self.assertTrue(m.visible(self.rows["SUPER + K"], None, "All", "Super +K"))

    def test_search_only_looks_at_the_filtered_rig(self):
        self.assertFalse(m.visible(self.rows["SUPER + J"], "b", "All", "exec_cmd(x)"))


class Edits(unittest.TestCase):
    def test_editable_in(self):
        rows = {r.keys: r for r in m.build_rows([A, B])}
        self.assertTrue(m.editable_in(rows["SUPER + K"], "a"))
        self.assertFalse(m.editable_in(rows["SUPER + K"], "b"))
        shared = rig("a", [b("SHIFT + TAB", "exec_cmd(z)", owner="shared", source="contract",
                             action="launcher")])
        self.assertFalse(m.editable_in(m.build_rows([shared])[0], "a"))

    def test_machine_binds_are_not_editable(self):
        r = rig("a", [b("SUPER + U", "exec_cmd(x)", owner="machine")])
        self.assertFalse(m.editable_in(m.build_rows([r])[0], "a"))

    def test_machine_rigdo_offers_no_contract_change(self):
        r = rig("a", [b("code:191", "exec_cmd(rigdo lock)", owner="machine",
                        source="contract", action="lock")])
        self.assertIsNone(m.build_rows([r])[0].action)

    def test_submap_bind_does_not_hide_the_global_one(self):
        inside = dict(b("SUPER + Q", "exec_cmd(in-submap)", owner="machine"), submap="gaming")
        r = rig("a", [b("SUPER + Q", "window.close()"), inside])
        row = m.build_rows([r])[0]
        self.assertEqual(row.per["a"]["dispatcher"], "window.close()")
        alone = m.build_rows([rig("a", [inside])])[0]
        self.assertEqual(alone.per["a"]["dispatcher"], "exec_cmd(in-submap)")

    def test_remove_names_the_rigs_own_combo(self):
        moved = rig("a", [b("SUPER + P", "exec_cmd(x)")],
                    remaps=[{"from": "SUPER + J", "to": "SUPER + P", "drop": False, "applied": True}])
        row = m.build_rows([moved])[0]
        self.assertEqual(m.remove_cmd(moved, row), ["kbm", "remap", "a", "SUPER + J", "-"])
        self.assertEqual(m.undo_cmd(moved, row), ["kbm", "unremap", "a", "SUPER + J"])

    def test_unmoved_key(self):
        row = {r.keys: r for r in m.build_rows([A])}["SUPER + K"]
        self.assertEqual(m.remove_cmd(A, row), ["kbm", "remap", "a", "SUPER + K", "-"])
        self.assertIsNone(m.undo_cmd(A, row))

    def test_unapplied_rule_claims_nothing(self):
        r = rig("a", [b("SUPER + P", "exec_cmd(x)")],
                remaps=[{"from": "SUPER + Z", "to": "SUPER + P", "drop": False, "applied": False}])
        self.assertIsNone(m.remap_for(r, "SUPER + P"))


class Dumps(unittest.TestCase):
    def test_parse_dump(self):
        r = m.parse_dump(json.dumps({"rig": "a", "binds": [], "remaps": [],
                                     "remapError": None, "partial": None}))
        self.assertEqual((r.name, r.partial, r.remap_error), ("a", "", ""))

    def test_parse_dump_refuses_non_json(self):
        with self.assertRaises(ValueError):
            m.parse_dump("lua: boom")
        with self.assertRaises(ValueError):
            m.parse_dump("[]")


class Notices(unittest.TestCase):
    def test_partial_rig_reports_load_error_not_orphans(self):
        r = rig("a", [], remaps=[{"from": "X", "to": "Y", "drop": False, "applied": False}],
                partial="boom")
        out = m.notices([r])
        self.assertEqual(len(out), 1)
        self.assertIn("failed to load", out[0].text)
        self.assertIsNone(out[0].argv)

    def test_orphan_and_drop_and_broken_table(self):
        r = rig("a", [], remaps=[{"from": "X", "to": "Y", "drop": False, "applied": False},
                                 {"from": "Z", "to": None, "drop": True, "applied": True}])
        out = {n.text: n for n in m.notices([r])}
        orphan = next(n for t, n in out.items() if "X" in t and "no longer" in t)
        self.assertEqual(orphan.argv, ["kbm", "unremap", "a", "X"])
        dropped = next(n for t, n in out.items() if "Z" in t and "removed" in t)
        self.assertEqual((dropped.label, dropped.argv), ("Put it back", ["kbm", "unremap", "a", "Z"]))
        self.assertIn("broken", m.notices([rig("a", [], remap_error="line 3")])[0].text)


class Dropped(unittest.TestCase):
    def test_dropped_in(self):
        r = rig("a", [], remaps=[{"from": "SUPER + Q", "to": None, "drop": True, "applied": True}])
        self.assertEqual(m.dropped_in(r, "SUPER + Q")["from"], "SUPER + Q")
        self.assertIsNone(m.dropped_in(r, "SUPER + W"))
        self.assertIsNone(m.dropped_in(rig("a", []), "SUPER + Q"))
