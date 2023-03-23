minetest.register_entity("d240z:car", {
    initial_properties = {
        visual = "mesh",
        mesh = "d240z.obj",
        physical = true,
        --visual_size = vector.new(10, 10, 10),
        textures = {
            "baseColor.png",
            "material_2_baseColor.png",
            "material_1_baseColor.png",
            "material_4_baseColor.png"
        },
        collisionbox = {-0.75, 0, -1, 0.75, 1.25, 2.5},
        selectionbox = {-0.75, 0, -1, 0.75, 1.25, 2.5, rotate = true},
    },
    on_activate = function(self, staticdata, dtime_s)
        self.object:add_velocity(vector.new(0,-1,0)) --gravity
    end,
})