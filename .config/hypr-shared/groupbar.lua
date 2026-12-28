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
                    locked_active   = c.active,
                    locked_inactive = c.locked_inactive,
                },
            },
        },
    })
end
