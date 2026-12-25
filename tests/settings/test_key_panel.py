"""What the key panel says and does, and how the keyboard map shares its room."""

import unittest

from rigger_settings import model as m


def b(keys, dispatcher, owner="a", source="rig", action=None):
    return {"keys": keys, "dispatcher": dispatcher, "owner": owner,
            "source": source, "action": action}


def rig(name, binds, remaps=()):
    return m.Rig(name, list(binds), list(remaps))


def state(rigs, keys, rig_filter=None, active="a"):
    """The panel's lines and what each offers: what KeyPanel draws."""
    by_keys = m.index(m.build_rows(rigs))
    lines = m.panel_lines(by_keys, rigs, keys, rig_filter)
    if lines is None:
        return None
    row = by_keys[keys]
    return [(line, m.line_offers(row, rigs, line, rig_filter or active)) for line in lines]


def argvs(offers, to="SUPER + O"):
    return [(o.kind, o.rig, o.to_argv(to) if o.to_argv else o.argv) for o in offers.offers]


K = "SUPER + K"


class Lines(unittest.TestCase):
    def test_rigs_that_do_the_same_share_a_line(self):
        rigs = [rig("a", [b(K, "x")]), rig("b", [b(K, "y", owner="b")]),
                rig("c", [b(K, "x", owner="c")])]
        lines = m.rig_lines(m.build_rows(rigs)[0], ["a", "b", "c"])
        self.assertEqual([x.rigs for x in lines], [["a", "c"], ["b"]])
        self.assertEqual([x.bind["dispatcher"] for x in lines], ["x", "y"])

    def test_rigs_without_the_key_share_a_line(self):
        rigs = [rig("a", []), rig("b", [b(K, "y", owner="b")]), rig("c", [])]
        lines = m.rig_lines(m.build_rows(rigs)[0], ["a", "b", "c"])
        self.assertEqual([(x.rigs, x.bind is None) for x in lines],
                         [(["a", "c"], True), (["b"], False)])

    def test_a_machine_bind_is_not_the_rigs_own(self):
        rigs = [rig("a", [b(K, "x", owner="machine")]), rig("b", [b(K, "x", owner="b")])]
        self.assertEqual(len(m.rig_lines(m.build_rows(rigs)[0], ["a", "b"])), 2)

    def test_functions_are_never_called_the_same(self):
        # The dump says only "function": two of them may do different things.
        rigs = [rig("a", [b(K, "function")]), rig("b", [b(K, "function", owner="b")])]
        self.assertEqual([x.rigs for x in m.rig_lines(m.build_rows(rigs)[0], ["a", "b"])],
                         [["a"], ["b"]])
        shared = [rig(n, [b(K, "function", owner="shared", source="contract", action="menu")])
                  for n in "ab"]
        self.assertEqual(len(m.rig_lines(m.build_rows(shared)[0], ["a", "b"])), 1)

    def test_where(self):
        self.assertEqual(m.where_label(["a", "b"], ["a", "b"]), "in both rigs")
        self.assertEqual(m.where_label(["a", "b", "c"], ["a", "b", "c"]), "in every rig")
        self.assertEqual(m.where_label(["a", "c"], ["a", "b", "c"]), "in a, c")
        self.assertEqual(m.where_label(["b"], ["a", "b"]), "in b")
        self.assertEqual(m.where_label(["a"], ["a"]), "in a")


class Offers(unittest.TestCase):
    def test_one_rig(self):
        rigs = [rig("a", [b(K, "x")]), rig("b", [b(K, "y", owner="b")])]
        (_, first), (_, second) = state(rigs, K)
        self.assertEqual(argvs(first), [("move", "a", ["kbm", "remap", "a", K, "SUPER + O"]),
                                        ("remove", "a", ["kbm", "remap", "a", K, "-"])])
        self.assertEqual(argvs(second)[1], ("remove", "b", ["kbm", "remap", "b", K, "-"]))
        self.assertEqual((first.change_in, second.change_in), ("", ""))

    def test_a_shared_line_acts_on_the_target_and_says_so(self):
        rigs = [rig("a", [b(K, "x")]), rig("b", [b(K, "x", owner="b")])]
        ((line, offers),) = state(rigs, K, active="b")
        self.assertEqual(line.rigs, ["a", "b"])
        self.assertEqual(offers.change_in, "b")
        self.assertEqual(argvs(offers), [("move", "b", ["kbm", "remap", "b", K, "SUPER + O"]),
                                         ("remove", "b", ["kbm", "remap", "b", K, "-"])])

    def test_a_line_without_the_target_acts_on_its_first_rig(self):
        rigs = [rig("a", [b(K, "y")]), rig("b", [b(K, "x", owner="b")]),
                rig("c", [b(K, "x", owner="c")])]
        _, (line, offers) = state(rigs, K, active="a")
        self.assertEqual((line.rigs, offers.change_in, offers.offers[0].rig), (["b", "c"], "b", "b"))

    def test_a_moved_key_names_the_rigs_own_combo_and_can_go_back(self):
        moved = rig("a", [b("SUPER + P", "x")],
                    [{"from": "SUPER + J", "to": "SUPER + P", "drop": False, "applied": True}])
        ((_, offers),) = state([moved], "SUPER + P")
        self.assertEqual(argvs(offers), [
            ("move", "a", ["kbm", "remap", "a", "SUPER + J", "SUPER + O"]),
            ("remove", "a", ["kbm", "remap", "a", "SUPER + J", "-"]),
            ("undo", "a", ["kbm", "unremap", "a", "SUPER + J"])])
        self.assertEqual(offers.offers[2].tip, "Moved here from SUPER + J")

    def test_a_shared_action_changes_its_key_for_every_rig(self):
        bind = b(K, "exec_cmd(rigdo lock)", owner="shared", source="contract", action="lock")
        ((_, offers),) = state([rig("a", [bind]), rig("b", [bind])], K)
        self.assertEqual(argvs(offers), [("change_key", None, ["kbm", "set", "lock", "SUPER + O"])])
        self.assertEqual(offers.note, "“lock” is shared by every rig")
        self.assertEqual(offers.change_in, "")

    def test_a_removed_key_can_be_put_back(self):
        a = rig("a", [], [{"from": K, "to": None, "drop": True, "applied": True}])
        rigs = [a, rig("b", [b(K, "x", owner="b")])]
        (line, offers), _ = state(rigs, K)
        self.assertIsNone(line.bind)
        self.assertEqual(argvs(offers), [("restore", "a", ["kbm", "unremap", "a", K])])

    def test_a_machine_bind_offers_only_a_note(self):
        ((_, offers),) = state([rig("a", [b(K, "x", owner="machine")])], K)
        self.assertEqual(offers.offers, [])
        self.assertIn("hypr-local", offers.note)

    def test_a_line_of_rigs_without_the_key_offers_nothing(self):
        rigs = [rig("a", []), rig("b", [b(K, "x", owner="b")])]
        (line, offers), _ = state(rigs, K)
        self.assertEqual((line.bind, offers.offers, offers.note), (None, [], ""))


class AfterAnEdit(unittest.TestCase):
    """The panel is rebuilt from the same combo; nothing of the old state stays."""

    def test_the_combo_is_gone(self):
        self.assertIsNone(state([rig("a", [])], K))

    def test_the_combo_is_free_in_the_filtered_rig(self):
        rigs = [rig("a", [b(K, "x")]), rig("b", [])]
        self.assertIsNone(state(rigs, K, rig_filter="b"))

    def test_a_key_removed_in_the_filtered_rig_stays_with_its_way_back(self):
        a = rig("a", [b(K, "x")])
        dropped = rig("b", [], [{"from": K, "to": None, "drop": True, "applied": True}])
        _, (_, offers) = state([a, dropped], K, rig_filter="b")
        self.assertEqual(offers.offers[0].kind, "restore")

    def test_find_offer_loses_a_bind_that_took_the_keys_place(self):
        def offer(rigs, does, kind="move", name="a"):
            return m.find_offer(m.index(m.build_rows(rigs)), rigs, K, name, kind, "a", does)

        was = [rig("a", [b(K, "x")])]
        does = state(was, K)[0][1].offers[0].does
        self.assertIsNotNone(offer(was, does))
        self.assertIsNone(offer([rig("a", [b(K, "y")])], does))
        # Two functions read alike; where the bind came from tells them apart.
        was = [rig("a", [b(K, "function")])]
        does = state(was, K)[0][1].offers[0].does
        self.assertIsNotNone(offer(was, does))
        moved = [{"from": "SUPER + P", "to": K, "applied": True}]
        self.assertIsNone(offer([rig("a", [b(K, "function")], moved)], does))
        # A shared key: the other action must not be the one that changes.
        def shared(action):
            return [rig("a", [b(K, "z", owner="shared", source="contract", action=action)])]
        does = state(shared("menu"), K)[0][1].offers[0].does
        self.assertIsNotNone(offer(shared("menu"), does, "change_key", None))
        self.assertIsNone(offer(shared("lock"), does, "change_key", None))

    def test_find_offer_loses_a_moved_key_and_a_renamed_rig(self):
        def find(rigs, name="a"):
            return m.find_offer(m.index(m.build_rows(rigs)), rigs, K, name, "move", "a",
                                ("x", K))

        self.assertEqual(find([rig("a", [b(K, "x")])]).to_argv("SUPER + O"),
                         ["kbm", "remap", "a", K, "SUPER + O"])
        self.assertIsNone(find([rig("a", [b("SUPER + O", "x")])]))
        self.assertIsNone(find([rig("renamed", [b(K, "x", owner="renamed")])]))


class Room(unittest.TestCase):
    def test_the_unit_fits_both_ways_within_bounds(self):
        self.assertEqual(m.key_unit(15 * 50, 1000), 50)
        self.assertEqual(m.key_unit(2000, m.KEY_ROWS * 40), 40)
        self.assertEqual(m.key_unit(100, 100), m.UNIT_MIN)
        self.assertEqual(m.key_unit(5000, 5000), m.UNIT_MAX)

    def test_a_narrow_window_puts_the_panel_below(self):
        self.assertTrue(m.narrow(480))
        self.assertFalse(m.narrow(960))
        edge = next(w for w in range(480, 2000) if not m.narrow(w))
        side = edge - m.panel_width(edge) - 3 * m.margin(edge)
        self.assertGreaterEqual(side / m.KEYS_WIDE, m.UNIT_BESIDE)
        self.assertTrue(m.arrange(480, 400)[0])

    def test_the_panel_goes_where_the_keys_are_larger(self):
        # Heights are the body's: the window less its header.
        for size, below in (((960, 1030), True), ((700, 850), True), ((1050, 370), False),
                            ((2560, 1000), False), ((1920, 1030), False), ((2560, 1390), False)):
            self.assertEqual(m.arrange(*size)[0], below, size)
        below, u = m.arrange(960, 1030)
        self.assertGreater(u, 55)

    def test_below_the_panel_keeps_a_third_of_the_height(self):
        self.assertEqual(m.below_panel(900), 300)
        self.assertEqual(m.below_panel(300), 160)
        below, u = m.arrange(1000, 930)      # here the height limits the keys
        self.assertTrue(below)
        left = 930 - 2 * m.margin(1000) - 2 * m.GAP - m.foot_reserve(u) - m.KEY_ROWS * u
        self.assertGreaterEqual(left, m.below_panel(930) - 1)

    def test_resizing_crosses_from_one_layout_to_the_other_once(self):
        def flips(sizes):
            seen = [m.arrange(*s)[0] for s in sizes]
            return sum(a != b for a, b in zip(seen, seen[1:]))

        for h in (400, 650, 700, 1000, 1400):
            self.assertLessEqual(flips((w, h) for w in range(480, 3000)), 1, h)
        for w in (900, 1280, 1920, 2560):
            self.assertLessEqual(flips((w, h) for h in range(300, 1800)), 1, w)

    def test_large_windows_get_large_type(self):
        self.assertEqual(m.UNIT_MAX, 140)
        self.assertEqual(m.key_font(140), 34)
        self.assertEqual(m.panel_font(140), 26)
        self.assertEqual(m.panel_width(2560), 640)
        self.assertGreaterEqual(m.panel_font(90), 20)
        # The header follows the window more gently, and not at all when small.
        self.assertEqual(m.header_font(1050), 0)
        self.assertTrue(14 < m.header_font(1920) < m.header_font(2560) <= 20)

    def test_fonts_stay_readable(self):
        for u in (m.UNIT_MIN, 44, m.UNIT_MAX):
            self.assertGreaterEqual(m.key_font(u), 9)
            self.assertGreaterEqual(m.panel_font(u), 12)
        self.assertLess(m.key_font(m.UNIT_MIN), m.key_font(m.UNIT_MAX))
        self.assertLessEqual(m.panel_font(48), 14)

    def test_the_header_takes_two_rows_when_one_is_short(self):
        self.assertEqual(m.bar_rows(1000, 280, 260, 100), 1)
        self.assertEqual(m.bar_rows(480, 280, 260, 100), 2)


if __name__ == "__main__":
    unittest.main()
