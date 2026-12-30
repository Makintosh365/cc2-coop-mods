-- White Hot for Revolution 1.7.1, shared library slot 8.
-- All state lives in the local vehicle HUD. Nothing is sent back to the server.
-- No screen capture, image filters, changes to observations, locks or weapon commands.
do
    local old_begin_load = begin_load
    local installed = false
    local id = e_game_object_type
    local min, max, floor, abs = math.min, math.max, math.floor, math.abs

    -- A tapered section runs from rear to nose in metres. The section describes
    -- a thermal core, not the complete visual mesh. Cooler edges leave detail
    -- from the actual camera visible, especially on very close passes.
    local function build_models()
        local models = {}
        local function model(def, radius, speed)
            local m = { radius = radius, speed = speed, vertices = {}, panels = {} }
            models[def] = m
            return m
        end
        local function section(m, z0,z1, w0,w1, b0,t0,b1,t1, heat, x0,x1)
            x0, x1 = x0 or 0, x1 or x0 or 0
            local n, pts, sides = #m.vertices, m.vertices, m.panels
            pts[n+1],pts[n+2] = {x0-w0,b0,z0}, {x0+w0,b0,z0}
            pts[n+3],pts[n+4] = {x0+w0,t0,z0}, {x0-w0,t0,z0}
            pts[n+5],pts[n+6] = {x1-w1,b1,z1}, {x1+w1,b1,z1}
            pts[n+7],pts[n+8] = {x1+w1,t1,z1}, {x1-w1,t1,z1}
            local function panel(a,b,c,d,delta)
                sides[#sides+1] = {a+n,b+n,c+n,d+n,heat+delta}
            end
            panel(1,2,3,4,10)
            panel(5,6,7,8,-2)
            panel(1,5,8,4,-9)
            panel(2,6,7,3,-9)
            panel(4,3,7,8,4)
            panel(1,2,6,5,-21)
        end
        local function box(m,z0,z1,w,b,t,heat,x)
            section(m,z0,z1,w,w,b,t,b,t,heat,x,x)
        end
        local function ground(def,w,l,t,mule)
            local m = model(def,l,14)
            section(m,-l,l*.72,w,.94*w,-.47,t,-.39,t*.87,0)
            section(m,l*.72,l,.94*w,.79*w,-.39,t*.87,-.22,t*.16,-4)
            for side=-1,1,2 do
                box(m,-l*.94,l*.94,w*.19,-.84,-.23,-26,side*.8*w)
            end
            if mule then
                box(m,-l*.92,l*.21,w*.86,t,t+.88,-8)
                box(m,l*.28,l*.83,w*.83,t*.4,t+.79,12)
            else
                section(m,-l*.48,l*.33,w*.64,w*.52,t*.84,t+.76,t*.78,t+.54,9)
            end
            box(m,-l*.99,-l*.63,.53*w,t*.95,t+.13,32)
        end
        ground(id.chassis_land_wheel_light,1.08,1.85,.54)
        ground(id.chassis_land_wheel_medium,1.35,2.4,.68)
        ground(id.chassis_land_wheel_heavy,1.65,2.87,.55)
        ground(id.chassis_land_wheel_mule,1.16,2.75,.56,true)
        local turret = model(id.chassis_land_turret,2.3,1)
        box(turret,-2,2,2,-1,.88,-19)
        section(turret,-1,1,1.38,.83,.88,2.15,.88,1.81,10)
        box(model(id.chassis_deployable_droid,1,7),-.72,.74,.66,-.48,.65,0)
        local function wing(def,span,width,y,sweep)
            local m = model(def,span,72)
            section(m,-4.2,1.6,.47,width,y-.29,y+.33,y-.59,y+.71,9)
            section(m,1.6,4.7,width,.08,y-.59,y+.71,y-.09,y+.1,1)
            for s=-1,1,2 do
                local tip = s*(span+width)*.5
                local half = (span-width)*.5
                local start = span>8 and .45 or 1.1
                section(m,-sweep,start,half,.28,y-.08,y+.09,y-.13,y+.14,-12,tip,s*width)
                section(m,-sweep-.77,-sweep,half*.96,half,y-.03,y+.05,y-.08,y+.09,-16,tip,tip)
                section(m,-4.25,-3, .92,.49,y,y+.12,y,y+.16,-3,s*1.25,s*.87)
            end
            box(m,-4.36,-3.3,.39,y-.23,y+.28,36)
            section(m,-4.14,-2.62,.08,.08,y,y+1.49,y,y+.3,-9)
        end
        wing(id.chassis_air_wing_light,10,.57,0,.12)
        wing(id.chassis_air_wing_heavy,6.2,1.14,-.58,2.3)
        local function rotor(def,k)
            local m = model(def,3.8*k,43)
            section(m,-1.24*k,.65*k,.76*k,.83*k,-.8*k,.78*k,-.85*k,.72*k,7)
            section(m,.65*k,1.85*k,.83*k,.21*k,-.85*k,.72*k,-.54*k,.18*k,0)
            section(m,-3.8*k,-1.2*k,.16*k,.37*k,.18*k,.65*k,-.17*k,.47*k,-4)
            box(m,-3.68*k,-3.19*k,1.02*k,.29*k,.46*k,-12)
            box(m,-.95*k,.21*k,.42*k,.69*k,1.04*k,36)
            box(m,-.52*k,.04*k,1.89*k,-.22*k,-.04*k,-12)
        end
        rotor(id.chassis_air_rotor_light,1)
        rotor(id.chassis_air_rotor_heavy,1.44)
        local function ship(def,half,width,deck,bridge,tower)
            local m = model(def,half,13)
            section(m,-half,half*.52,width*.86,width,-.38,deck,-.38,deck,-16)
            section(m,half*.52,half,width,.16,-.38,deck,deck*.59,deck*1.05,-16)
            box(m,-half*.79,-half*.11,width*.73,deck,bridge,2)
            box(m,-half*.63,-half*.48,width*.22,bridge,tower,9)
            box(m,-half*.39,-half*.28,width*.31,bridge,bridge*1.23,28)
        end
        ship(id.chassis_sea_ship_light,22.5,4.8,3,6.3,10)
        ship(id.chassis_sea_ship_heavy,57,9.7,5.6,10.4,22)
        ship(id.chassis_sea_barge,30,14,2.6,6.2,8.2)
        local c = model(id.chassis_carrier,115,10)
        section(c,-91,100,21,19,-1,12,-1,13,-21)
        box(c,-90,105,24,12,15,-14)
        section(c,105,119,24,14,12,15,12,15,-14)
        box(c,-46,3,5,15,31,3,16)
        box(c,-28,-19,2,31,44,12,16)
        box(c,-43,-35,3,31,35,34,16)
        return models
    end

    local function attach()
        if installed or not g_is_hud or type(real_update) ~= "function" or
           type(render_attachment_info) ~= "function" or type(iter_vision) ~= "function" then return end
        local original_update, original_info = real_update, render_attachment_info
        local models = build_models()
        local state = { active=false, last_switch=-100, hint_until=-1 }
        local palette = {}
        for i=0,63 do
            local v = min(255, i*4+3)
            palette[i] = color8(v,v,v,min(236,120+floor(v*.46)))
        end
        local function white(v)
            return palette[max(0,min(63,floor(v*.25)))]
        end
        local function eligible(a)
            if not (a and a:get()) then return false end
            local d = a:get_definition_index()
            return d == id.attachment_camera_vehicle_control or d == id.attachment_camera or
                   d == id.attachment_camera_plane or d == id.attachment_camera_observation or
                   d == id.attachment_turret_carrier_camera or
                   d == id.attachment_turret_15mm or d == id.attachment_turret_30mm or
                   d == id.attachment_turret_40mm or d == id.attachment_turret_heavy_cannon or
                   d == id.attachment_turret_battle_cannon or d == id.attachment_turret_carrier_main_gun or
                   d == id.attachment_turret_plane_chaingun or d == id.attachment_turret_gimbal_30mm or
                   d == id.attachment_turret_ciws or d == id.attachment_turret_carrier_ciws or
                   d == id.attachment_turret_droid or d == id.attachment_turret_artillery or
                   d == id.attachment_turret_rocket_pod or d == id.attachment_turret_missile or
                   d == id.attachment_hardpoint_missile_laser or d == id.attachment_hardpoint_missile_ir or
                   d == id.attachment_hardpoint_missile_aa or d == id.attachment_hardpoint_missile_tv
        end

        -- CC2 sends the HUD a latched map bit. Either edge is one press. Only
        -- players who have bound Vehicle Map to Alt get the single-press mode.
        -- The key number is a binding, never a keyboard poll or a key event.
        local function has_alt_binding()
            if not update_get_input_binding_keyboard_key then return false end
            local ok, key = pcall(update_get_input_binding_keyboard_key, e_game_input.map_overlay)
            return ok and (key == 342 or key == 346)
        end
        local function toggle(now)
            state.active, state.last_switch = not state.active, now
            state.hint_until = now+32
        end
        local function alt_input(now, raw, optic)
            local pressed = raw ~= state.raw
            state.raw = raw
            if not optic or update_get_active_input_type() ~= e_active_input.keyboard then
                -- A previous WHOT press may have left the engine bit inverted
                -- relative to the drawn map. Preserve one press per radar step.
                state.pending = nil
                if pressed then state.map = not state.map end
                return state.map
            end
            state.alt_hint = true
            -- Commit only once the second press window has expired. This avoids
            -- flashing WHOT when opening the map. A single press closes the map.
            if state.pending and now-state.pending >= 9 then
                state.pending = nil
                toggle(now)
            end
            if pressed then
                if state.map then
                    state.map = false
                elseif state.pending then
                    state.pending, state.map = nil, true
                else
                    state.pending = now
                end
            end
            g_last_map_overlay = state.map
            return state.map
        end
        local function input(peer, vehicle)
            local now = update_get_logic_tick()
            local raw = g_is_map_overlay
            state.alt_hint = false
            if not g_is_connected or not vehicle or not vehicle:get() then
                state.vehicle, state.active = nil,false
                return raw
            end
            local vid = vehicle:get_id()
            if state.peer ~= peer or state.vehicle ~= vid or (state.tick and now < state.tick) then
                state = { peer=peer, vehicle=vid, active=false, last_switch=now-100,
                          hint_until=now+125, raw=raw, map=false }
            end
            state.tick = now
            local slot = g_selected_attachment_index
            local alt = has_alt_binding()
            if state.alt ~= nil and state.alt ~= alt then
                state.raw, state.map = raw, raw
                state.pending, state.opened = nil, nil
            end
            state.alt = alt
            if state.slot ~= slot then state.opened, state.pending, state.slot = nil,nil,slot end
            local spectator = get_is_spectator_mode()
            if spectator then state.active, state.hint_until = false, -1 end
            local optic = not spectator and eligible(vehicle:get_attachment(slot))
            if alt then return alt_input(now,raw,optic) end
            -- Tab and custom non-Alt bindings retain the previous gesture.
            if not optic then
                state.opened = nil
                return raw
            end
            local waiting = false
            if raw then
                if not state.opened and not g_last_map_overlay then state.opened = now end
                waiting = state.opened ~= nil and now-state.opened < 6
            elseif state.opened then
                local dt = now-state.opened
                if dt >= 0 and dt < 10 and now-state.last_switch >= 10 then
                    toggle(now)
                end
                state.opened = nil
            end
            -- Avoid also switching Revolution's horizon ladder on this gesture.
            -- g_map_toggle is otherwise used for the AWACS/radar modes only.
            g_last_map_overlay = raw and not waiting
            return g_last_map_overlay
        end

        local function blob(x,y,value)
            x,y = floor(x+.5),floor(y+.5)
            update_ui_rectangle(x-2,y-2,5,5,color8(208,221,233,54))
            update_ui_rectangle(x-1,y-1,3,3,white(value))
            update_ui_rectangle(x,y,1,1,white(value+29))
        end
        local function tri(a,b,c,col)
            local sign = (b.x-a.x)*(c.y-a.y)-(b.y-a.y)*(c.x-a.x)
            if sign < -.02 then update_ui_add_triangle(a.p,b.p,c.p,col)
            elseif sign > .02 then update_ui_add_triangle(a.p,c.p,b.p,col) end
        end
        local function by_depth(a,b) return a.dist > b.dist end
        local function silhouette(t,cam,w,h)
            local v, pos, m = t.v,t.pos,t.model
            local f, s = v:get_forward(),v:get_side()
            local fx,fy,fz = f:x(),f:y(),f:z()
            local sx,sy,sz = s:x(),s:y(),s:z()
            local ux,uy,uz = fy*sz-fz*sy, fz*sx-fx*sz, fx*sy-fy*sx
            if v.get_up then
                local up=v:get_up()
                ux,uy,uz=up:x(),up:y(),up:z()
            elseif uy < 0 and abs(fy) < .99 then
                ux,uy,uz = -ux,-uy,-uz
            end
            if abs(ux)+abs(uy)+abs(uz) < .3 then return false end
            local x,y,z = pos:x(),pos:y(),pos:z()
            local pts, panels = {},{}
            for i,r in ipairs(m.vertices) do
                local p = vec3(x+r[1]*sx+r[2]*ux+r[3]*fx,
                               y+r[1]*sy+r[2]*uy+r[3]*fy,
                               z+r[1]*sz+r[2]*uz+r[3]*fz)
                local q,behind = update_world_to_screen(p)
                if behind or abs(q:x())>w*3 or abs(q:y())>h*3 then return false end
                pts[i] = {x=q:x(), y=q:y(), p=q, d=vec3_dist_sq(p,cam)}
            end
            for i,r in ipairs(m.panels) do
                local a,b,c,d = pts[r[1]],pts[r[2]],pts[r[3]],pts[r[4]]
                panels[i] = {a,b,c,d,white(t.heat+r[5]),dist=a.d+b.d+c.d+d.d}
            end
            table.sort(panels,by_depth)
            update_ui_begin_triangles()
            for _,r in ipairs(panels) do
                tri(r[1],r[2],r[3],r[5])
                tri(r[1],r[3],r[4],r[5])
            end
            update_ui_end_triangles()
            return true
        end
        local function view(w,h,map,own,attachment)
            local cam, vid = update_get_camera_position(),own:get_id()
            local focal = .5*w/max(.001,math.tan(update_get_camera_fov()*.5))
            local targets, slot = {},attachment:get_definition_index()
            local near = get_render_missile_heat_range()
            local scope = h*.5*get_render_missile_heat_scope_size()
            local function visible(v)
                if v:get_id()==vid or v:get_is_docked() or not v:get_is_visible() then return false end
                local d = v:get_definition_index()
                if not models[d] then return false end
                return (get_is_vision_render_land(slot) and v:get_is_land_target()) or
                       (get_is_vision_render_air(slot) and v:get_is_air_target()) or
                       (get_is_vision_render_sea(slot) and get_is_vehicle_sea(d))
            end
            for v in iter_vision(map,visible) do
                local p, d = v:get_position(),v:get_definition_index()
                local dist = math.sqrt(vec3_dist_sq(cam,p))
                local limit = get_is_vehicle_sea(d) and 10000 or 5000
                local friendly = v:get_team_id()==own:get_team_id()
                local observed = friendly or v:get_is_observation_revealed()
                -- In the centre of the optic keep Revolution's short-range IR
                -- indication for visible moving contacts awaiting identification.
                local infrared = dist<near and v:get_linear_speed()>1
                if dist>1 and dist<limit and (observed or infrared) then
                    local q,behind = update_world_to_screen(p)
                    if not behind and q:x()>2 and q:y()>2 and q:x()<w-2 and q:y()<h-2 and
                       (observed or (abs(q:x()-w*.5)<scope and abs(q:y()-h*.5)<scope)) then
                        local m = models[d]
                        local known = friendly or (observed and v:get_is_observation_type_revealed())
                        local speed = min(1,abs(v:get_linear_speed())/(known and m.speed or 25))
                        local r = focal*m.radius/dist
                        targets[#targets+1] = {v=v, pos=p, x=q:x(), y=q:y(), dist=dist,
                            heat=205+45*math.sqrt(speed)-23*dist/limit,
                            model=known and r>=3.3 and r<w*.68 and m or nil}
                    end
                end
            end
            table.sort(targets,by_depth)
            update_ui_rectangle(0,0,w,h,color8(8,13,18,151))
            local remaining=16
            for i=#targets,1,-1 do
                if targets[i].model then
                    if remaining <= 0 then targets[i].model=nil end
                    remaining=remaining-1
                end
            end
            for _,t in ipairs(targets) do
                local ok,drawn=false,false
                if t.model then ok,drawn=pcall(silhouette,t,cam,w,h) end
                if not ok or not drawn then blob(t.x,t.y,t.heat) end
            end
        end
        local function render(map,own,attachment,w,h)
            if not g_is_connected or g_is_map_overlay or not state.vehicle or
               not eligible(attachment) or own:get_id() ~= state.vehicle then return end
            local text
            if state.active then
                view(w,h,map,own,attachment)
                text = "WHOT"
            elseif state.tick < state.hint_until then
                text = (state.tick-state.last_switch < 32) and "IR OFF" or
                       (state.alt_hint and "IR  ALT" or "IR  2x MAP")
            end
            if text then
                local x,y = floor(w*.5)+83, floor(h*.5)-69
                local width = 8+#text*6
                update_ui_rectangle(x-2,y-2,width+4,13,color8(7,11,15,204))
                update_ui_rectangle(x-2,y-2,2,13,color8(250,177,73,230))
                update_ui_text(x+3,y,text,width,0,color8(241,246,250,255),0)
                if state.active then
                    for j=0,7 do update_ui_rectangle(x+j*4,y+12,4,2,white(45+j*30)) end
                end
            end
        end
        local warned=false
        local function report(err)
            if not warned then
                warned=true
                if type(print)=="function" then print("White Hot HUD: "..tostring(err)) end
            end
        end
        local original_hint = update_add_ui_interaction
        if original_hint then
            update_add_ui_interaction = function(text,action,...)
                if action == e_game_input.map_overlay and state.alt_hint and not g_is_map_overlay then
                    text = "WHOT / 2x " .. update_get_loc(e_loc.upp_map)
                end
                return original_hint(text,action,...)
            end
        end
        real_update = function(w,h,fraction,dt,peer,vehicle,map)
            local raw = g_is_map_overlay
            local ok,visible = pcall(input,peer,vehicle)
            if not ok then
                state.active=false
                report(visible)
            else
                g_is_map_overlay = visible
            end
            original_update(w,h,fraction,dt,peer,vehicle,map)
            g_is_map_overlay=raw
        end
        -- This is the first draw after Revolution's connection, radar and map
        -- checks. Reticles, aircraft instruments and targeting are drawn on top.
        render_attachment_info = function(pos,map,vehicle,attachment,alpha,w,h)
            local ok,err = pcall(render,map,vehicle,attachment,w,h)
            if not ok then
                state.active=false
                report(err)
            end
            return original_info(pos,map,vehicle,attachment,alpha,w,h)
        end
        installed=true
    end
    if type(g_rev_mods)=="table" and type(old_begin_load)=="function" then
        table.insert(g_rev_mods,"White Hot HUD")
        begin_load = function(...)
            old_begin_load(...)
            if g_is_hud then attach() end
        end
    end
end
