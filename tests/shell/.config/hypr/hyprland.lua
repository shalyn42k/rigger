-- A rig as people make them: a shell started with the session, a couple of
-- binds, a variable for the shell. tests/nested.sh works on copies of it.

-- tests/nested.sh replaces this block in its copy with the knobs of a scenario.
-- KNOBS
hl.env("T_COLOR", "#35507a")

hl.on("hyprland.start", function()
    hl.exec_cmd("qs -c testshell")
end)

hl.bind("SUPER + F9", hl.dsp.exec_cmd("true"))
hl.bind("SUPER + F10", hl.dsp.exec_cmd("true"))
