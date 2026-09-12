-- The look of the tab bar (group.groupbar) — shared by all rigs.
--
-- ALT+Q gathers windows into a group, and Hyprland draws a bar above them. Its
-- shape (font, height, gaps, gradients) is kept here, one for both rigs: tabs
-- have to feel the same, and they're only supposed to differ in color.
--
-- Why a separate file rather than a copy per rig. The tab bar is the one group
-- setting that used to survive a switch: while only caelestia set it, logging into
-- caelestia was enough for the tabs to stay caelestia's — even inside serpantinum,
-- until Hyprland restarted. The fix isn't someone else setting it too, it's EVERY
-- rig setting it.
--
-- Included from the rig's own config, and from its settings-runtime.lua if it has
-- one. Since a switch is a full config re-read, the first one is what normally
-- applies it; the chunk is for applying a layer without a reload.
--
-- Returns a function instead of applying itself: rigs keep their colors in
-- different places (caelestia — the scheme/current.lua table, serpantinum —
-- $-variables in hypr/colors.conf), and a shared file shouldn't know both formats.
--
-- c = { active, inactive, locked_inactive, text } — ready rgba()/rgb() strings.
return function(c)
    hl.config({
        group = {
            groupbar = {
                font_family               = "JetBrains Mono NF",
                font_size                 = 15,
                gradients                 = true,
                gradient_round_only_edges = false,
                gradient_rounding         = 5,
                height                    = 25,
                indicator_height          = 0,
                gaps_in                   = 3,
                gaps_out                  = 3,
                text_color                = c.text,
                col                       = {
                    active          = c.active,
                    inactive        = c.inactive,
                    -- locked_active is deliberately equal to active: a locked group
                    -- differs from a regular one in behaviour (a new window doesn't
                    -- get pulled in), not in the color of the active tab.
                    locked_active   = c.active,
                    locked_inactive = c.locked_inactive,
                },
            },
        },
    })
end
