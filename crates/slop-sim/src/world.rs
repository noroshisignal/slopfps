//! Visual construction: maps, jump pads, pickups, operator models and the first-person weapon.

use crate::math::{hex_linear, v3, Vec3, PI};
use crate::mesh;
use crate::physics::{Obstacle, Platform};
use crate::render::Renderer;
use crate::scene::{Material, MeshId, NodeId, PointLight, Scene};

pub fn rand() -> f32 {
    js_sys::Math::random() as f32
}

pub fn rand_range(a: f32, b: f32) -> f32 {
    a + rand() * (b - a)
}

pub struct Builder<'a> {
    pub r: &'a mut Renderer,
    pub s: &'a mut Scene,
}

impl Builder<'_> {
    pub fn box_m(&mut self, w: f32, h: f32, d: f32) -> MeshId {
        self.r.mesh(&format!("box:{w}:{h}:{d}"), || mesh::box_mesh(w, h, d))
    }
    pub fn plane_m(&mut self, w: f32, h: f32) -> MeshId {
        self.r.mesh(&format!("plane:{w}:{h}"), || mesh::plane_mesh(w, h))
    }
    pub fn cyl_m(&mut self, rt: f32, rb: f32, h: f32, seg: u32) -> MeshId {
        self.r.mesh(&format!("cyl:{rt}:{rb}:{h}:{seg}"), || mesh::cylinder_mesh(rt, rb, h, seg, false))
    }
    pub fn open_cyl_m(&mut self, rt: f32, rb: f32, h: f32, seg: u32) -> MeshId {
        self.r.mesh(&format!("ocyl:{rt}:{rb}:{h}:{seg}"), || mesh::cylinder_mesh(rt, rb, h, seg, true))
    }
    pub fn cone_m(&mut self, r: f32, h: f32, seg: u32) -> MeshId {
        self.r.mesh(&format!("cone:{r}:{h}:{seg}"), || mesh::cone_mesh(r, h, seg))
    }
    pub fn sphere_m(&mut self, r: f32, ws: u32, hs: u32) -> MeshId {
        self.r.mesh(&format!("sph:{r}:{ws}:{hs}"), || mesh::sphere_mesh(r, ws, hs))
    }
    pub fn capsule_m(&mut self, r: f32, l: f32, cs: u32, rs: u32) -> MeshId {
        self.r.mesh(&format!("cap:{r}:{l}:{cs}:{rs}"), || mesh::capsule_mesh(r, l, cs, rs))
    }
    pub fn torus_m(&mut self, r: f32, t: f32, rs: u32, ts: u32) -> MeshId {
        self.r.mesh(&format!("tor:{r}:{t}:{rs}:{ts}"), || mesh::torus_mesh(r, t, rs, ts))
    }
    pub fn octa_m(&mut self, r: f32, d: u32) -> MeshId {
        self.r.mesh(&format!("oct:{r}:{d}"), || mesh::octahedron_mesh(r, d))
    }
    pub fn ico_m(&mut self, r: f32, d: u32) -> MeshId {
        self.r.mesh(&format!("ico:{r}:{d}"), || mesh::icosahedron_mesh(r, d))
    }

    pub fn place(&mut self, parent: Option<NodeId>, m: MeshId, mat: Material, pos: Vec3, rot: Vec3) -> NodeId {
        let n = self.s.mesh(parent, m, mat);
        self.s.set_pos(n, pos).set_rot(n, rot.x, rot.y, rot.z);
        n
    }
}

/// Standard material shortcut matching the original `mat(color, emissive, rough, metal)`.
pub fn mat(color: u32, emissive: u32, rough: f32, metal: f32) -> Material {
    Material::standard(color, emissive, rough, metal)
}

pub struct JumpPad {
    pub x: f32,
    pub z: f32,
    pub yaw: f32,
    pub color: u32,
    pub ring: NodeId,
    pub ring_spin: f32,
}

pub struct Pickup {
    pub x: f32,
    pub z: f32,
    pub kind: &'static str,
    pub group: NodeId,
    pub core: NodeId,
    pub ring: NodeId,
    pub spin: f32,
    pub core_spin: f32,
    pub ring_spin: f32,
    pub active: bool,
    pub respawn: f32,
}

pub struct MapBuild {
    pub root: NodeId,
    pub obstacles: Vec<Obstacle>,
    pub platforms: Vec<Platform>,
    pub jump_pads: Vec<JumpPad>,
    pub pickups: Vec<Pickup>,
    pub grid: Option<usize>,
    pub background: u32,
    pub fog: u32,
    pub stage_scale: f32,
}

struct MapCtx<'a, 'b> {
    b: &'a mut Builder<'b>,
    root: NodeId,
    obstacles: Vec<Obstacle>,
    platforms: Vec<Platform>,
    jump_pads: Vec<JumpPad>,
    pickups: Vec<Pickup>,
}

impl MapCtx<'_, '_> {
    #[allow(clippy::too_many_arguments)]
    fn add_box(&mut self, x: f32, y: f32, z: f32, w: f32, h: f32, d: f32, material: Material, collide: bool) -> NodeId {
        let m = self.b.box_m(w, h, d);
        let n = self.b.place(Some(self.root), m, material, v3(x, y, z), Vec3::ZERO);
        if collide {
            let o = Obstacle {
                min_x: x - w / 2.0,
                max_x: x + w / 2.0,
                min_z: z - d / 2.0,
                max_z: z + d / 2.0,
                min_y: y - h / 2.0,
                max_y: y + h / 2.0,
                blocks_shots: true,
            };
            self.obstacles.push(o);
            if h >= 1.2 {
                self.platforms.push(Platform { min_x: o.min_x, max_x: o.max_x, min_z: o.min_z, max_z: o.max_z, top: o.max_y });
            }
        }
        n
    }

    fn ground(&mut self, size: f32, material: Material, pos: Vec3) {
        let m = self.b.plane_m(size, size);
        self.b.place(Some(self.root), m, material, pos, v3(-PI / 2.0, 0.0, 0.0));
    }

    fn add_tree(&mut self, x: f32, z: f32, scale: f32) {
        let g = self.b.s.group(Some(self.root));
        self.b.s.set_pos(g, v3(x, 0.0, z));
        let trunk = self.b.cyl_m(0.22 * scale, 0.42 * scale, 3.3 * scale, 7);
        self.b.place(Some(g), trunk, mat(0x57402b, 0x24170c, 0.95, 0.12), v3(0.0, 1.65 * scale, 0.0), Vec3::ZERO);
        for i in 0..5 {
            let r = (1.05 + rand() * 0.25) * scale;
            let leaf = self.b.ico_m((r * 100.0).round() / 100.0, 1);
            let color = if i % 2 == 1 { 0x285b39 } else { 0x377648 };
            let n = self.b.place(
                Some(g),
                leaf,
                mat(color, 0x102a14, 0.94, 0.12),
                v3(
                    rand_range(-0.65, 0.65) * scale,
                    3.05 * scale + rand_range(-0.3, 0.8) * scale,
                    rand_range(-0.65, 0.65) * scale,
                ),
                Vec3::ZERO,
            );
            self.b.s.set_scale(n, v3(1.25, 0.78, 1.0));
        }
        self.obstacles.push(Obstacle {
            min_x: x - 0.48 * scale,
            max_x: x + 0.48 * scale,
            min_z: z - 0.48 * scale,
            max_z: z + 0.48 * scale,
            min_y: 0.0,
            max_y: 3.3 * scale,
            blocks_shots: false,
        });
    }

    fn add_jump_pad(&mut self, x: f32, z: f32, yaw: f32, color: u32) {
        let g = self.b.s.group(Some(self.root));
        self.b.s.set_pos(g, v3(x, 0.04, z)).set_rot(g, 0.0, yaw, 0.0);
        let frame = mat(0x14243a, 0x062e46, 0.38, 0.68);
        let top = mat(0x203e55, color, 0.28, 0.52);
        let ramp = 0.14;
        let m = self.b.box_m(6.2, 0.42, 8.2);
        self.b.place(Some(g), m, frame, v3(0.0, 0.4, 0.0), v3(ramp, 0.0, 0.0));
        let m = self.b.box_m(5.7, 0.09, 7.7);
        self.b.place(Some(g), m, top, v3(0.0, 0.65, 0.0), v3(ramp, 0.0, 0.0));
        let edge = Material::basic(color).transparent(0.95);
        let rail = self.b.box_m(0.09, 0.12, 7.35);
        for side in [-1.0, 1.0] {
            self.b.place(Some(g), rail, edge, v3(side * 2.78, 0.72, 0.0), v3(ramp, 0.0, 0.0));
        }
        let arrow = self.b.box_m(1.18, 0.075, 0.16);
        for i in 0..3 {
            let zp = 1.7 - i as f32 * 1.65;
            for side in [-1.0, 1.0] {
                self.b.place(
                    Some(g),
                    arrow,
                    edge,
                    v3(side * 0.43, 0.77 - ramp.sin() * zp, zp),
                    v3(ramp, side * 0.62, 0.0),
                );
            }
        }
        let tor = self.b.torus_m(2.05, 0.055, 6, 32);
        let ring = self.b.place(Some(g), tor, edge, v3(0.0, 0.77, 0.0), v3(-PI / 2.0, 0.0, 0.0));
        self.jump_pads.push(JumpPad { x, z, yaw, color, ring, ring_spin: 0.0 });
    }

    fn build_pickups(&mut self, map: &str) {
        let defs: [(f32, f32, &'static str, u32); 8] = if map == "jungle" {
            [
                (-29.0, -10.0, "ammo", 0x55efff),
                (29.0, 10.0, "ammo", 0x55efff),
                (-12.0, 30.0, "overdrive", 0xc8ff59),
                (12.0, -30.0, "overdrive", 0xc8ff59),
                (-40.0, 0.0, "shield", 0xff4ca5),
                (40.0, 0.0, "shield", 0xff4ca5),
                (-28.0, 32.0, "repair", 0x62ffb8),
                (28.0, -32.0, "repair", 0x62ffb8),
            ]
        } else {
            [
                (-27.0, -8.0, "ammo", 0x55efff),
                (27.0, 8.0, "ammo", 0x55efff),
                (-8.0, 27.0, "overdrive", 0xc8ff59),
                (8.0, -27.0, "overdrive", 0xc8ff59),
                (-37.0, 0.0, "shield", 0xff4ca5),
                (37.0, 0.0, "shield", 0xff4ca5),
                (-22.0, 30.0, "repair", 0x62ffb8),
                (22.0, -30.0, "repair", 0x62ffb8),
            ]
        };
        for (x, z, kind, color) in defs {
            let g = self.b.s.group(Some(self.root));
            self.b.s.set_pos(g, v3(x, 0.8, z));
            let octa = self.b.octa_m(0.48, 1);
            let core = self.b.place(Some(g), octa, Material::standard_ei(color, color, 2.1, 0.25, 0.25), Vec3::ZERO, Vec3::ZERO);
            let tor = self.b.torus_m(0.72, 0.045, 7, 28);
            let ring =
                self.b.place(Some(g), tor, Material::basic(color).transparent(0.9), Vec3::ZERO, v3(PI / 2.0, 0.0, 0.0));
            let beam = self.b.open_cyl_m(0.09, 0.34, 2.8, 8);
            self.b.place(
                Some(g),
                beam,
                Material::basic(color).transparent(0.12).double_sided(),
                v3(0.0, 0.2, 0.0),
                Vec3::ZERO,
            );
            self.pickups.push(Pickup {
                x,
                z,
                kind,
                group: g,
                core,
                ring,
                spin: 0.0,
                core_spin: 0.0,
                ring_spin: 0.0,
                active: true,
                respawn: 0.0,
            });
        }
    }

    fn build_arena(&mut self) -> Option<usize> {
        self.ground(110.0, mat(0x101a2b, 0x071020, 0.88, 0.25), v3(0.0, -0.08, 0.0));
        let grid = mesh::grid_lines(110.0, 55, hex_linear(0x1c8da7), hex_linear(0x16314a));
        let grid_id = self.b.r.upload_lines(&grid, 0.3);
        let wall = mat(0x121f35, 0x071d34, 0.52, 0.45);
        let trim_c = Material::basic(0x38eaff);
        let trim_p = Material::basic(0xff2b9b);
        self.add_box(0.0, 3.0, -52.0, 108.0, 6.0, 2.0, wall, true);
        self.add_box(0.0, 3.0, 52.0, 108.0, 6.0, 2.0, wall, true);
        self.add_box(-52.0, 3.0, 0.0, 2.0, 6.0, 108.0, wall, true);
        self.add_box(52.0, 3.0, 0.0, 2.0, 6.0, 108.0, wall, true);
        for i in -4i32..=4 {
            let x = i as f32 * 10.0;
            let odd = i.rem_euclid(2) == 1;
            let pillar = mat(if odd { 0x17263a } else { 0x251932 }, if odd { 0x062c4a } else { 0x390c2b }, 0.45, 0.45);
            self.add_box(x, 2.5, 0.0, 2.5, 5.0, 2.5, pillar, true);
            self.add_box(x, 5.05, 0.0, 2.7, 0.12, 2.7, if odd { trim_c } else { trim_p }, false);
            self.add_box(x, 0.08, 0.0, 3.0, 0.12, 3.0, mat(0x0a1829, 0x061f3d, 0.75, 0.12), false);
        }
        let crate1 = mat(0x26374d, 0x071a2c, 0.62, 0.42);
        let crate2 = mat(0x3a2443, 0x260a24, 0.58, 0.3);
        let islands = [
            (-18.0, -18.0, 7.0, 3.0, 5.0),
            (18.0, -18.0, 7.0, 3.0, 5.0),
            (-18.0, 18.0, 7.0, 3.0, 5.0),
            (18.0, 18.0, 7.0, 3.0, 5.0),
            (-3.0, -28.0, 12.0, 2.4, 3.0),
            (3.0, 28.0, 12.0, 2.4, 3.0),
            (-30.0, 3.0, 3.0, 2.5, 13.0),
            (30.0, -3.0, 3.0, 2.5, 13.0),
        ];
        for (i, (x, z, w, h, d)) in islands.into_iter().enumerate() {
            self.add_box(x, h / 2.0, z, w, h, d, if i % 2 == 1 { crate2 } else { crate1 }, true);
        }
        let lows = [(-34.0, -25.0), (34.0, -25.0), (-34.0, 25.0), (34.0, 25.0), (-8.0, -8.0), (8.0, 8.0), (-8.0, 8.0), (8.0, -8.0)];
        for (i, (x, z)) in lows.into_iter().enumerate() {
            self.add_box(x, 0.85, z, 3.2, 1.7, 3.2, if i % 2 == 1 { crate1 } else { crate2 }, true);
        }
        // Rooftop structures: their roofs are registered as walkable surfaces for jetpack landings.
        let tower = mat(0x26384d, 0x0b3550, 0.42, 0.62);
        let glass = Material::basic(0x59eaff).transparent(0.72);
        for (x, z) in [(-29.0, -28.0), (29.0, -28.0), (-29.0, 28.0), (29.0, 28.0)] {
            self.add_box(x, 4.5, z, 10.0, 9.0, 10.0, tower, true);
            let band = self.b.box_m(10.05, 0.34, 0.055);
            let side_band = self.b.box_m(0.055, 0.34, 10.05);
            for side in [-1.0, 1.0] {
                self.b.place(Some(self.root), band, glass, v3(x, 4.4, z + side * 5.03), Vec3::ZERO);
                self.b.place(Some(self.root), side_band, glass, v3(x + side * 5.03, 4.4, z), Vec3::ZERO);
            }
            let mark = self.b.box_m(3.2, 0.08, 3.2);
            self.b.place(Some(self.root), mark, Material::basic(0x7dffbd), v3(x, 9.06, z), Vec3::ZERO);
        }
        // Neon perimeter strips and pylons.
        for s in [-1.0, 1.0] {
            let line = self.b.box_m(100.0, 0.07, 0.12);
            self.b.place(Some(self.root), line, trim_c, v3(0.0, 0.12, s * 49.0), Vec3::ZERO);
            let side = self.b.box_m(0.12, 0.07, 100.0);
            self.b.place(Some(self.root), side, trim_p, v3(s * 49.0, 0.12, 0.0), Vec3::ZERO);
        }
        let pylon = self.b.cyl_m(0.22, 0.36, 7.0, 6);
        for i in 0..16 {
            let a = i as f32 * PI / 8.0;
            let odd = i % 2 == 1;
            let m = mat(if odd { 0x16394b } else { 0x3a1638 }, if odd { 0x00dfff } else { 0xff168c }, 0.75, 0.12);
            self.b.place(Some(self.root), pylon, m, v3(a.cos() * 45.0, 3.5, a.sin() * 45.0), Vec3::ZERO);
        }
        self.add_jump_pad(-39.0, -37.0, -3.0 * PI / 4.0, 0x43efff);
        self.add_jump_pad(39.0, -37.0, 3.0 * PI / 4.0, 0xff4aa8);
        self.add_jump_pad(-39.0, 37.0, -PI / 4.0, 0xff4aa8);
        self.add_jump_pad(39.0, 37.0, PI / 4.0, 0x43efff);
        self.add_jump_pad(0.0, -42.0, PI, 0xb7ff58);
        self.build_pickups("arena");
        Some(grid_id)
    }

    fn build_jungle(&mut self) {
        self.ground(112.0, mat(0x315d38, 0x102718, 0.98, 0.12), v3(0.0, -0.12, 0.0));
        let path = self.b.plane_m(17.0, 112.0);
        self.b.place(Some(self.root), path, mat(0x98734c, 0x392819, 0.95, 0.12), v3(0.0, -0.07, 0.0), v3(-PI / 2.0, 0.0, 0.0));
        let river = self.b.plane_m(13.0, 112.0);
        let water = Material::standard_ei(0x1c8f9b, 0x064653, 1.0, 0.18, 0.45).transparent(0.88);
        self.b.place(Some(self.root), river, water, v3(23.0, -0.06, 0.0), v3(-PI / 2.0, 0.0, 0.0));
        let rock = mat(0x53634b, 0x17251a, 0.95, 0.12);
        let ruin = mat(0x726d55, 0x29291c, 0.92, 0.12);
        let wood = mat(0x543b27, 0x1c1008, 0.96, 0.12);
        let blocks = [
            (-22.0, -24.0, 10.0, 4.0, 5.0),
            (22.0, -24.0, 8.0, 5.0, 5.0),
            (-22.0, 24.0, 9.0, 4.0, 5.0),
            (22.0, 24.0, 9.0, 4.0, 5.0),
            (-38.0, 0.0, 4.0, 7.0, 12.0),
            (38.0, 0.0, 4.0, 7.0, 12.0),
            (-7.0, -35.0, 9.0, 3.0, 3.0),
            (7.0, 35.0, 9.0, 3.0, 3.0),
        ];
        for (i, (x, z, w, h, d)) in blocks.into_iter().enumerate() {
            self.add_box(x, h / 2.0, z, w, h, d, if i % 2 == 1 { rock } else { ruin }, true);
        }
        for _ in 0..44 {
            let x = rand_range(-47.0, 47.0);
            let z = rand_range(-47.0, 47.0);
            if (x.abs() < 13.0 && z.abs() < 14.0) || (x - 23.0).abs() < 9.0 {
                continue;
            }
            self.add_tree(x, z, rand_range(0.78, 1.35));
        }
        for x in [-5.0, 5.0] {
            let bridge = self.add_box(x, 0.48, 0.0, 3.2, 0.7, 18.0, wood, false);
            self.b.s.set_rot(bridge, 0.0, 0.02, 0.0);
        }
        for x in [-34.0, 34.0] {
            self.add_box(x, 3.0, 0.0, 1.5, 6.0, 1.5, ruin, false);
            self.add_box(x, 6.0, 0.0, 8.0, 1.2, 1.5, ruin, false);
        }
        for _ in 0..9 {
            let h = (rand_range(1.4, 2.5) * 10.0).round() / 10.0;
            let cone = self.b.cone_m(0.55, h, 5);
            self.b.place(
                Some(self.root),
                cone,
                mat(0x7f9b51, 0x243812, 0.9, 0.12),
                v3(rand_range(-44.0, 44.0), 0.7, rand_range(-44.0, 44.0)),
                Vec3::ZERO,
            );
        }
        self.add_jump_pad(-43.0, -39.0, -PI / 4.0, 0xb7ff58);
        self.add_jump_pad(43.0, -39.0, PI / 4.0, 0x57f4d0);
        self.add_jump_pad(-43.0, 39.0, PI / 4.0, 0xffcf65);
        self.add_jump_pad(43.0, 39.0, -PI / 4.0, 0xb7ff58);
        self.build_pickups("jungle");
    }

    fn build_city(&mut self) {
        self.ground(112.0, mat(0x202b39, 0x080f19, 0.86, 0.35), v3(0.0, -0.1, 0.0));
        let road = mat(0x101722, 0x03070d, 0.74, 0.45);
        let buildings = [mat(0x27354a, 0x081b2c, 0.42, 0.55), mat(0x3a2c4a, 0x230b28, 0.42, 0.5), mat(0x30443e, 0x102b1c, 0.5, 0.44)];
        for i in -2i32..=2 {
            let x = i as f32 * 19.0;
            self.add_box(x, 5.0, -36.0, 11.0, 10.0, 14.0, buildings[(i + 2) as usize % 3], true);
            self.add_box(x, 7.0, 36.0, 12.0, 14.0, 15.0, buildings[(i + 4) as usize % 3], true);
        }
        self.add_box(-35.0, 0.12, 0.0, 17.0, 0.22, 112.0, road, false);
        self.add_box(35.0, 0.12, 0.0, 17.0, 0.22, 112.0, road, false);
        self.add_box(0.0, 0.12, 0.0, 14.0, 0.22, 112.0, road, false);
        for i in 0..12 {
            let x = rand_range(-45.0, 45.0);
            let z = rand_range(-45.0, 45.0);
            if x.abs() < 12.0 || z.abs() < 14.0 {
                continue;
            }
            let r1 = |a: f32, b: f32| (rand_range(a, b) * 4.0).round() / 4.0;
            let (y, w, h, d) = (r1(3.0, 7.0), r1(5.0, 9.0), r1(6.0, 14.0), r1(5.0, 9.0));
            self.add_box(x, y, z, w, h, d, buildings[i % 3], true);
        }
        let pole = self.b.cyl_m(0.08, 0.12, 5.0, 6);
        for i in 0..10 {
            let lamp = self.b.s.group(Some(self.root));
            self.b.s.set_pos(lamp, v3(if i % 2 == 1 { -15.0 } else { 15.0 }, 0.0, -42.0 + i as f32 * 9.0));
            self.b.place(Some(lamp), pole, mat(0x4c6476, 0x102a42, 0.35, 0.8), v3(0.0, 2.5, 0.0), Vec3::ZERO);
            let bulb = self.b.s.light(Some(lamp), PointLight::new(if i % 2 == 1 { 0x52eaff } else { 0xff65bc }, 5.0, 11.0));
            self.b.s.set_pos(bulb, v3(0.0, 5.0, 0.0));
        }
        self.add_jump_pad(-43.0, -42.0, -PI / 4.0, 0x57eaff);
        self.add_jump_pad(43.0, 42.0, PI / 4.0, 0xff64a6);
        self.build_pickups("city");
    }

    fn build_boundary(&mut self) {
        let glass = Material::basic(0x54eaff).transparent(0.075).double_sided().no_depth_write();
        let glow = Material::basic(0x54eaff).transparent(0.42);
        let (h, edge) = (44.0, 49.0);
        let ns = self.b.box_m(98.0, h, 0.22);
        let ew = self.b.box_m(0.22, h, 98.0);
        for (m, x, z) in [(ns, 0.0, -edge), (ns, 0.0, edge), (ew, -edge, 0.0), (ew, edge, 0.0)] {
            self.b.place(Some(self.root), m, glass, v3(x, h / 2.0, z), Vec3::ZERO);
        }
        let ns_top = self.b.box_m(98.0, 0.1, 0.16);
        let ew_top = self.b.box_m(0.16, 0.1, 98.0);
        for s in [-1.0, 1.0] {
            self.b.place(Some(self.root), ns_top, glow, v3(0.0, h, s * edge), Vec3::ZERO);
            self.b.place(Some(self.root), ew_top, glow, v3(s * edge, h, 0.0), Vec3::ZERO);
        }
    }
}

/// Builds a map under a fresh root and returns its gameplay data, already scaled to the 2x stage.
pub fn build_map(b: &mut Builder, map: &str) -> MapBuild {
    let root = b.s.group(None);
    let mut ctx =
        MapCtx { b, root, obstacles: Vec::new(), platforms: Vec::new(), jump_pads: Vec::new(), pickups: Vec::new() };
    let (background, fog, grid) = match map {
        "jungle" => {
            ctx.build_jungle();
            (0x102b27, 0x173b31, None)
        }
        "city" => {
            ctx.build_city();
            (0x0a1020, 0x101c2d, None)
        }
        _ => {
            let g = ctx.build_arena();
            (0x070b18, 0x080d1d, g)
        }
    };
    ctx.build_boundary();

    // All stages use the same 2x footprint.
    let s = 2.0;
    ctx.b.s.set_scale(root, v3(s, 1.0, s));
    for o in &mut ctx.obstacles {
        o.min_x *= s;
        o.max_x *= s;
        o.min_z *= s;
        o.max_z *= s;
    }
    for p in &mut ctx.platforms {
        p.min_x *= s;
        p.max_x *= s;
        p.min_z *= s;
        p.max_z *= s;
    }
    for p in &mut ctx.jump_pads {
        p.x *= s;
        p.z *= s;
    }
    for p in &mut ctx.pickups {
        p.x *= s;
        p.z *= s;
    }
    MapBuild {
        root,
        obstacles: ctx.obstacles,
        platforms: ctx.platforms,
        jump_pads: ctx.jump_pads,
        pickups: ctx.pickups,
        grid,
        background,
        fog,
        stage_scale: s,
    }
}

/// Articulated operator model.
pub struct Actor {
    pub root: NodeId,
    pub torso: NodeId,
    pub head_rig: NodeId,
    pub left_arm: NodeId,
    pub right_arm: NodeId,
    pub left_leg: NodeId,
    pub right_leg: NodeId,
    pub rifle: NodeId,
}

pub fn make_actor(b: &mut Builder, color: u32, accent: u32, character: &str, skin: &str) -> Actor {
    let skin_color = match skin {
        "urban" => 0x858c91,
        "jungle" => 0x4f7048,
        "carbon" => 0x343b46,
        _ => color,
    };
    let armor = mat(skin_color, skin_color, 0.46, 0.32);
    let dark = mat(0x121a2b, 0x071525, 0.5, 0.42);
    let metal = mat(0x52677d, 0x15283b, 0.34, 0.72);
    let accent_mat = Material::standard_ei(accent, accent, 1.15, 0.3, 0.35);
    let visor_mat = Material::basic(accent);
    let heavy = character == "heavy";
    let scout = character == "scout";
    let z = Vec3::ZERO;

    let root = b.s.group(None);
    let torso = b.s.group(Some(root));
    b.s.set_pos(torso, v3(0.0, 1.08, 0.0));
    let m = b.capsule_m(if heavy { 0.42 } else { 0.34 }, if heavy { 0.56 } else { 0.62 }, 5, 10);
    b.place(Some(torso), m, armor, v3(0.0, 0.02, 0.0), z);
    let m = b.box_m(if heavy { 0.84 } else { 0.68 }, 0.54, 0.39);
    b.place(Some(torso), m, dark, v3(0.0, 0.02, 0.08), z);
    let m = b.box_m(if heavy { 0.62 } else { 0.49 }, 0.3, 0.045);
    b.place(Some(torso), m, metal, v3(0.0, 0.07, 0.29), z);
    let m = b.box_m(0.22, 0.055, 0.025);
    b.place(Some(torso), m, accent_mat, v3(0.0, 0.12, 0.32), z);
    let m = b.box_m(0.68, 0.15, 0.4);
    b.place(Some(torso), m, dark, v3(0.0, -0.35, 0.0), z);
    let m = b.box_m(if heavy { 0.68 } else { 0.46 }, 0.62, 0.28);
    b.place(Some(torso), m, dark, v3(0.0, 0.02, -0.31), z);
    let pouch = b.box_m(0.17, 0.21, 0.2);
    let shoulder = b.sphere_m(if heavy { 0.25 } else { 0.19 }, 12, 10);
    let mark = b.box_m(0.16, 0.07, 0.23);
    let sx = if heavy { 0.48 } else { 0.41 };
    for side in [-1.0, 1.0] {
        b.place(Some(torso), pouch, metal, v3(side * 0.31, -0.32, 0.11), z);
        b.place(Some(torso), shoulder, armor, v3(side * sx, 0.28, 0.02), z);
        b.place(Some(torso), mark, accent_mat, v3(side * sx, 0.28, 0.12), z);
    }
    let m = b.cyl_m(0.12, 0.14, 0.18, 9);
    b.place(Some(torso), m, dark, v3(0.0, 0.43, 0.0), z);
    let head_rig = b.s.group(Some(torso));
    b.s.set_pos(head_rig, v3(0.0, 0.59, 0.0));
    let m = b.sphere_m(0.235, 14, 12);
    let head = b.place(Some(head_rig), m, mat(0x26364b, 0x0b1829, 0.36, 0.48), z, z);
    b.s.set_scale(head, v3(0.92, 1.08, 0.9));
    let m = b.sphere_m(0.27, 14, 10);
    let helmet = b.place(Some(head_rig), m, dark, v3(0.0, 0.075, 0.0), z);
    b.s.set_scale(helmet, v3(1.08, 0.72, 1.03));
    let m = b.box_m(0.44, 0.07, 0.2);
    b.place(Some(head_rig), m, metal, v3(0.0, 0.105, 0.08), z);
    let m = b.box_m(if scout { 0.43 } else { 0.37 }, 0.115, 0.045);
    b.place(Some(head_rig), m, visor_mat, v3(0.0, 0.005, 0.215), z);
    let m = b.box_m(0.08, 0.16, 0.15);
    b.place(Some(head_rig), m, metal, v3(-0.24, 0.01, 0.0), z);
    b.place(Some(head_rig), m, metal, v3(0.24, 0.01, 0.0), z);

    let left_arm = b.s.group(Some(root));
    let right_arm = b.s.group(Some(root));
    b.s.set_pos(left_arm, v3(-0.43, 1.36, 0.05));
    b.s.set_pos(right_arm, v3(0.43, 1.36, 0.05));
    let upper = b.capsule_m(0.115, 0.35, 4, 8);
    let elbow = b.sphere_m(0.115, 9, 8);
    let forearm = b.capsule_m(0.095, 0.34, 4, 8);
    let bracer = b.box_m(0.19, 0.19, 0.22);
    let glove = b.sphere_m(0.105, 9, 8);
    let wrist = b.box_m(0.13, 0.055, 0.13);
    for (side, arm) in [(-1.0, left_arm), (1.0, right_arm)] {
        b.place(Some(arm), upper, armor, v3(0.0, -0.22, 0.0), z);
        b.place(Some(arm), elbow, metal, v3(0.0, -0.43, 0.0), z);
        b.place(Some(arm), forearm, dark, v3(0.0, -0.62, 0.0), z);
        b.place(Some(arm), bracer, metal, v3(0.0, -0.63, 0.06), z);
        b.place(Some(arm), glove, mat(0x111927, 0, 0.55, 0.35), v3(0.0, -0.84, 0.075), z);
        if side > 0.0 {
            b.place(Some(arm), wrist, accent_mat, v3(0.0, -0.58, 0.13), z);
        }
    }

    let left_leg = b.s.group(Some(root));
    let right_leg = b.s.group(Some(root));
    b.s.set_pos(left_leg, v3(-0.2, 1.0, 0.0));
    b.s.set_pos(right_leg, v3(0.2, 1.0, 0.0));
    let thigh = b.capsule_m(0.145, 0.38, 4, 8);
    let knee = b.box_m(0.24, 0.2, 0.2);
    let shin = b.capsule_m(0.105, 0.37, 4, 8);
    let boot = b.box_m(0.27, 0.16, 0.43);
    let sole = b.box_m(0.28, 0.045, 0.4);
    for leg in [left_leg, right_leg] {
        b.place(Some(leg), thigh, armor, v3(0.0, -0.25, 0.0), z);
        b.place(Some(leg), knee, metal, v3(0.0, -0.48, 0.11), z);
        b.place(Some(leg), shin, dark, v3(0.0, -0.69, -0.015), z);
        b.place(Some(leg), boot, dark, v3(0.0, -0.91, 0.12), z);
        b.place(Some(leg), sole, accent_mat, v3(0.0, -0.99, 0.13), z);
    }

    let rifle = b.s.group(Some(torso));
    b.s.set_pos(rifle, v3(0.02, -0.3, 0.24)).set_rot(rifle, -0.08, 0.0, 0.0);
    let m = b.box_m(0.14, 0.14, 0.62);
    b.place(Some(rifle), m, dark, v3(0.0, 0.0, 0.08), z);
    let m = b.cyl_m(0.028, 0.028, 0.55, 8);
    b.place(Some(rifle), m, metal, v3(0.0, 0.015, 0.55), v3(PI / 2.0, 0.0, 0.0));
    let m = b.box_m(0.12, 0.13, 0.2);
    b.place(Some(rifle), m, armor, v3(0.0, 0.0, -0.31), z);
    let m = b.box_m(0.07, 0.07, 0.14);
    b.place(Some(rifle), m, accent_mat, v3(0.0, 0.1, 0.08), z);

    Actor { root, torso, head_rig, left_arm, right_arm, left_leg, right_leg, rifle }
}

pub fn animate_actor(s: &mut Scene, a: &Actor, speed: f32, time: f32) {
    let blend = (speed / 4.5).clamp(0.0, 1.0);
    let phase = time * (6.0 + speed.min(12.0) * 0.45);
    let swing = phase.sin() * 0.62 * blend;
    s.set_rot(a.left_leg, swing, 0.0, 0.0);
    s.set_rot(a.right_leg, -swing, 0.0, 0.0);
    s.set_rot(a.left_arm, -swing * 0.72 - 0.08, 0.0, -0.04);
    s.set_rot(a.right_arm, swing * 0.72 - 0.18, 0.0, 0.04);
    let bob = if blend > 0.0 { (phase * 2.0).sin().abs() * 0.035 } else { 0.0 };
    s.set_pos(a.torso, v3(0.0, 1.08 + bob, 0.0));
    s.set_rot(a.torso, if blend > 0.0 { -0.035 * blend } else { 0.0 }, 0.0, 0.0);
    s.set_rot(a.head_rig, if blend > 0.0 { (phase * 2.0).sin() * 0.018 } else { 0.0 }, 0.0, 0.0);
    s.set_rot(a.rifle, -0.08 + (phase * 2.0).sin() * 0.025 * blend, 0.0, 0.0);
}

/// First-person weapon parts that change per weapon.
pub struct Viewmodel {
    pub group: NodeId,
    pub sniper_kit: NodeId,
    pub side: NodeId,
    pub stripe: NodeId,
    pub muzzle_group: NodeId,
    pub muzzle_parts: Vec<NodeId>,
    pub muzzle_light: NodeId,
}

pub fn build_viewmodel(b: &mut Builder, camera: NodeId) -> Viewmodel {
    let z = Vec3::ZERO;
    let group = b.s.group(Some(camera));
    b.s.set_pos(group, v3(0.34, -0.31, -0.66)).set_rot(group, -0.04, -0.08, 0.0);
    let dark = mat(0x172337, 0x071c2b, 0.34, 0.75);
    let steel = mat(0x4b627a, 0x102236, 0.24, 0.8);
    let glow = Material::basic(0x59f5ff);
    let pink = Material::basic(0xff398e);
    let m = b.box_m(0.24, 0.19, 0.74);
    b.place(Some(group), m, dark, v3(0.0, 0.0, -0.12), z);
    let m = b.box_m(0.14, 0.08, 0.46);
    b.place(Some(group), m, steel, v3(0.0, 0.13, -0.1), z);
    let m = b.cyl_m(0.052, 0.052, 0.63, 10);
    b.place(Some(group), m, steel, v3(0.0, 0.005, -0.69), v3(PI / 2.0, 0.0, 0.0));
    let m = b.cyl_m(0.086, 0.07, 0.09, 10);
    b.place(Some(group), m, dark, v3(0.0, 0.005, -1.01), v3(PI / 2.0, 0.0, 0.0));
    let m = b.box_m(0.12, 0.25, 0.17);
    b.place(Some(group), m, dark, v3(0.0, -0.19, 0.04), v3(-0.18, 0.0, 0.0));
    let m = b.box_m(0.025, 0.055, 0.48);
    let side = b.place(Some(group), m, glow, v3(0.13, 0.03, -0.12), z);
    let m = b.box_m(0.025, 0.04, 0.26);
    let stripe = b.place(Some(group), m, pink, v3(-0.13, 0.035, -0.15), z);
    let sniper_kit = b.s.group(Some(group));
    b.s.set_visible(sniper_kit, false);
    let m = b.cyl_m(0.032, 0.052, 1.04, 12);
    b.place(Some(sniper_kit), m, steel, v3(0.0, 0.005, -1.14), v3(PI / 2.0, 0.0, 0.0));
    let m = b.box_m(0.13, 0.09, 0.34);
    b.place(Some(sniper_kit), m, dark, v3(0.0, 0.205, -0.17), z);
    let m = b.cyl_m(0.075, 0.075, 0.43, 14);
    b.place(Some(sniper_kit), m, steel, v3(0.0, 0.285, -0.2), v3(PI / 2.0, 0.0, 0.0));
    let m = b.cyl_m(0.065, 0.065, 0.012, 14);
    b.place(Some(sniper_kit), m, Material::basic(0x8ceaff), v3(0.0, 0.285, -0.425), v3(PI / 2.0, 0.0, 0.0));
    let m = b.torus_m(0.078, 0.012, 6, 20);
    b.place(Some(sniper_kit), m, glow, v3(0.0, 0.285, -0.435), z);

    // Layered, forward-pointing muzzle flame.
    let muzzle_group = b.s.group(Some(group));
    b.s.set_pos(muzzle_group, v3(0.0, 0.005, -1.08));
    b.s.set_visible(muzzle_group, false);
    let fx = |color: u32| Material::basic(color).additive(0.0).double_sided();
    let mut parts = Vec::new();
    let m = b.cone_m(0.075, 0.34, 7);
    parts.push(b.place(Some(muzzle_group), m, fx(0x63efff), v3(0.0, 0.0, -0.12), v3(-PI / 2.0, 0.0, 0.0)));
    let m = b.cone_m(0.038, 0.25, 6);
    parts.push(b.place(Some(muzzle_group), m, fx(0xfff2c4), v3(0.0, 0.0, -0.2), v3(-PI / 2.0, 0.0, 0.0)));
    let m = b.box_m(0.24, 0.018, 0.025);
    parts.push(b.place(Some(muzzle_group), m, fx(0xffb85a), v3(0.0, 0.055, -0.08), v3(0.0, 0.0, 0.32)));
    parts.push(b.place(Some(muzzle_group), m, fx(0xffb85a), v3(0.0, -0.055, -0.08), v3(0.0, 0.0, -0.32)));
    let m = b.torus_m(0.085, 0.012, 5, 18);
    parts.push(b.place(Some(muzzle_group), m, fx(0x8cfaff), v3(0.0, 0.0, 0.025), z));
    let muzzle_light = b.s.light(Some(muzzle_group), PointLight::new(0x66efff, 0.0, 3.0));
    b.s.set_pos(muzzle_light, v3(0.0, 0.0, -0.15));

    Viewmodel { group, sniper_kit, side, stripe, muzzle_group, muzzle_parts: parts, muzzle_light }
}
