local S = core.get_translator("d240z")
local plate = dofile(core.get_modpath("d240z") .. "/plate.lua")
local paint = dofile(core.get_modpath("d240z") .. "/paint.lua")

-- Handling. Speeds are in nodes/s, accelerations in nodes/s^2.
local MAX_SPEED = 20
local MAX_REVERSE = 6
local MAX_LIQUID_SPEED = 2
local ENGINE_ACCEL = 7
local BRAKE_DECEL = 16
local HANDBRAKE_DECEL = 24
local ROLL_DECEL = 2.5
local LIQUID_DECEL = 20
local GRAVITY = 9.81
local TURN_PER_SPEED = 0.3 -- yaw rate (rad/s) gained per node/s
local MAX_TURN_RATE = 1.4 -- rad/s
local STEER_SPEED = 4 -- how fast the wheels turn, full lock per second

-- Drifting. Pulling the handbrake while steering makes the car slide: it turns
-- faster than its direction of travel changes. Grip is the rate (1/s) at which
-- the direction of travel catches up with the nose, so in a steady drift the
-- car is sideways by about DRIFT_TURN_RATE / grip radians.
local DRIFT_MIN_SPEED = 7 -- to start a drift, it ends below half of this
local DRIFT_MIN_TIME = 0.5 -- s, lets a tap of the handbrake start a drift
local DRIFT_TURN_RATE = 2 -- rad/s
local DRIFT_GRIP = 2.6
local DRIFT_GRIP_HANDBRAKE = 2
local DRIFT_GRIP_RECOVER = 4.5 -- when countersteering or not steering
local DRIFT_SCRUB_DECEL = 7 -- lost to the tyres when fully sideways
local DRIFT_HANDBRAKE_DECEL = 4
local DRIFT_END_SLIP = math.rad(6)
local SMOKE_MIN_SLIP = math.rad(10)

-- Running things over. Speeds are how fast the car closes in on its target.
local HIT_MIN_SPEED = 4 -- slower than this the car does no harm
local HIT_DAMAGE = 1 -- per node/s above HIT_MIN_SPEED
local HIT_KNOCKBACK = 0.5 -- fraction of the closing speed passed on to the target
local HIT_LIFT = 3 -- nodes/s, upwards
local HIT_SLOWDOWN = 0.1 -- fraction of its speed the car loses per target
local HIT_COOLDOWN = 1 -- s, until the same target can be hit again
local HIT_HALF_WIDTH = 0.75
local HIT_HALF_LENGTH = 1.85
local HIT_HEIGHT = 1.1
local HIT_MAX_TARGET_RADIUS = 2 -- how far from its center a target can be hit

-- Looks
local WHEEL_CIRCUMFERENCE = 2 * math.pi * 0.3
-- Fastest the wheels are shown turning, in turns/s. The spokes repeat every
-- 1/8 turn. If the wheels turn more than half of that per frame, they seem to
-- stutter or turn backwards. This stays below that down to 30 FPS.
local MAX_SHOWN_ROLL = 1.8
local WHEEL_STEER_ANGLE = math.rad(25)
local STEERING_WHEEL_ANGLE = math.rad(110)

-- The driver turns the engine on and off with the aux1 key. It keeps running when
-- the driver gets out, but not forever.
local ENGINE_START_TIME = 0.5 -- s, until a starting engine can move the car
local ENGINE_EMPTY_TIME = 60 -- s, it turns itself off with nobody in the car

-- Engine sound. The pitch of a sound cannot be changed while it plays, so there
-- is a recording for everything the engine does. Each one is started at the point
-- where the engine speed (in rpm) is that of the car, and then glides on its own.
-- The gears are only heard, they do not change how the car drives.
local IDLE_RPM = 1080
local REDLINE_RPM = 3600
local GEARS = {8, 14, 26} -- speed at the redline in each gear, in nodes/s
local SHIFT_DOWN = 0.85 -- shift down below this fraction of the lower gear's speed
-- Recordings that go from one engine speed to another in the given time (s), which
-- follows from GEARS and the accelerations above, and then stay there for a moment
local ENGINE_GLIDES = {
    pull_1 = {from = 1080, to = 3600, time = 1.14},
    pull_2 = {from = 1800, to = 3600, time = 1.0},
    pull_3 = {from = 1440, to = 2760, time = 1.362},
    coast_1 = {from = 3600, to = 1080, time = 3.2},
    coast_2 = {from = 3600, to = 1080, time = 3.92},
    coast_3 = {from = 2760, to = 1080, time = 4.853},
    brake = {from = 3600, to = 1080, time = 0.95},
}
-- Loops of a steady engine, and their engine speed
local ENGINE_LOOPS = {idle = 1080, cruise = 2760}
local ENGINE_START_LENGTH = 2.6 -- s, until the starting sound has settled to idling
local DRIFT_RPM = 3200
local STALLED_RPM = 1500 -- with the throttle open, but not moving
local RPM_TOLERANCE = 0.18 -- relative difference between sound and car to put right
local ENGINE_SOUND_INTERVAL = 0.4 -- least time until that is done, in s
-- Sounds only reach players who are near when they start, so start a new one from
-- time to time for those who came closer
local ENGINE_SOUND_REFRESH = 10
local ENGINE_GAIN = 0.25
local ENGINE_GAIN_COASTING = 0.14
local SCREECH_GAIN = 0.3
local HORN_GAIN = 0.3
local HEAR_DISTANCE = 48

-- Players are scaled down while seated, otherwise they stick out of the roof.
local SEATED_SCALE = 0.75
-- Eye position above the seat, in 1/10 nodes. Just below the roof.
local EYE_HEIGHT = 7.3

-- The car's nose points to +Z, so -X is left. The first free seat is taken.
-- pos: attachment position in 1/10 nodes, exit_side: side to get out on
local SEATS = {
    {pos = vector.new(-2.75, 1.9, -3.5), exit_side = -1}, -- driver
    {pos = vector.new(2.75, 1.9, -3.5), exit_side = 1}, -- passenger
}
local DRIVER = 1

-- The gauges on the dashboard, in the middle where the steering wheel does not
-- hide them
local GAUGES_POS = vector.new(0, 6.99, 0.9) -- in 1/10 nodes
local GAUGES_INTERVAL = 0.1 -- s, between updates of the needles
local GAUGES_GLOW = 8 -- while the engine is on
local LIGHTS_GLOW = 14
local KMH_PER_SPEED = 3.6 -- a node is a meter
local MAX_SHOWN_KMH = 80
local MAX_SHOWN_RPM = 4000
local NEEDLE_ANGLE = math.rad(120) -- from the top to either end of the scale
-- Largest part of the scale a needle moves per update. Clients turn it the short
-- way round, which has to be the way along the scale.
local NEEDLE_MAX_STEP = 0.35

-- Where the license plate is on the car, in nodes. It faces backwards.
local PLATE_POS = vector.new(0, 0.585, -1.8)
-- Half the size of the area to click on, which is a bit larger than the plate
local PLATE_HALF_WIDTH = 0.29
local PLATE_HALF_HEIGHT = 0.1

-- Punches that follow each other faster than this do not pick up a car that was
-- just painted, so holding the button does not when the last dye is used up
local PAINT_PICKUP_DELAY = 1 -- s

local has_player_api = core.get_modpath("player_api") ~= nil

-- Moves value towards target by at most step
local function approach(value, target, step)
    if value < target then
        return math.min(value + step, target)
    end
    return math.max(value - step, target)
end

local function is_free(pos)
    local def = core.registered_nodes[core.get_node(pos).name]
    return def ~= nil and not def.walkable
end

local function find_exit(car_pos, yaw, side)
    local right = vector.new(math.cos(yaw), 0, math.sin(yaw))
    for _, dir in ipairs({side, -side}) do
        -- far enough out to clear the collision box at any yaw
        local beside = vector.add(car_pos, vector.multiply(right, dir * 1.8))
        for _, height in ipairs({0.1, 1.1}) do
            local pos = vector.offset(beside, 0, height, 0)
            if is_free(pos) and is_free(vector.offset(pos, 0, 1, 0)) then
                return pos
            end
        end
    end
    return vector.offset(car_pos, 0, 1.3, 0) -- boxed in, climb onto the roof
end

-- The car consists of several entities:
-- d240z:car does the driving and collisions, but is invisible. Clients predict
--   the movement of physical objects themselves and snap to the real position
--   with every update, which looks jittery in turns.
-- d240z:body is the visible model. It is not physical, so clients smoothly
--   interpolate it between the positions it is given with move_to.
-- d240z:seat is what players are attached to, see below.
-- d240z:gauges is the speedometer and rev counter, only seen by those in the car.
-- d240z:lights is the lit brake and reverse lights, which cover the unlit ones of
--   the body. They are separate because glow applies to a whole object.
local car = {
    initial_properties = {
        is_visible = false,
        pointable = false,
        physical = true,
        -- Otherwise the car is stopped by its own occupants: the engine only
        -- ignores objects attached directly to the one that is moving
        collide_with_objects = false,
        stepheight = 1.1,
        -- Collision boxes do not rotate with the object, so this one is square
        collisionbox = {-0.95, 0, -0.95, 0.95, 1.1, 0.95},
    },
}

-- Indexes in the textures of the body
local PAINT_TEXTURE = 1
local PLATE_TEXTURE = 4

local PLATE_FORM = "d240z:plate"
local PLATE_FORM_DISTANCE = 10 -- how far from the car its plate can be changed
local plate_forms = {} -- player name -> the car whose plate they are changing

local body = {
    initial_properties = {
        visual = "mesh",
        mesh = "d240z.glb",
        textures = {
            "d240z_baseColor.png",
            "d240z_material_1_baseColor.png",
            "d240z_material_2_baseColor.png",
            "d240z_material_4_baseColor.png",
        },
        physical = false,
        static_save = false,
        selectionbox = {-0.75, 0, -1.85, 0.75, 1.1, 1.85, rotate = true},
    },
}

function body:on_activate()
    self.object:set_armor_groups({immortal = 1})
end

-- Whether the player is looking at the plate, from behind the car
function body:is_plate_pointed(player)
    local eye = player:get_pos()
    eye.y = eye.y + player:get_properties().eye_height + player:get_eye_offset().y / 10
    local offset = vector.subtract(eye, self.object:get_pos())
    local look_dir = player:get_look_dir()

    -- Follow the line of sight to the plane the plate is in
    local yaw = self.object:get_yaw()
    local forward = core.yaw_to_dir(yaw)
    local right = vector.new(math.cos(yaw), 0, math.sin(yaw))
    local distance = PLATE_POS.z - vector.dot(offset, forward)
    local approach_rate = vector.dot(look_dir, forward)
    if distance <= 0 or approach_rate <= 0 then
        return false
    end
    local hit = vector.add(offset, vector.multiply(look_dir, distance / approach_rate))
    return math.abs(vector.dot(hit, right) - PLATE_POS.x) <= PLATE_HALF_WIDTH
        and math.abs(hit.y - PLATE_POS.y) <= PLATE_HALF_HEIGHT
end

function body:on_rightclick(clicker)
    if not self.car or not clicker or not clicker:is_player() then
        return
    end
    if self.car:can_edit_plate(clicker) and self:is_plate_pointed(clicker) then
        self.car:show_plate_form(clicker:get_player_name())
    else
        self.car:on_rightclick(clicker)
    end
end

function body:on_punch(puncher)
    if self.car then
        self.car:on_punch(puncher)
    end
    return true
end

core.register_entity("d240z:body", body)

-- Players sit on an invisible entity attached to the body, not on the body
-- itself: the client places an attached player's camera at the origin of the
-- parent object, which would be the middle of the car rather than the seat.
local seat = {
    initial_properties = {
        visual = "sprite", -- is_visible = false would break the attachment
        textures = {"blank.png"},
        physical = false,
        pointable = false,
        static_save = false,
    },
}

-- Called for every way a player can leave the seat
function seat:on_detach_child(child)
    if self.car then
        self.car:on_leave_seat(child)
    end
end

core.register_entity("d240z:seat", seat)

core.register_entity("d240z:gauges", {
    initial_properties = {
        visual = "mesh",
        mesh = "d240z_gauges.glb",
        textures = {"d240z_gauges.png", "d240z_gauges_gear.png^[sheet:5x1:0,0"},
        physical = false,
        pointable = false,
        static_save = false,
    },
})

core.register_entity("d240z:lights", {
    initial_properties = {
        visual = "mesh",
        mesh = "d240z_lights.glb",
        textures = {"blank.png", "blank.png"}, -- brake, reverse
        glow = LIGHTS_GLOW,
        shaded = false,
        physical = false,
        pointable = false,
        static_save = false,
    },
})

-- The body is not saved with the map, so it is created when needed
function car:get_body()
    local object = self.body
    if not object or not object:get_pos() then
        object = core.add_entity(self.object:get_pos(), "d240z:body")
        if not object then
            return
        end
        object:get_luaentity().car = self
        object:set_yaw(self.object:get_yaw())
        object:play_animation("roll", {speed = 0})
        self.body = object
        self.shown_roll = 0
        self.shown_steer = 0
        self:show_textures()
    end
    return object
end

-- Puts the paint and the plate on the body
function car:show_textures()
    if self.body and self.body:get_pos() then
        local textures = table.copy(body.initial_properties.textures)
        textures[PAINT_TEXTURE] = paint.get_texture(self.paint)
        textures[PLATE_TEXTURE] = plate.get_texture(self.plate)
        self.body:set_properties({textures = textures})
    end
end

-- text: a result of plate.normalize, or nil for the original plate
function car:set_plate(text)
    self.plate = text
    self:show_textures()
end

-- name: a result of paint.normalize, or nil for the original paint
function car:set_paint(name)
    self.paint = name
    self:show_textures()
end

-- Like picking up the car, this is only possible while nobody is in it
function car:can_edit_plate(player)
    return self.object:is_valid() and not next(self.seats) and not player:get_attach()
        and vector.distance(player:get_pos(), self.object:get_pos()) <= PLATE_FORM_DISTANCE
end

-- text: what to put into the text field, by default the current plate
-- problem: what is wrong with that text, if anything
function car:show_plate_form(name, text, problem)
    local hint = S("Up to @1 letters, digits, spaces and dashes. "
        .. "Leave it empty for the original plate.", plate.MAX_LENGTH)
    if problem == "characters" then
        hint = S("A plate can only have the letters A-Z, digits, spaces and dashes.")
    elseif problem then
        hint = S("That does not fit on the plate, which has room for "
            .. "@1 characters (fewer if many are M or W).", plate.MAX_LENGTH)
    end
    if problem then
        hint = core.colorize("#ff8080", hint)
    end
    plate_forms[name] = self
    core.show_formspec(name, PLATE_FORM, table.concat({
        "formspec_version[9]",
        "size[8,4.1]",
        "set_focus[plate;true]",
        "field_close_on_enter[plate;false]",
        "field[0.5,0.8;7,0.8;plate;", core.formspec_escape(S("License plate")), ";",
        core.formspec_escape(text or self.plate or ""), "]",
        "label[0.5,1.75;7,1;", core.formspec_escape(hint), "]",
        "button_exit[0.5,2.9;3.4,0.8;cancel;", core.formspec_escape(S("Cancel")), "]",
        "button[4.1,2.9;3.4,0.8;save;", core.formspec_escape(S("Save")), "]",
    }))
end

function car:get_staticdata()
    return core.serialize({plate = self.plate, paint = self.paint})
end

-- The car as an item, which keeps the paint and the plate
function car:get_item()
    local stack = ItemStack("d240z:car")
    local meta = stack:get_meta()
    local description = S("240Z")
    if self.paint then
        meta:set_string("paint", self.paint)
        meta:set_string("inventory_image", paint.get_item_texture(self.paint))
        description = description .. "\n"
            .. S("Color: @1", paint.get_description(self.paint))
    end
    if self.plate then
        meta:set_string("plate", self.plate)
        description = description .. "\n" .. S("Plate: @1", self.plate)
    end
    if self.paint or self.plate then
        meta:set_string("description", description)
    end
    return stack
end

function car:stop_engine_sound(fade_time)
    if self.engine_sound then
        core.sound_fade(self.engine_sound.handle, self.engine_sound.gain / fade_time, 0)
        self.engine_sound = nil
    end
end

-- Replaces the engine sound with a short crossfade
-- name: key of ENGINE_GLIDES or ENGINE_LOOPS, or "start"
-- rpm: engine speed to start at
function car:play_engine_sound(name, rpm, gain)
    local object = self:get_body()
    if not object then
        return
    end
    local sound = {name = name, gain = gain, age = 0, rpm = rpm}
    local spec = {
        object = object,
        gain = gain,
        fade = gain / 0.08,
        max_hear_distance = HEAR_DISTANCE,
    }
    local glide = ENGINE_GLIDES[name]
    if glide then
        local position = (rpm - glide.from) / (glide.to - glide.from)
        sound.start = math.max(0, math.min(1, position)) * glide.time
        spec.start_time = sound.start
    elseif ENGINE_LOOPS[name] then
        spec.loop = true
        spec.pitch = rpm / ENGINE_LOOPS[name]
    end
    -- The old sound fades slower than the new one, so there is no gap
    self:stop_engine_sound(0.14)
    sound.handle = core.sound_play("d240z_engine_" .. name, spec)
    self.engine_sound = sound
end

-- Returns the engine speed that is heard now, and whether it stays there
function car:get_heard_rpm()
    local sound = self.engine_sound
    local glide = ENGINE_GLIDES[sound.name]
    if not glide then
        return sound.rpm, true
    end
    local position = math.min(1, (sound.start + sound.age) / glide.time)
    return glide.from + (glide.to - glide.from) * position, position == 1
end

function car:set_engine(enabled)
    if enabled == self.engine_on then
        return
    end
    self.engine_on = enabled
    self.engine_time = 0
    self.engine_state = nil
    self.rpm = IDLE_RPM
    self.gear = 1
    if enabled then
        self:play_engine_sound("start", IDLE_RPM, ENGINE_GAIN)
        return
    end
    self:stop_engine_sound(0.2)
    local object = self:get_body()
    if object then
        core.sound_play("d240z_engine_stop", {
            object = object,
            gain = ENGINE_GAIN_COASTING,
            fade = ENGINE_GAIN_COASTING / 0.08,
            max_hear_distance = HEAR_DISTANCE,
        }, true)
    end
end

-- Turns the engine on or off as the driver wants.
-- speed: forward speed
-- Returns the controls without the throttle if the engine cannot move the car
function car:update_engine(dtime, controls, speed)
    if next(self.seats) then
        self.empty_time = 0
    else
        self.empty_time = self.empty_time + dtime
        if self.empty_time > ENGINE_EMPTY_TIME then
            self:set_engine(false)
        end
    end

    -- Against the direction of travel these keys are the brakes
    local forward = controls.up and not controls.down and speed > -0.5
    local backward = controls.down and not controls.up and speed < 0.5
    if controls.toggle_engine then
        self:set_engine(not self.engine_on)
        -- Do not start it again because of a key that is still held
        self.throttle_blocked = not self.engine_on
    elseif not controls.up and not controls.down then
        self.throttle_blocked = false
    elseif (forward or backward) and not controls.jump and not self.throttle_blocked then
        self:set_engine(true)
    end

    if self.engine_on then
        self.engine_time = self.engine_time + dtime
        if self.engine_time >= ENGINE_START_TIME then
            return controls
        end
    end
    controls = table.copy(controls)
    if speed > -0.5 then
        controls.up = false
    end
    if speed < 0.5 then
        controls.down = false
    end
    return controls
end

-- forward: forward speed
local function is_braking(controls, forward)
    return controls.jump
        or controls.up and forward < -0.5
        or controls.down and forward > 0.5
        or false
end

-- forward: forward speed
function car:is_reversing(forward)
    return self.engine_on and not self.drift_time and forward < -0.5
end

-- Plays the engine at the speed and throttle the car is driven with
function car:update_engine_sound(dtime, controls)
    if not self.engine_on then
        return
    end

    local velocity = self.object:get_velocity()
    local speed = math.hypot(velocity.x, velocity.z)
    local forward = vector.dot(velocity, core.yaw_to_dir(self.object:get_yaw()))
    local throttle = controls.up ~= controls.down and not controls.jump
    local braking = is_braking(controls, forward)
    if braking then
        throttle = false
    end

    while self.gear < #GEARS and speed > GEARS[self.gear] do
        self.gear = self.gear + 1
    end
    -- Without throttle the car just slows down in gear
    while self.gear > 1 and (throttle or speed < 1)
            and speed < GEARS[self.gear - 1] * SHIFT_DOWN do
        self.gear = self.gear - 1
    end
    local rpm = REDLINE_RPM * speed / GEARS[self.gear]
    if self.gear == 1 then
        -- The clutch slips, so the engine speeds up evenly from idling
        rpm = IDLE_RPM + (REDLINE_RPM - IDLE_RPM) * speed / GEARS[1]
    end
    self.rpm = math.max(IDLE_RPM, math.min(REDLINE_RPM, rpm))

    local sound = self.engine_sound
    local heard_rpm, steady = self.rpm, true
    if sound then
        sound.age = sound.age + dtime
        heard_rpm, steady = self:get_heard_rpm()
    end

    -- What the engine does. If the car does not speed up as it should, like
    -- against a wall, it is "steady" until the driver does something else.
    local state
    local gain = ENGINE_GAIN
    if self.drift_time and controls.up then
        state = "drift"
        self.rpm = DRIFT_RPM -- the wheels spin
    elseif throttle then
        local top_speed = controls.up and MAX_SPEED or MAX_REVERSE
        state = speed < top_speed * 0.98 and "pull_" .. self.gear or "top_speed"
    else
        gain = ENGINE_GAIN_COASTING
        -- Once down to idling it stays there, even if the car still rolls
        if self.engine_state == "idle" or (steady and heard_rpm < IDLE_RPM * 1.1) then
            state = "idle"
        else
            state = braking and "brake" or "coast_" .. self.gear
        end
    end

    local changed = state ~= self.engine_state
    if changed then
        self.engine_state = state
        self.engine_steady = not ENGINE_GLIDES[state]
    elseif not self.engine_steady and throttle and sound
            and sound.age > ENGINE_SOUND_INTERVAL
            and (math.abs(heard_rpm / self.rpm - 1) > RPM_TOLERANCE
                -- or the recording is about to end
                or sound.start + sound.age > ENGINE_GLIDES[sound.name].time + 0.8) then
        self.engine_steady = true
        changed = true
    end

    if not self.engine_steady then
        if changed then
            -- Slowing down goes on from what was heard, also when it was not exact
            self:play_engine_sound(state, throttle and self.rpm or heard_rpm, gain)
        end
        return
    end
    if state == "idle" and sound and sound.name == "start" then
        if sound.age < ENGINE_START_LENGTH then
            return
        end
        changed = true
    end
    local wanted_rpm = self.rpm
    if throttle and state ~= "drift" then
        wanted_rpm = math.max(STALLED_RPM, wanted_rpm)
    elseif state == "idle" then
        wanted_rpm = IDLE_RPM
    end
    if changed or not sound or sound.age > ENGINE_SOUND_REFRESH
            or (sound.age > ENGINE_SOUND_INTERVAL
                and math.abs(heard_rpm / wanted_rpm - 1) > RPM_TOLERANCE) then
        self:play_engine_sound(wanted_rpm < 1900 and "idle" or "cruise", wanted_rpm, gain)
    end
end

-- Turns the squealing of the tyres on or off
function car:set_screech(enabled)
    if enabled == (self.screech ~= nil) then
        return
    end
    if not enabled then
        core.sound_fade(self.screech, SCREECH_GAIN / 0.3, 0)
        self.screech = nil
        return
    end
    local object = self:get_body()
    if object then
        self.screech = core.sound_play("d240z_screech", {
            object = object,
            gain = SCREECH_GAIN,
            pitch = 0.94 + math.random() * 0.12,
            fade = SCREECH_GAIN / 0.15,
            loop = true,
            max_hear_distance = HEAR_DISTANCE,
        })
    end
end

-- Turns the horn on or off
function car:set_horn(enabled)
    if enabled == (self.horn ~= nil) then
        return
    end
    if not enabled then
        core.sound_fade(self.horn, HORN_GAIN / 0.06, 0)
        self.horn = nil
        return
    end
    local object = self:get_body()
    if object then
        self.horn = core.sound_play("d240z_horn", {
            object = object,
            gain = HORN_GAIN,
            fade = HORN_GAIN / 0.03,
            loop = true,
            max_hear_distance = HEAR_DISTANCE,
        })
    end
end

-- Turns the smoke from the rear tyres on or off
function car:set_smoke(enabled)
    if enabled == (self.smoke ~= nil) then
        return
    end
    if not enabled then
        for _, id in ipairs(self.smoke) do
            core.delete_particlespawner(id)
        end
        self.smoke = nil
        return
    end
    local object = self:get_body()
    if not object then
        return
    end
    self.smoke = {}
    for _, x in ipairs({-0.58, 0.58}) do
        table.insert(self.smoke, core.add_particlespawner({
            amount = 90,
            time = 0, -- until deleted
            attached = object,
            pos = {
                min = vector.new(x - 0.1, 0.05, -1.2),
                max = vector.new(x + 0.1, 0.2, -1),
            },
            vel = {min = vector.new(-0.4, 0.3, -0.4), max = vector.new(0.4, 0.9, 0.4)},
            exptime = {min = 0.7, max = 1.4},
            size = {min = 7, max = 12},
            texture = {
                name = "d240z_smoke.png",
                alpha_tween = {0.8, 0},
                scale_tween = {0.5, 2},
            },
        }))
    end
end

-- Makes the visible model follow the physics
-- speed: forward speed in nodes/s
-- turn_rate: how fast the direction of travel changes, in rad/s
function car:update_body(speed, turn_rate)
    local object = self:get_body()
    if not object then
        return
    end
    object:move_to(self.object:get_pos(), true)
    -- Keeps clients moving it evenly when updates arrive early or late.
    -- The acceleration is the centripetal one, it bends the path into a curve.
    local velocity = self.object:get_velocity()
    object:set_velocity(velocity)
    object:set_acceleration(vector.new(-velocity.z * turn_rate, 0, velocity.x * turn_rate))
    object:set_yaw(self.object:get_yaw())

    -- One loop of the animation is one turn of the wheels
    -- Realistic at low speed, levels off towards the maximum
    local roll = MAX_SHOWN_ROLL * math.tanh(speed / WHEEL_CIRCUMFERENCE / MAX_SHOWN_ROLL)
    if math.abs(roll - self.shown_roll) > 0.05
            or (roll == 0 and self.shown_roll ~= 0) then
        self.shown_roll = roll
        object:update_animation("roll", {speed = roll})
    end

    if self.steer ~= self.shown_steer then
        self.shown_steer = self.steer
        local wheels = {rotation = {
            -- glTF axes are right-handed, so yaw is the other way round here
            vec = vector.new(0, -self.steer * WHEEL_STEER_ANGLE, 0),
            interpolation = 0.1,
        }}
        object:set_bone_override("steer_fl", wheels)
        object:set_bone_override("steer_fr", wheels)
        object:set_bone_override("steering_wheel", {rotation = {
            vec = vector.new(0, 0, self.steer * STEERING_WHEEL_ANGLE),
            interpolation = 0.1,
        }})
    end
end

function car:remove_gauges()
    if self.gauges then
        self.gauges:remove()
        self.gauges = nil
    end
end

function car:get_gauges()
    local body_object = self:get_body()
    local object = self.gauges
    if object and body_object and object:get_attach() == body_object then
        return object
    end
    self:remove_gauges()
    object = body_object and core.add_entity(self.object:get_pos(), "d240z:gauges")
    if object then
        object:set_attach(body_object, "", GAUGES_POS, vector.zero())
        self.gauges = object
        self.gauges_time = GAUGES_INTERVAL -- update them right away
        self.gauges_observers = nil
        self.shown_gear = 0
        self.shown_needles = {}
    end
    return object
end

-- Turns a needle towards a value, given as a part of the scale
function car:show_needle(bone, value)
    value = math.max(0, math.min(1, value))
    local shown = self.shown_needles[bone]
    if shown then
        value = approach(shown, value, NEEDLE_MAX_STEP)
        -- Leave out changes that are too small to see, except for the last one to 0
        if value == shown or (math.abs(value - shown) < 0.004 and value ~= 0) then
            return
        end
    end
    self.shown_needles[bone] = value
    self.gauges:set_bone_override(bone, {rotation = {
        vec = vector.new(0, 0, NEEDLE_ANGLE * (1 - 2 * value)),
        interpolation = shown and GAUGES_INTERVAL or 0,
    }})
end

-- Shows speed, engine speed and gear to those in the car
function car:update_gauges(dtime)
    if not next(self.seats) then
        self:remove_gauges()
        return
    end
    local object = self:get_gauges()
    if not object then
        return
    end

    local observers = {}
    local names = {}
    for index in ipairs(SEATS) do
        local occupant = self.seats[index]
        if occupant then
            observers[occupant.name] = true
            names[#names + 1] = occupant.name
        end
    end
    names = table.concat(names, " ")
    if names ~= self.gauges_observers then
        self.gauges_observers = names
        object:set_observers(observers)
    end

    self.gauges_time = self.gauges_time + dtime
    if self.gauges_time < GAUGES_INTERVAL then
        return
    end
    self.gauges_time = 0

    local velocity = self.object:get_velocity()
    self:show_needle("needle_speed",
        math.hypot(velocity.x, velocity.z) * KMH_PER_SPEED / MAX_SHOWN_KMH)
    self:show_needle("needle_rpm", self.engine_on and self.rpm / MAX_SHOWN_RPM or 0)

    -- Cells of the texture: engine off, reverse, first to third gear
    local gear = 0
    if self.engine_on then
        local forward = vector.dot(velocity, core.yaw_to_dir(self.object:get_yaw()))
        gear = self:is_reversing(forward) and 1 or self.gear + 1
    end
    if gear ~= self.shown_gear then
        self.shown_gear = gear
        object:set_properties({
            textures = {
                "d240z_gauges.png",
                ("d240z_gauges_gear.png^[sheet:5x1:%d,0"):format(gear),
            },
            glow = gear > 0 and GAUGES_GLOW or 0,
        })
    end
end

function car:remove_lights()
    if self.lights then
        self.lights:remove()
        self.lights = nil
    end
end

-- Turns the brake and reverse lights on or off
function car:set_lights(brake, reverse)
    -- The body can have been replaced
    if self.lights and (not self.body or self.lights:get_attach() ~= self.body) then
        self:remove_lights()
    end
    if not self.lights then
        local body_object = (brake or reverse) and self:get_body()
        local object = body_object
            and core.add_entity(self.object:get_pos(), "d240z:lights")
        if not object then
            return
        end
        object:set_attach(body_object, "", vector.zero(), vector.zero())
        self.lights = object
        self.shown_brake = false
        self.shown_reverse = false
    end
    if brake ~= self.shown_brake or reverse ~= self.shown_reverse then
        self.shown_brake = brake
        self.shown_reverse = reverse
        self.lights:set_properties({textures = {
            brake and "d240z_light_brake.png" or "blank.png",
            reverse and "d240z_light_reverse.png" or "blank.png",
        }})
    end
end

function car:get_seat_object(index)
    local object = self.seat_objects[index]
    if not object or not object:get_pos() then
        local body_object = self:get_body()
        object = body_object
            and core.add_entity(self.object:get_pos(), "d240z:seat")
        if not object then
            return
        end
        object:get_luaentity().car = self
        object:set_attach(body_object, "", SEATS[index].pos, vector.zero())
        self.seat_objects[index] = object
    end
    return object
end

function car:on_activate(staticdata)
    -- Cars from before there were custom plates have no staticdata, and those from
    -- before there were colors have no paint in it
    local data = staticdata and staticdata ~= ""
        and core.deserialize(staticdata, true) or {}
    self.plate = data.plate and plate.normalize(data.plate) or nil
    self.paint = paint.normalize(data.paint)
    self.seats = {} -- seat index -> occupant data
    self.seat_objects = {} -- seat index -> ObjectRef
    self.hit_cooldowns = {} -- ObjectRef -> time in s until it can be hit again
    self.steer = 0 -- -1: full right, 1: full left
    self.rpm = IDLE_RPM
    self.gear = 1
    self.engine_on = false
    self.engine_time = 0 -- since it was turned on or off
    self.empty_time = 0 -- since the last occupant got out
    self.drift_time = nil -- how long the car has been drifting, nil if it is not
    self.object:set_armor_groups({immortal = 1})
    self.object:set_acceleration(vector.new(0, -GRAVITY, 0))
end

function car:find_seat(name)
    for index in ipairs(SEATS) do
        local occupant = self.seats[index]
        if occupant and occupant.name == name then
            return index
        end
    end
end

function car:enter(player)
    local index
    for i in ipairs(SEATS) do
        if not self.seats[i] then
            index = i
            break
        end
    end
    local name = player:get_player_name()
    if not index then
        core.chat_send_player(name, S("The car is full."))
        return
    end
    local seat_object = self:get_seat_object(index)
    if not seat_object then
        return
    end

    local props = player:get_properties()
    local eye_first, eye_third, eye_front = player:get_eye_offset()
    self.seats[index] = {
        name = name,
        visual_size = props.visual_size,
        eye_offset = {eye_first, eye_third, eye_front},
        sneak_held = true, -- sneak has to be released before it means "get out"
        aux1_held = true,
    }

    player:set_attach(seat_object, "", vector.zero(), vector.zero())
    if has_player_api then
        player_api.player_attached[name] = true
        player_api.set_animation(player, "sit", 30)
    end
    player:set_properties({
        visual_size = vector.multiply(props.visual_size, SEATED_SCALE),
    })
    -- The sit animation may have changed the eye height
    local eye_height = player:get_properties().eye_height * 10
    player:set_eye_offset(
        vector.new(0, EYE_HEIGHT - eye_height, 0),
        eye_third, eye_front)
    player:set_look_horizontal(self.object:get_yaw())

    -- Only explain the controls the first time a player gets in any of these cars
    local meta = player:get_meta()
    if meta:get_int("d240z:help_shown") == 0 then
        meta:set_int("d240z:help_shown", 1)
        core.chat_send_player(name, index == DRIVER
            and S("Forward/back: drive, left/right: steer, aux1 (E): engine on/off, "
                .. "jump: handbrake (drifts while steering), left click: horn, "
                .. "sneak: get out")
            or S("You are the passenger. Sneak: get out"))
    end
end

-- Undoes everything enter() changed
function car:on_leave_seat(child)
    if not child or not child:is_player() then
        return
    end
    local name = child:get_player_name()
    local index = self:find_seat(name)
    if not index then
        return
    end
    local occupant = self.seats[index]
    self.seats[index] = nil
    -- Do not run over someone who is just getting out
    self.hit_cooldowns[child] = HIT_COOLDOWN

    child:set_properties({visual_size = occupant.visual_size})
    child:set_eye_offset(unpack(occupant.eye_offset))
    -- player_attached is nil if the player is leaving the server
    if has_player_api and player_api.player_attached[name] ~= nil then
        player_api.player_attached[name] = false
        player_api.set_animation(child, "stand", 30)
    end
end

function car:leave(player)
    local index = self:find_seat(player:get_player_name())
    if not index then
        return
    end
    local pos = find_exit(self.object:get_pos(), self.object:get_yaw(),
        SEATS[index].exit_side)
    local name = player:get_player_name()
    player:set_detach() -- cleanup happens in on_leave_seat
    -- The client ignores position changes until it has processed the detach
    core.after(0.1, function()
        local p = core.get_player_by_name(name)
        if p and not p:get_attach() then
            p:set_pos(pos)
            -- The client can miss the change of pose while it is still attached
            -- and would then keep sitting until the player walks. Send it again.
            p:set_local_animation(p:get_local_animation())
            p:set_animation(p:get_animation())
        end
    end)
end

function car:on_rightclick(clicker)
    if not clicker or not clicker:is_player() then
        return
    end
    if self:find_seat(clicker:get_player_name()) then
        self:leave(clicker)
    elseif not clicker:get_attach() then
        self:enter(clicker)
    end
end

-- Paints the car if the player holds a dye. Returns whether they do.
function car:use_dye(player)
    local stack = player:get_wielded_item()
    local is_dye, color = paint.get_dye_color(stack:get_name())
    if not is_dye then
        return false
    end
    self.dye_time = core.get_us_time()
    local name = player:get_player_name()
    if not color then
        core.chat_send_player(name, S("The car cannot be painted in this color."))
        return true
    end
    color = paint.normalize(color)
    if color ~= self.paint then -- do not waste dye on the color it already has
        self:set_paint(color)
        if not core.is_creative_enabled(name) then
            stack:take_item()
            player:set_wielded_item(stack)
        end
    end
    return true
end

-- Punching an empty car paints it when holding a dye, otherwise picks it up
function car:on_punch(puncher)
    if not puncher or not puncher:is_player() or next(self.seats) or self.removed
            or self:use_dye(puncher) then
        return true
    end
    if self.dye_time then
        local now = core.get_us_time()
        if now - self.dye_time < PAINT_PICKUP_DELAY * 1e6 then
            self.dye_time = now
            return true
        end
    end
    self.removed = true
    local inv = puncher:get_inventory()
    local item = self:get_item()
    if not core.is_creative_enabled(puncher:get_player_name())
            or not inv:contains_item("main", item,
                self.plate ~= nil or self.paint ~= nil) then
        local leftover = inv:add_item("main", item)
        if not leftover:is_empty() then
            core.add_item(self.object:get_pos(), leftover)
        end
    end
    self.object:remove()
    return true
end

function car:on_deactivate()
    for index in ipairs(SEATS) do
        local occupant = self.seats[index]
        local player = occupant and core.get_player_by_name(occupant.name)
        if player then
            player:set_detach()
        end
        if self.seat_objects[index] then
            self.seat_objects[index]:remove()
        end
    end
    self:set_smoke(false)
    self:set_screech(false)
    self:set_horn(false)
    self:stop_engine_sound(0.6)
    self:remove_gauges()
    self:remove_lights()
    if self.body then
        self.body:remove()
    end
end

-- Applies engine, brakes and friction to the forward speed
function car:get_new_speed(speed, controls, dtime)
    local node = core.get_node(vector.offset(self.object:get_pos(), 0, 0.4, 0))
    local def = core.registered_nodes[node.name]
    local in_liquid = def and def.liquidtype and def.liquidtype ~= "none"
    local max_forward = in_liquid and MAX_LIQUID_SPEED or MAX_SPEED
    local max_reverse = in_liquid and MAX_LIQUID_SPEED or MAX_REVERSE

    if controls.jump then
        return approach(speed, 0, HANDBRAKE_DECEL * dtime)
    elseif speed > max_forward or speed < -max_reverse then
        return approach(speed, 0, LIQUID_DECEL * dtime)
    elseif controls.up and not controls.down then
        return approach(speed, max_forward,
            (speed < 0 and BRAKE_DECEL or ENGINE_ACCEL) * dtime)
    elseif controls.down and not controls.up then
        return approach(speed, -max_reverse,
            (speed > 0 and BRAKE_DECEL or ENGINE_ACCEL) * dtime)
    end
    return approach(speed, 0, ROLL_DECEL * dtime)
end

-- One step of drifting.
-- speed: speed in the direction of travel
-- slip: angle from the nose to the direction of travel, positive is left
-- Returns the new speed and slip, and the yaw rate
function car:drift(speed, slip, controls, dtime)
    self.drift_time = self.drift_time + dtime

    local steering = controls.left or controls.right
    local grip = DRIFT_GRIP_RECOVER
    -- While sliding, the direction of travel lags behind the turn, so steering
    -- into the drift is steering away from the slip
    if steering and self.steer * slip <= 0 then
        grip = controls.jump and DRIFT_GRIP_HANDBRAKE or DRIFT_GRIP
    end
    local turn_rate = self.steer * DRIFT_TURN_RATE
    local new_slip = (slip - turn_rate * dtime) * math.exp(-grip * dtime)

    if controls.down and not controls.up then
        speed = approach(speed, 0, BRAKE_DECEL * dtime)
    elseif controls.jump then
        speed = approach(speed, 0, DRIFT_HANDBRAKE_DECEL * dtime)
    elseif controls.up then
        speed = approach(speed, MAX_SPEED, ENGINE_ACCEL * dtime)
    else
        speed = approach(speed, 0, ROLL_DECEL * dtime)
    end
    speed = approach(speed, 0, DRIFT_SCRUB_DECEL * math.abs(math.sin(new_slip)) * dtime)

    -- Over once the car is straight again. It can also swing past straight
    -- within a single step.
    local straight = math.abs(new_slip) < DRIFT_END_SLIP or new_slip * slip < 0
    if speed < DRIFT_MIN_SPEED / 2 or (straight and self.drift_time > DRIFT_MIN_TIME
            and not (controls.jump and steering)) then
        self.drift_time = nil
    end
    return speed, new_slip, turn_rate
end

-- Whether the car can run over an object. Its properties are checked separately,
-- because getting them is slow.
local function is_target(object)
    if object:get_attach() then
        return false -- includes everyone in the car
    end
    if object:is_player() then
        return object:get_hp() > 0 and core.settings:get_bool("enable_pvp", true)
    end
    -- Leaves out dropped items, boats, carts and other cars. Not all immortal
    -- objects though, some mobs are that and handle damage themselves.
    return (object:get_armor_groups().fleshy or 0) > 0
end

-- Hurts and pushes away whatever the car drives into. The engine does not report
-- these collisions, see collide_with_objects.
function car:hit_objects(dtime)
    for object, time in pairs(self.hit_cooldowns) do
        self.hit_cooldowns[object] = time > dtime and time - dtime or nil
    end

    local velocity = self.object:get_velocity()
    local travel = vector.new(velocity.x, 0, velocity.z)
    if vector.length(travel) < HIT_MIN_SPEED then
        return
    end
    local travel_dir = vector.normalize(travel)
    local pos = self.object:get_pos()
    local forward = core.yaw_to_dir(self.object:get_yaw())
    local occupant = self.seats[DRIVER]
    local driver = occupant and core.get_player_by_name(occupant.name)

    local objects = core.get_objects_inside_radius(pos,
        HIT_HALF_LENGTH + HIT_MAX_TARGET_RADIUS)
    for _, object in ipairs(objects) do
        -- Hitting one object can remove others
        local object_pos = not self.hit_cooldowns[object] and object:get_pos()
        local offset = object_pos and vector.subtract(object_pos, pos)
        -- How far the object is outside of the car, to the front or back and to
        -- the sides
        local along = offset and math.abs(offset.x * forward.x + offset.z * forward.z)
            - HIT_HALF_LENGTH
        local across = offset and math.abs(offset.x * forward.z - offset.z * forward.x)
            - HIT_HALF_WIDTH
        -- Most objects are ruled out here, before getting their properties
        if offset and math.max(along, across) < HIT_MAX_TARGET_RADIUS
                and is_target(object) then
            local closing_speed = vector.dot(
                vector.subtract(travel, object:get_velocity()), travel_dir)
            local props = closing_speed >= HIT_MIN_SPEED and object:get_properties()
            local box = props and props.collisionbox
            if props and (props.physical or object:is_player())
                    and math.max(along, across) < (box[4] - box[1]) / 2
                    and offset.y + box[2] < HIT_HEIGHT and offset.y + box[5] > 0 then
                self.hit_cooldowns[object] = HIT_COOLDOWN
                local damage = math.ceil((closing_speed - HIT_MIN_SPEED) * HIT_DAMAGE)
                object:punch(driver or self.object, 1, {
                    full_punch_interval = 1,
                    damage_groups = {fleshy = damage},
                }, travel_dir)
                if object:is_valid() then
                    local push = vector.multiply(travel_dir, closing_speed * HIT_KNOCKBACK)
                    push.y = HIT_LIFT
                    object:add_velocity(push)
                end
                velocity.x = velocity.x * (1 - HIT_SLOWDOWN)
                velocity.z = velocity.z * (1 - HIT_SLOWDOWN)
                self.object:set_velocity(velocity)
            end
        end
    end
end

function car:on_step(dtime, moveresult)
    local controls = {}
    for index in ipairs(SEATS) do
        local occupant = self.seats[index]
        local player = occupant and core.get_player_by_name(occupant.name)
        if player then
            local ctrl = player:get_player_control()
            if ctrl.sneak and not occupant.sneak_held then
                self:leave(player)
            else
                occupant.sneak_held = ctrl.sneak
                if index == DRIVER then
                    controls = ctrl
                    controls.toggle_engine = ctrl.aux1 and not occupant.aux1_held
                end
                occupant.aux1_held = ctrl.aux1
            end
        end
    end

    self.steer = approach(self.steer,
        (controls.left and 1 or 0) - (controls.right and 1 or 0),
        STEER_SPEED * dtime)

    local yaw = self.object:get_yaw()
    local velocity = self.object:get_velocity()
    -- Taken from the real velocity, so hitting a wall costs speed
    local speed = vector.dot(velocity, core.yaw_to_dir(yaw))
    local path_rate = 0 -- how fast the direction of travel changes, in rad/s
    local sliding = false
    controls = self:update_engine(dtime, controls, speed)

    -- Steering and brakes need grip. Off the ground the car just keeps going.
    if moveresult and moveresult.touching_ground then
        if not self.drift_time and controls.jump and speed > DRIFT_MIN_SPEED
                and (controls.left or controls.right) then
            self.drift_time = 0
        end

        local turn_rate
        local slip = 0
        if self.drift_time then
            local forward = core.yaw_to_dir(yaw)
            local sideways = vector.dot(velocity, vector.new(-forward.z, 0, forward.x))
            local old_slip = math.atan2(sideways, speed)
            local travel_speed
            travel_speed, slip, turn_rate = self:drift(
                math.hypot(speed, sideways), old_slip, controls, dtime)
            path_rate = turn_rate + (slip - old_slip) / dtime
            sliding = math.abs(slip) > SMOKE_MIN_SLIP
            speed = travel_speed
        else
            speed = self:get_new_speed(speed, controls, dtime)
            -- The sign of speed makes steering work the right way round in reverse
            turn_rate = self.steer * math.max(-MAX_TURN_RATE,
                math.min(MAX_TURN_RATE, speed * TURN_PER_SPEED))
            path_rate = turn_rate
        end

        if turn_rate ~= 0 then
            yaw = yaw + turn_rate * dtime
            self.object:set_yaw(yaw)
        end
        local new_velocity = vector.multiply(core.yaw_to_dir(yaw + slip), speed)
        new_velocity.y = velocity.y
        self.object:set_velocity(new_velocity)
        speed = speed * math.cos(slip) -- the wheels only roll forward
    end

    self:hit_objects(dtime)
    self:set_smoke(sliding)
    self:set_screech(sliding)
    self:set_horn(controls.dig == true)
    self:update_engine_sound(dtime, controls)
    self:update_body(speed, path_rate)
    self:set_lights(is_braking(controls, speed), self:is_reversing(speed))
    self:update_gauges(dtime)
end

core.register_entity("d240z:car", car)

-- Returns the car the player is driving, if any
local function get_driven_car(player)
    local parent = player:get_attach()
    local entity = parent and parent:get_luaentity()
    if entity and entity.name == "d240z:seat" and entity.car
            and entity.car:find_seat(player:get_player_name()) == DRIVER then
        return entity.car
    end
end

-- Getting out leaves the engine on, but not leaving the server
core.register_on_leaveplayer(function(player)
    plate_forms[player:get_player_name()] = nil
    local driven = get_driven_car(player)
    if driven then
        driven:set_engine(false)
    end
end)

core.register_on_player_receive_fields(function(player, formname, fields)
    if formname ~= PLATE_FORM then
        return false
    end
    local name = player:get_player_name()
    local edited = plate_forms[name]
    if not edited then
        return true
    end
    if fields.quit or fields.cancel then
        plate_forms[name] = nil
        return true
    end
    if not fields.plate or not (fields.save or fields.key_enter_field == "plate") then
        return true
    end

    -- Someone may have got in or picked up the car in the meantime
    if not edited:can_edit_plate(player) then
        plate_forms[name] = nil
        core.close_formspec(name, PLATE_FORM)
        core.chat_send_player(name, S("The license plate cannot be changed right now."))
        return true
    end
    local text, problem
    if fields.plate:trim() ~= "" then
        text, problem = plate.normalize(fields.plate)
    end
    if problem then
        edited:show_plate_form(name, fields.plate, problem)
        return true
    end
    edited:set_plate(text)
    plate_forms[name] = nil
    core.close_formspec(name, PLATE_FORM)
    return true
end)

core.register_on_dieplayer(function(player)
    local parent = player:get_attach()
    local entity = parent and parent:get_luaentity()
    if entity and entity.name == "d240z:seat" then
        player:set_detach()
    end
end)

core.register_craftitem("d240z:car", {
    description = S("240Z"),
    inventory_image = "d240z_inventory.png",
    stack_max = 1,

    on_place = function(itemstack, placer, pointed_thing)
        if pointed_thing.type ~= "node" then
            return itemstack
        end
        local is_player = placer and placer:is_player()
        local node = core.get_node(pointed_thing.under)
        local def = core.registered_nodes[node.name]
        if def and def.on_rightclick
                and not (is_player and placer:get_player_control().sneak) then
            return def.on_rightclick(pointed_thing.under, node, placer,
                itemstack, pointed_thing) or itemstack
        end

        local pos = vector.offset(pointed_thing.above, 0, -0.45, 0)
        local object = core.add_entity(pos, "d240z:car")
        if object then
            local meta = itemstack:get_meta()
            local entity = object:get_luaentity()
            entity:set_plate(plate.normalize(meta:get_string("plate")))
            entity:set_paint(paint.normalize(meta:get_string("paint")))
            local name = is_player and placer:get_player_name() or ""
            if is_player then
                object:set_yaw(placer:get_look_horizontal())
            end
            if not core.is_creative_enabled(name) then
                itemstack:take_item()
            end
        end
        return itemstack
    end,
})
