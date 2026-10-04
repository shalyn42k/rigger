"""Running rigger's own commands, never on the main thread.

The window knows rigger only through these: `rig-active`, `rigbinds-dump` and
`kbm`, the same commands the QML surface ran. The repo is found by walking up to
its marker, as the shell scripts do, so it runs from wherever the repo lives.
"""

from pathlib import Path

from gi.repository import Gio, GLib

from . import model


def _root():
    d = Path(__file__).resolve().parent
    while not (d / "rigs.conf.example").exists():
        if d.parent == d:
            raise RuntimeError("can't find the rigger repository above " + __file__)
        d = d.parent
    return d


BIN = _root() / "bin"


def run(argv, done):
    """Run bin/<argv[0]> with the rest as arguments; done(code, out, err) later."""
    flags = Gio.SubprocessFlags.STDOUT_PIPE | Gio.SubprocessFlags.STDERR_PIPE
    try:
        proc = Gio.Subprocess.new([str(BIN / argv[0]), *argv[1:]], flags)
    except GLib.Error as e:
        done(-1, "", e.message)
        return

    def finished(p, res):
        try:
            _, out, err = p.communicate_utf8_finish(res)
        except GLib.Error as e:
            done(-1, "", e.message)
            return
        code = p.get_exit_status() if p.get_if_exited() else -1
        done(code, out or "", err or "")

    proc.communicate_utf8_async(None, None, finished)


def load(done):
    """done(rigs, active, error): every rig's dump, or the first thing that failed."""
    state = {"active": "", "rigs": [], "left": 0, "error": ""}

    def finish():
        state["rigs"].sort(key=lambda r: r.name)
        done(state["rigs"], state["active"], state["error"])

    def dumped(name):
        def cb(code, out, err):
            if code != 0:
                state["error"] = state["error"] or f"rigbinds-dump {name} failed: {err.strip() or code}"
            else:
                try:
                    state["rigs"].append(model.parse_dump(out))
                except ValueError as e:
                    state["error"] = state["error"] or f"rigbinds-dump {name}: {e}"
            state["left"] -= 1
            if state["left"] == 0:
                finish()
        return cb

    def listed(code, out, err):
        names = [n for n in out.split("\n") if n.strip()]
        if code != 0:
            done([], state["active"], f"rig-active --list: {err.strip() or code}")
            return
        if not names:
            # Not a failure: a fresh install has no rigs yet.
            done([], state["active"], "")
            return
        state["left"] = len(names)
        for n in names:
            run(["rigbinds-dump", n], dumped(n))

    def active(code, out, err):
        state["active"] = out.strip()
        run(["rig-active", "--list"], listed)

    run(["rig-active"], active)


def edit(argv, done):
    """Write with kbm, then apply it (model.apply_cmd). done(ok, message).

    A warning from a write that succeeded ("the contract already holds this
    combo") is kbm's stderr on exit 0 — it is the message, not noise.
    """
    def applied(code, out, err, warning):
        if code != 0:
            done(False, "written, but not applied: " + (err.strip() or str(code)))
        else:
            done(True, warning or "done")

    def written(code, out, err):
        if code != 0:
            done(False, err.strip() or f"{argv[0]} failed")
            return
        run(model.apply_cmd(argv), lambda c, o, e: applied(c, o, e, err.strip()))

    run(argv, written)


def write(argv, done):
    """A write whose own stderr is the message either way. done(ok, message)."""
    run(argv, lambda code, out, err: done(code == 0, (err.strip() or out.strip()
                                                     or ("done" if code == 0 else "failed"))))


def detach(argv):
    """Start and forget: the process outlives this window."""
    Gio.Subprocess.new([str(BIN / argv[0]), *argv[1:]], Gio.SubprocessFlags.NONE)
