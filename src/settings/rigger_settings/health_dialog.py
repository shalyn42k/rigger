"""What `rigger doctor` found."""

from gi.repository import Adw, GLib

from . import registry


def _row(title, subtitle=""):
    r = Adw.ActionRow(use_markup=False)
    r.set_title(title)
    r.set_subtitle(subtitle)
    r.set_subtitle_selectable(True)
    return r


class HealthDialog(Adw.Dialog):
    def __init__(self, report, error):
        super().__init__(title="Health", content_width=620, content_height=560)
        page = Adw.PreferencesPage()

        top = Adw.PreferencesGroup()
        if error:
            top.add(_row("Couldn't run rigger doctor", error))
        else:
            verdict = "Something needs attention" if registry.has_problems(report) else "Nothing wrong"
            top.add(_row(verdict, "registry: " + (report.get("config") or "")))
            top.add(_row("~/.config/hypr",
                         "rigger's entry point is in place" if report.get("hyprIsOurs")
                         else "not rigger's — a switch would not reach the compositor. "
                              "Put it back with: rigger install"))
            if "norigs" in report:
                top.add(_row("No rigs are declared",
                             "Add one from the Rigs dialog, or list it in rigs.conf"))
        page.add(top)

        if report and report.get("problems"):
            g = Adw.PreferencesGroup(title="Problems")
            for p in report["problems"]:
                g.add(_row(p))
            page.add(g)

        for rig in (report or {}).get("rigs") or []:
            # A group's title and description are markup; a rig's name and
            # path are not, and "&" in either would blank the line.
            g = Adw.PreferencesGroup(title=GLib.markup_escape_text(rig["name"]),
                                     description=GLib.markup_escape_text(rig.get("path", "")))
            g.add(_row("config", rig.get("hypr", "")))
            g.add(_row("hands over", "  ".join(rig.get("links") or []) or "nothing besides its config"))
            for w in rig.get("warnings") or []:
                g.add(_row("warning", w))
            for n in rig.get("needs") or []:
                # What is missing, then what breaks and how to get it.
                title = "needs (blocks a switch)" if n.get("fatal") else "needs"
                parts = [n.get("effect"), "fix: " + n["how"] if n.get("how") else ""]
                head = n.get("detail", "")
                if n.get("kind") == "libs":
                    head = "libs {}: {}".format(n.get("value", ""), head)
                g.add(_row(title, "\n".join([head] + [p for p in parts if p])))
            page.add(g)

        if report and report.get("stray"):
            g = Adw.PreferencesGroup(
                title="Left at the top of ~/.config/hypr",
                description="Files a rig left there. Not a failure, worth knowing.")
            for s in report["stray"]:
                g.add(_row(s))
            page.add(g)

        if report and report.get("lastError"):
            g = Adw.PreferencesGroup(title="What rigger last failed at")
            g.add(_row(report["lastError"]))
            page.add(g)

        view = Adw.ToolbarView(content=page)
        view.add_top_bar(Adw.HeaderBar())
        self.set_child(view)
