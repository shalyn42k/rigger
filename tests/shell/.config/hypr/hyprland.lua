
-- KNOBS
hl.env("T_COLOR", "#35507a")

hl.on("hyprland.start", function()
    hl.exec_cmd("qs -c testshell")
end)

hl.bind("SUPER + F9", hl.dsp.exec_cmd("true"))
hl.bind("SUPER + F10", hl.dsp.exec_cmd("true"))
