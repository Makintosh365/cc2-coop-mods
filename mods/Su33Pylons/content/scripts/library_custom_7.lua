-- Naval Air Wing. For the Revolution Manta layout only.
do
    local k = e_game_object_type.chassis_air_wing_heavy
    local base = g_revolution_attachment_defaults and g_revolution_attachment_defaults[k]
    local overrides = g_revolution_override_attachment_options or {}
    if base and base.options and not overrides[k]
       and base.options[4] and base.options[5]
       and not base.options[8] and not base.options[9] then
        overrides[k] = {
            rows = {
                { {i=1, x=0, y=-23}, {i=2, x=12, y=-18} },
                { {i=4, x=-18, y=7}, {i=8, x=-9, y=7}, {i=3, x=0, y=7},
                  {i=9, x=9, y=7}, {i=5, x=18, y=7} },
                { {i=6, x=-9, y=24}, {i=7, x=9, y=24} }
            },
            options = { [8]=base.options[4], [9]=base.options[5] }
        }
        g_revolution_override_attachment_options = overrides
        if type(g_rev_mods) == 'table' then
            table.insert(g_rev_mods, 'Su-33 (4 pylons)')
        end
    end
end
