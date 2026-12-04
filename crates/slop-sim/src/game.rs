//! Game state and rules: player, bots, weapons, abilities, effects and HUD updates.

use std::cell::RefCell;
use std::collections::HashSet;

use wasm_bindgen::JsCast;
use web_sys::HtmlCanvasElement;

use crate::audio::Audio;
use crate::math::{clamp, hex_linear, v3, EulerOrder, Mat4, Quat, Vec3, PI};
use crate::physics::{MotionState, PhysicsWorld, PlayerStep};
use crate::profile::{char_def, Profile};
use crate::render::{Camera, Environment, Renderer, StaticLines};
use crate::scene::{DrawItem, LightItem, Material, NodeId, PointLight, Scene};
use crate::ui;
use crate::world::{self, animate_actor, build_map, make_actor, rand, rand_range, Actor, Builder, MapBuild, Viewmodel};

mod net;

pub const FIXED_DT: f32 = 1.0 / 120.0;

#[derive(Clone, Copy, Debug)]
pub struct WeaponDef {
    pub id: &'static str,
    pub name: &'static str,
    pub rpm: f32,
    pub damage: f32,
    pub head: f32,
    pub spread: f32,
    pub pellets: usize,
    pub mag: i32,
    pub reserve: i32,
    pub reload: f32,
    pub range: f32,
    pub auto: bool,
}

pub const WEAPONS: [WeaponDef; 4] = [
    WeaponDef { id: "vulcan", name: "VULCAN HYPER-MG", rpm: 960.0, damage: 34.0, head: 68.0, spread: 0.008, pellets: 1, mag: 160, reserve: 640, reload: 1.45, range: 75.0, auto: true },
    WeaponDef { id: "nova", name: "NOVA SCATTER-12", rpm: 92.0, damage: 12.0, head: 18.0, spread: 0.075, pellets: 9, mag: 12, reserve: 96, reload: 1.85, range: 34.0, auto: true },
    WeaponDef { id: "pulse", name: "PULSE RIFLE", rpm: 480.0, damage: 48.0, head: 96.0, spread: 0.0035, pellets: 1, mag: 36, reserve: 216, reload: 1.25, range: 90.0, auto: true },
    WeaponDef { id: "lynx", name: "LYNX PRECISION", rpm: 54.0, damage: 82.0, head: 165.0, spread: 0.00035, pellets: 1, mag: 5, reserve: 40, reload: 2.15, range: 150.0, auto: false },
];

thread_local! {
    static GAME: RefCell<Option<Game>> = const { RefCell::new(None) };
}

/// Runs `f` with the game. Returns `None` if the game is not initialized or already borrowed.
pub fn with_game<R>(f: impl FnOnce(&mut Game) -> R) -> Option<R> {
    GAME.with(|g| g.try_borrow_mut().ok().and_then(|mut g| g.as_mut().map(f)))
}

pub fn install(game: Game) {
    GAME.with(|g| *g.borrow_mut() = Some(game));
}

struct Player {
    pos: Vec3,
    vel: Vec3,
    yaw: f32,
    pitch: f32,
    hp: f32,
    grounded: bool,
    invuln: f32,
    pad_cooldown: f32,
    knockback_timer: f32,
    crouch: bool,
    eye_height: f32,
}

struct Bot {
    id: u32,
    elite: bool,
    pos: Vec3,
    vel: Vec3,
    hp: f32,
    max_hp: f32,
    alive: bool,
    fire_at: f32,
    think: f32,
    strafe: f32,
    knockback_time: f32,
    actor: Actor,
    respawn: f32,
}

struct Particle {
    node: NodeId,
    vel: Vec3,
    life: f32,
    max: f32,
    drag: f32,
}

struct Shell {
    node: NodeId,
    vel: Vec3,
    life: f32,
    max: f32,
    spin: Vec3,
    rot: Vec3,
}

struct Ring {
    node: NodeId,
    life: f32,
    max: f32,
}

#[derive(Clone, Copy)]
struct Tracer {
    a: Vec3,
    b: Vec3,
    color: Vec3,
    life: f32,
    opacity: f32,
}

#[derive(Default)]
pub struct TouchState {
    pub move_x: f32,
    pub move_y: f32,
    pub jump: bool,
    pub joy_pointer: Option<i32>,
    pub look_touch: Option<i32>,
    pub last_x: f32,
    pub last_y: f32,
}

pub struct Game {
    pub renderer: Renderer,
    pub canvas: HtmlCanvasElement,
    scene: Scene,
    draws: Vec<DrawItem>,
    lights: Vec<LightItem>,
    pub profile: Profile,
    pub audio: Audio,
    physics: PhysicsWorld,
    map: Option<MapBuild>,
    built_map: String,
    pub selected_map: String,
    active_map: String,
    camera: NodeId,
    cam_pos: Vec3,
    cam_rot: Quat,
    cam_fov: f32,
    viewmodel: Viewmodel,
    weapon_scale: Vec3,

    pub running: bool,
    pub online: bool,
    net: net::Net,
    pub loop_active: bool,
    pub game_over: bool,
    player: Player,
    bots: Vec<Bot>,
    next_bot_id: u32,

    pub keys: HashSet<String>,
    pub mouse_down: bool,
    pub pointer_locked: bool,
    pub touch: TouchState,
    gamepad_index: Option<u32>,
    gamepad_prev: Vec<bool>,
    pad_move: (f32, f32),
    pad_look: (f32, f32),
    pub pad_fire: bool,

    pub last_frame: f64,
    pub accumulator: f32,
    last_render_at: f64,
    clock_start: f64,
    elapsed: f32,
    ui_timer: f32,
    match_time: f32,
    fire_timer: f32,
    reload_timer: f32,
    reload_duration: f32,

    weapon_index: usize,
    weapon_ammo: [i32; 4],
    weapon_reserve: [i32; 4],
    ammo: i32,
    reserve: i32,
    pub semi_fired: bool,
    sniper_aiming: bool,

    kills: u32,
    streak: u32,
    total_damage: f32,

    shield_cooldown: f32,
    shock_cooldown: f32,
    air_brake_cooldown: f32,
    air_brake_active: bool,
    air_brake_elapsed: f32,
    air_brake_velocity: Vec3,
    air_brake_position: Vec3,
    overdrive_timer: f32,
    shield_visual: f32,

    last_space_tap_at: f64,
    pub jetpack_pending: bool,
    jetpack_boost_timer: f32,
    jetpack_fx_timer: f32,
    jetpack_trail_timer: f32,
    jetpack_charges: u32,
    jetpack_cooldown: f32,

    recoil: f32,
    weapon_kick: f32,
    toast_timer: f32,
    footstep_clock: f32,
    last_sprint: bool,

    tracers: Vec<Tracer>,
    particles: Vec<Particle>,
    shells: Vec<Shell>,
    impact_rings: Vec<Ring>,
    shock_waves: Vec<Ring>,
    muzzle_life: f32,
    muzzle_max: f32,
    muzzle_scale: Vec3,
}

fn forward_of(yaw: f32) -> Vec3 {
    v3(-yaw.sin(), 0.0, -yaw.cos())
}

fn right_of(yaw: f32) -> Vec3 {
    v3(yaw.cos(), 0.0, -yaw.sin())
}

fn has_touch() -> bool {
    js_sys::Reflect::has(&ui::window(), &"ontouchstart".into()).unwrap_or(false)
}

impl Game {
    pub fn new(canvas: HtmlCanvasElement) -> Result<Game, wasm_bindgen::JsValue> {
        let profile = Profile::load();
        let mut renderer = Renderer::new(canvas.clone(), profile.quality != "low")?;
        let mut scene = Scene::new();
        let camera = scene.group(None);
        // Coloured key lights shared by all maps.
        let p1 = scene.light(None, PointLight::new(0x00dfff, 55.0, 42.0));
        scene.set_pos(p1, v3(-23.0, 8.0, -20.0));
        let p2 = scene.light(None, PointLight::new(0xff168c, 52.0, 44.0));
        scene.set_pos(p2, v3(22.0, 7.0, 20.0));
        let (viewmodel, particles, shells) = {
            let mut b = Builder { r: &mut renderer, s: &mut scene };
            let vm = world::build_viewmodel(&mut b, camera);
            let octa = b.octa_m(0.07, 0);
            let particles = (0..120)
                .map(|_| {
                    let n = b.s.mesh(None, octa, Material::basic(0xffffff).additive(0.0));
                    b.s.set_visible(n, false);
                    Particle { node: n, vel: Vec3::ZERO, life: 0.0, max: 0.5, drag: 1.0 }
                })
                .collect::<Vec<_>>();
            let cyl = b.cyl_m(0.026, 0.026, 0.105, 7);
            let shells = (0..12)
                .map(|_| {
                    let n = b.s.mesh(None, cyl, Material::standard(0xd49a42, 0, 0.28, 0.82));
                    b.s.set_visible(n, false);
                    Shell { node: n, vel: Vec3::ZERO, life: 0.0, max: 1.15, spin: Vec3::ZERO, rot: Vec3::ZERO }
                })
                .collect::<Vec<_>>();
            (vm, particles, shells)
        };
        let audio = Audio::new(profile.volume);
        let selected_map = profile.selected_map.clone();
        Ok(Game {
            renderer,
            canvas,
            scene,
            draws: Vec::new(),
            lights: Vec::new(),
            audio,
            physics: PhysicsWorld::new(98.0),
            map: None,
            built_map: String::new(),
            active_map: selected_map.clone(),
            selected_map,
            profile,
            camera,
            cam_pos: Vec3::ZERO,
            cam_rot: Quat::IDENTITY,
            cam_fov: 84.0,
            viewmodel,
            weapon_scale: Vec3::ONE,
            running: false,
            online: false,
            net: net::Net::new(),
            loop_active: false,
            game_over: false,
            player: Player {
                pos: Vec3::ZERO,
                vel: Vec3::ZERO,
                yaw: 0.0,
                pitch: 0.0,
                hp: 100.0,
                grounded: true,
                invuln: 0.0,
                pad_cooldown: 0.0,
                knockback_timer: 0.0,
                crouch: false,
                eye_height: 1.65,
            },
            bots: Vec::new(),
            next_bot_id: 1,
            keys: HashSet::new(),
            mouse_down: false,
            pointer_locked: false,
            touch: TouchState::default(),
            gamepad_index: None,
            gamepad_prev: Vec::new(),
            pad_move: (0.0, 0.0),
            pad_look: (0.0, 0.0),
            pad_fire: false,
            last_frame: 0.0,
            accumulator: 0.0,
            last_render_at: 0.0,
            clock_start: 0.0,
            elapsed: 0.0,
            ui_timer: 0.0,
            match_time: 240.0,
            fire_timer: 0.0,
            reload_timer: 0.0,
            reload_duration: 1.45,
            weapon_index: 0,
            weapon_ammo: WEAPONS.map(|w| w.mag),
            weapon_reserve: WEAPONS.map(|w| w.reserve),
            ammo: WEAPONS[0].mag,
            reserve: WEAPONS[0].reserve,
            semi_fired: false,
            sniper_aiming: false,
            kills: 0,
            streak: 0,
            total_damage: 0.0,
            shield_cooldown: 0.0,
            shock_cooldown: 0.0,
            air_brake_cooldown: 0.0,
            air_brake_active: false,
            air_brake_elapsed: 0.0,
            air_brake_velocity: Vec3::ZERO,
            air_brake_position: Vec3::ZERO,
            overdrive_timer: 0.0,
            shield_visual: 0.0,
            last_space_tap_at: 0.0,
            jetpack_pending: false,
            jetpack_boost_timer: 0.0,
            jetpack_fx_timer: 0.0,
            jetpack_trail_timer: 0.0,
            jetpack_charges: 2,
            jetpack_cooldown: 0.0,
            recoil: 0.0,
            weapon_kick: 0.0,
            toast_timer: 0.0,
            footstep_clock: 0.0,
            last_sprint: false,
            tracers: vec![Tracer { a: Vec3::ZERO, b: Vec3::ZERO, color: Vec3::ZERO, life: 0.0, opacity: 0.0 }; 22],
            particles,
            shells,
            impact_rings: Vec::new(),
            shock_waves: Vec::new(),
            muzzle_life: 0.0,
            muzzle_max: 0.082,
            muzzle_scale: Vec3::ONE,
        })
    }

    fn stage_scale(&self) -> f32 {
        self.map.as_ref().map(|m| m.stage_scale).unwrap_or(2.0)
    }

    fn rebuild_map(&mut self) {
        if let Some(old) = self.map.take() {
            self.scene.remove(old.root);
        }
        let mut b = Builder { r: &mut self.renderer, s: &mut self.scene };
        let map = build_map(&mut b, &self.active_map);
        self.physics.set_boundary(49.0 * map.stage_scale);
        self.physics.clear_geometry();
        for o in &map.obstacles {
            self.physics.add_obstacle(*o);
        }
        for p in &map.platforms {
            self.physics.add_platform(*p);
        }
        self.map = Some(map);
        self.built_map = self.active_map.clone();
    }

    pub fn show_toast(&mut self, text: &str) {
        ui::set_text("toast", text);
        ui::toggle_class("toast", "show", true);
        self.toast_timer = 1.7;
    }

    fn max_hp(&self) -> f32 {
        char_def(&self.profile.character).hp
    }

    // ---------------------------------------------------------------- match flow

    fn spawn_point(&self, slot: usize) -> (f32, f32, f32) {
        let points = [
            (-10.0, -44.0, -2.92),
            (10.0, 44.0, 0.22),
            (-42.0, 14.0, -1.25),
            (42.0, -14.0, 1.89),
            (-42.0, -42.0, -PI * 0.75),
            (42.0, 42.0, PI * 0.25),
        ];
        let s = self.stage_scale();
        let scaled = |p: (f32, f32, f32)| (p.0 * s, p.1 * s, p.2);
        let pads = self.map.as_ref().map(|m| &m.jump_pads[..]).unwrap_or(&[]);
        let safe = |p: (f32, f32, f32)| {
            if self.physics.collides(p.0, p.1, 0.9, 0.0, 1.8) {
                return false;
            }
            !pads.iter().any(|pad| {
                let (dx, dz) = (p.0 - pad.x, p.1 - pad.z);
                let (c, sn) = (pad.yaw.cos(), pad.yaw.sin());
                let (lx, lz) = (dx * c - dz * sn, dx * sn + dz * c);
                lx.abs() < 3.1 && lz.abs() < 3.9
            })
        };
        for offset in 0..points.len() {
            let c = scaled(points[(slot + offset) % points.len()]);
            if safe(c) {
                return c;
            }
        }
        scaled(points[slot])
    }

    fn init_player(&mut self) {
        let (x, z, yaw) = self.spawn_point(self.my_slot());
        self.player = Player {
            pos: v3(x, 0.0, z),
            vel: Vec3::ZERO,
            yaw,
            pitch: 0.0,
            hp: self.max_hp(),
            grounded: true,
            invuln: 0.0,
            pad_cooldown: 0.0,
            knockback_timer: 0.0,
            crouch: false,
            eye_height: 1.65,
        };
        self.update_camera(0.0);
    }

    fn clear_actors(&mut self) {
        for b in self.bots.drain(..) {
            self.scene.remove(b.actor.root);
        }
        self.clear_remotes();
    }

    fn init_bots(&mut self) {
        let s = self.stage_scale();
        for i in 0..6 {
            let a = i as f32 * PI / 3.0;
            let elite = i == 5;
            let (color, accent) = if elite {
                (0xff9a32, 0xffe36d)
            } else if i % 2 == 1 {
                (0xff387f, 0xffc35a)
            } else {
                (0xa847ff, 0x6dfff4)
            };
            let actor = {
                let mut b = Builder { r: &mut self.renderer, s: &mut self.scene };
                make_actor(&mut b, color, accent, "vanguard", "standard")
            };
            if elite {
                self.scene.set_scale(actor.root, Vec3::splat(1.28));
            }
            let pos = v3(a.sin() * 30.0 * s, 0.0, a.cos() * 30.0 * s);
            self.scene.set_pos(actor.root, pos);
            let hp = if elite { 260.0 } else { 100.0 };
            self.bots.push(Bot {
                id: self.next_bot_id,
                elite,
                pos,
                vel: Vec3::ZERO,
                hp,
                max_hp: hp,
                alive: true,
                fire_at: rand_range(0.5, 2.0),
                think: rand(),
                strafe: if i % 2 == 1 { 1.0 } else { -1.0 },
                knockback_time: 0.0,
                actor,
                respawn: 0.0,
            });
            self.next_bot_id += 1;
        }
    }

    pub fn start_game(&mut self, online: bool) {
        self.online = online;
        self.active_map = self.selected_map.clone();
        self.game_over = false;
        self.running = true;
        self.keys.clear();
        self.mouse_down = false;
        self.match_time = 240.0;
        self.weapon_index = 0;
        self.semi_fired = false;
        self.sniper_aiming = false;
        self.weapon_ammo = WEAPONS.map(|w| w.mag);
        self.weapon_reserve = WEAPONS.map(|w| w.reserve);
        self.ammo = self.weapon_ammo[0];
        self.reserve = self.weapon_reserve[0];
        self.kills = 0;
        self.streak = 0;
        self.total_damage = 0.0;
        self.reload_timer = 0.0;
        self.fire_timer = 0.0;
        self.reload_duration = WEAPONS[0].reload;
        self.last_sprint = false;
        self.last_space_tap_at = 0.0;
        self.jetpack_pending = false;
        self.jetpack_boost_timer = 0.0;
        self.jetpack_fx_timer = 0.0;
        self.jetpack_trail_timer = 0.0;
        self.jetpack_charges = 2;
        self.jetpack_cooldown = 0.0;
        ui::toggle_class("jetpackFlash", "active", false);
        self.shield_cooldown = 0.0;
        self.shock_cooldown = 0.0;
        self.air_brake_cooldown = 0.0;
        self.air_brake_active = false;
        self.air_brake_elapsed = 0.0;
        self.air_brake_velocity = Vec3::ZERO;
        self.air_brake_position = Vec3::ZERO;
        self.overdrive_timer = 0.0;
        self.shield_visual = 0.0;
        self.muzzle_life = 0.0;
        self.scene.set_visible(self.viewmodel.muzzle_group, false);
        for s in &mut self.shells {
            s.life = 0.0;
            self.scene.set_visible(s.node, false);
        }
        for r in self.impact_rings.drain(..).chain(self.shock_waves.drain(..)) {
            self.scene.remove(r.node);
        }
        self.recoil = 0.0;
        self.weapon_kick = 0.0;

        if self.map.is_none() || self.active_map != self.built_map {
            self.rebuild_map();
        }
        if let Some(map) = &mut self.map {
            for p in &mut map.pickups {
                p.active = true;
                p.respawn = 0.0;
                self.scene.set_visible(p.group, true);
            }
        }
        self.cam_fov = 84.0;
        self.clear_actors();
        self.init_player();
        self.init_online_roster();
        if !online {
            self.init_bots();
        }

        ui::set_display("menu", "none");
        ui::set_display("hud", "block");
        ui::set_display("pause", "none");
        ui::set_display("touch", if has_touch() { "block" } else { "none" });
        ui::set_text("modeLabel", &format!("FREE FOR ALL // {}", self.active_map.to_uppercase()));
        let room = if !online {
            String::new()
        } else if self.is_host() {
            format!("ROOM {}", self.net.room_code)
        } else {
            "ROOM CONNECTED".into()
        };
        ui::set_text("roomLabel", &room);
        if let Some(f) = ui::el("feed") {
            f.set_inner_html("");
        }
        ui::set_text("mag", &self.ammo.to_string());
        ui::set_text("reserve", &self.reserve.to_string());
        ui::set_text("kills", "00");
        ui::set_text("hp", &(self.player.hp as i32).to_string());
        if let Some(e) = ui::query("#hp + span") {
            e.set_text_content(Some(&format!(" / {}", self.max_hp())));
        }
        ui::set_style("hpbar", "width", &format!("{}%", self.player.hp / self.max_hp() * 100.0));
        ui::set_text("streak", "0");
        ui::set_text("damageStat", "0");
        ui::set_text("crouchState", "OFF");
        ui::toggle_class("crouchBtn", "active", false);
        ui::set_text("crouchBtn", "CROUCH");
        ui::toggle_class("sniperBtn", "active", false);
        ui::set_text("sniperBtn", "SNIPE");
        ui::set_display("sniperScope", "none");
        ui::set_display("matchEndOverlay", "none");
        self.scene.set_visible(self.viewmodel.sniper_kit, false);
        self.scene.n(self.viewmodel.side).mat.set_color(0x59f5ff);
        self.scene.n(self.viewmodel.stripe).mat.set_color(0xff398e);
        self.weapon_scale = Vec3::ONE;
        ui::set_text("ping", if !online { "LOCAL" } else if self.is_host() { "HOST" } else { "--" });
        ui::set_display("deathOverlay", "none");
        ui::toggle_class("lowHealth", "active", false);
        self.update_weapon_hud();
        self.render_scoreboard();
        ui::set_display("abilityHud", "flex");
        ui::set_display("ammo", "block");
        if let Some(c) = ui::query(".crosshair") {
            let _ = c.style().set_property("display", "block");
        }
        self.audio.unlock();
        let now = ui::now_ms();
        self.clock_start = now;
        self.elapsed = 0.0;
        self.last_frame = now;
        self.last_render_at = 0.0;
        self.accumulator = 0.0;
        if !self.loop_active {
            self.loop_active = true;
            crate::start_loop();
        }
        self.canvas.request_pointer_lock();
        self.show_toast(if online { "FREE FOR ALL // 6 OPERATORS" } else { "ELIMINATE ALL HOSTILES" });
        ui::after(650, || {
            with_game(|g| {
                if g.running && !g.pointer_locked {
                    g.show_toast("CLICK THE ARENA TO LOCK AIM");
                }
            });
        });
    }

    pub fn start_next_round(&mut self) {
        if !self.game_over {
            return;
        }
        if self.online {
            self.host_next_round();
        } else {
            self.start_game(false);
        }
    }

    pub fn exit_to_menu(&mut self) {
        self.running = false;
        ui::document().exit_pointer_lock();
        ui::set_display("hud", "none");
        ui::set_display("pause", "none");
        ui::set_display("hub", "none");
        ui::set_display("abilityHud", "flex");
        ui::set_display("ammo", "block");
        ui::set_display("menu", "grid");
        ui::set_display("touch", "none");
        if let Some(c) = ui::query(".crosshair") {
            let _ = c.style().set_property("display", "block");
        }
        self.keys.clear();
        self.mouse_down = false;
        self.pad_fire = false;
        self.close_peer();
    }

    fn finish_match(&mut self, title: &str, subtitle: &str) {
        self.finish_match_online(None, title, subtitle);
    }

    fn finish_match_online(&mut self, winner: Option<&str>, title: &str, subtitle: &str) {
        if self.game_over {
            return;
        }
        self.game_over = true;
        self.match_time = 0.0;
        self.mouse_down = false;
        self.pad_fire = false;
        self.semi_fired = false;
        self.stop_air_brake(true);
        self.set_sniper_aiming(false);
        let won = winner.is_some_and(|w| w == self.net.my_id);
        let title = if won { "VICTORY" } else { title };
        ui::set_text("killTitle", title);
        ui::set_text("killSub", subtitle);
        ui::restart_class("killBanner", "show");
        ui::set_text("matchEndTitle", title);
        ui::set_text("matchEndSub", subtitle);
        let host = self.is_host();
        let (msg, btn) = match (self.online, host) {
            (false, _) => ("同じ設定で次のラウンドを開始できます。", "PLAY AGAIN"),
            (true, true) => ("このルームは維持されています。ホストが次のラウンドを開始できます。", "START NEXT ROUND // SAME ROOM"),
            (true, false) => ("ルームに接続したままです。ホストが次のラウンドを開始するまで待機してください。", "WAITING FOR HOST"),
        };
        ui::set_text("matchEndMessage", msg);
        ui::set_disabled("rematchBtn", self.online && !host);
        ui::set_text("rematchBtn", btn);
        ui::set_display("matchEndOverlay", "grid");
        ui::set_display("pause", "none");
        self.show_toast(title);
        ui::document().exit_pointer_lock();
        self.host_match_end(title, subtitle);
    }

    pub fn pause_game(&mut self) {
        if !self.running || self.game_over {
            return;
        }
        self.stop_air_brake(true);
        if self.pointer_locked {
            ui::document().exit_pointer_lock();
            ui::set_display("pause", "grid");
            self.mouse_down = false;
        }
    }

    pub fn resume(&mut self) {
        if self.running && !self.game_over {
            ui::set_display("pause", "none");
            self.canvas.request_pointer_lock();
            self.audio.unlock();
        }
    }

    pub fn on_pointer_lock_change(&mut self, locked: bool) {
        self.pointer_locked = locked;
        if !locked {
            self.set_sniper_aiming(false);
        }
        if !locked && self.running && !self.game_over && ui::display_of("pause") != "grid" && ui::display_of("menu") == "none"
        {
            ui::set_display("pause", "grid");
            self.mouse_down = false;
            self.semi_fired = false;
        }
    }

    pub fn on_focus_lost(&mut self) {
        self.keys.remove("KeyE");
        self.keys.remove("Space");
        self.jetpack_pending = false;
        self.stop_air_brake(true);
    }

    // ---------------------------------------------------------------- player

    fn respawn_local(&mut self) {
        let (x, z, yaw) = self.spawn_point(0);
        ui::toggle_class("lowHealth", "active", false);
        let p = &mut self.player;
        p.pos = v3(x, 0.0, z);
        p.yaw = yaw;
        p.vel = Vec3::ZERO;
        p.knockback_timer = 0.0;
        p.hp = char_def(&self.profile.character).hp;
        p.invuln = 2.0;
        p.crouch = false;
        p.eye_height = 1.65;
        self.update_crouch_hud();
        self.show_toast("REDEPLOYED");
    }

    fn update_crouch_hud(&self) {
        let active = self.player.crouch;
        ui::set_text("crouchState", if active { "ON" } else { "OFF" });
        ui::toggle_class("crouchBtn", "active", active);
        ui::set_text("crouchBtn", if active { "CROUCHED" } else { "CROUCH" });
    }

    pub fn toggle_crouch(&mut self) {
        if !self.running || self.player.hp <= 0.0 {
            return;
        }
        self.player.crouch = !self.player.crouch;
        self.update_crouch_hud();
        let msg = if self.player.crouch { "CROUCH // ACTIVE" } else { "STANDING" };
        self.show_toast(msg);
    }

    pub fn set_sniper_aiming(&mut self, active: bool) {
        let next = active && self.weapon_index == 3;
        if self.sniper_aiming == next {
            return;
        }
        self.sniper_aiming = next;
        self.cam_fov = if next { 24.0 } else { 84.0 };
        ui::set_display("sniperScope", if next { "block" } else { "none" });
        if let Some(c) = ui::query(".crosshair") {
            let _ = c.style().set_property("display", if next { "none" } else { "block" });
        }
        ui::toggle_class("sniperBtn", "active", next);
        ui::set_text("sniperBtn", if next { "4X AIM" } else { "SNIPE" });
        if next {
            self.show_toast("LYNX // 4X OPTIC");
        }
    }

    pub fn toggle_touch_sniper(&mut self) {
        if self.weapon_index != 3 {
            self.switch_weapon(3);
            return;
        }
        let next = !self.sniper_aiming;
        self.set_sniper_aiming(next);
    }

    pub fn look(&mut self, dx: f32, dy: f32, touch: bool) {
        if !self.running {
            return;
        }
        let sens = if self.sniper_aiming { self.profile.sniper_sensitivity } else { self.profile.sensitivity };
        if touch {
            self.player.yaw -= dx * (sens / 0.75);
            self.player.pitch = clamp(self.player.pitch - dy * (sens / 0.9), -1.42, 1.42);
        } else {
            self.player.yaw -= dx * sens;
            self.player.pitch = clamp(self.player.pitch - dy * (sens * 0.844), -1.42, 1.42);
        }
    }

    pub fn space_pressed(&mut self) {
        let now = ui::now_ms();
        if self.last_space_tap_at > 0.0 && now - self.last_space_tap_at <= 320.0 {
            self.jetpack_pending = true;
        }
        self.last_space_tap_at = now;
    }

    pub fn start_air_brake(&mut self) {
        let p = &self.player;
        if !self.running
            || self.game_over
            || p.hp <= 0.0
            || p.grounded
            || p.pos.y <= 0.15
            || self.air_brake_active
            || self.air_brake_cooldown > 0.0
            || ui::display_of("pause") == "grid"
        {
            return;
        }
        self.air_brake_active = true;
        self.air_brake_elapsed = 0.0;
        self.air_brake_cooldown = 2.0;
        self.air_brake_position = self.player.pos;
        self.air_brake_velocity = self.player.vel;
        self.player.vel = Vec3::ZERO;
        self.update_ability_hud();
        self.show_toast("AIR BRAKE // HOLD");
    }

    pub fn stop_air_brake(&mut self, restore: bool) {
        if !self.air_brake_active {
            return;
        }
        self.air_brake_active = false;
        if restore {
            self.player.pos = self.air_brake_position;
            self.player.vel = self.air_brake_velocity;
        }
        self.keys.remove("KeyE");
        self.update_ability_hud();
    }

    fn activate_jetpack(&mut self) {
        if !self.running || self.game_over || self.player.hp <= 0.0 || self.player.grounded || self.jetpack_charges == 0 {
            return;
        }
        self.jetpack_charges -= 1;
        if self.jetpack_charges == 0 {
            self.jetpack_cooldown = 3.0;
        }
        let f = forward_of(self.player.yaw);
        self.player.vel.x += f.x * 46.0;
        self.player.vel.z += f.z * 46.0;
        self.player.vel.y = (self.player.vel.y + 7.0).max(16.0);
        self.player.grounded = false;
        self.jetpack_boost_timer = 1.45;
        self.jetpack_fx_timer = 0.72;
        self.jetpack_trail_timer = 0.0;
        ui::restart_class("jetpackFlash", "active");
        self.audio.jetpack();
        let exhaust = v3(self.player.pos.x - f.x * 0.65, self.player.pos.y + 0.25, self.player.pos.z - f.z * 0.65);
        self.spawn_burst(exhaust, 0x67efff, 38, 12.0);
        self.spawn_burst(exhaust, 0xffd68a, 14, 7.0);
        self.update_ability_hud();
        let msg = format!("JETPACK // BOOST {}/2", 2 - self.jetpack_charges);
        self.show_toast(&msg);
    }

    fn update_camera(&mut self, bob: f32) {
        let p = &self.player;
        self.cam_pos = v3(p.pos.x, p.pos.y + p.eye_height + bob, p.pos.z);
        self.cam_rot = Quat::from_euler(p.pitch - self.recoil, p.yaw, 0.0, EulerOrder::Yxz);
        let cam = self.scene.n(self.camera);
        cam.pos = self.cam_pos;
        cam.rot = self.cam_rot;
    }

    fn cam_world(&self) -> Mat4 {
        Mat4::compose(self.cam_pos, self.cam_rot, Vec3::ONE)
    }

    fn cam_forward(&self) -> Vec3 {
        self.cam_rot.rotate(v3(0.0, 0.0, -1.0))
    }

    fn pose_weapon(&mut self, y: f32, z: f32, rot_x: f32) {
        let g = self.viewmodel.group;
        self.scene.set_pos(g, v3(0.34, y, z)).set_rot(g, rot_x, -0.08, 0.0);
        self.scene.set_scale(g, self.weapon_scale);
    }

    fn update_player(&mut self, dt: f32) {
        if self.air_brake_cooldown > 0.0 {
            self.air_brake_cooldown = (self.air_brake_cooldown - dt).max(0.0);
        }
        if self.player.hp <= 0.0 {
            self.stop_air_brake(false);
            self.player.eye_height = if self.player.crouch { 1.04 } else { 1.65 };
            self.update_camera(0.0);
            return;
        }
        if self.air_brake_active {
            self.air_brake_elapsed += dt;
            if !self.keys.contains("KeyE") || self.air_brake_elapsed >= 2.0 {
                self.stop_air_brake(true);
            } else {
                // Freeze position and gravity, but retain the pre-brake velocity for release.
                self.player.pos = self.air_brake_position;
                self.player.vel = Vec3::ZERO;
                if self.player.invuln > 0.0 {
                    self.player.invuln -= dt;
                }
                if self.shield_visual > 0.0 {
                    self.shield_visual = (self.shield_visual - dt).max(0.0);
                }
                self.recoil *= (-dt * 9.5).exp();
                self.weapon_kick *= (-dt * 22.0).exp();
                let target = if self.player.crouch { 1.04 } else { 1.65 };
                self.player.eye_height += (target - self.player.eye_height) * (1.0 - (-18.0 * dt).exp());
                self.update_camera(0.0);
                let k = self.weapon_kick;
                let crouch_off = if self.player.crouch { 0.075 } else { 0.0 };
                self.pose_weapon(-0.31 - crouch_off - k * 0.14, -0.66 + k, -0.04 + k * 0.45);
                return;
            }
        }

        let forward = forward_of(self.player.yaw);
        let right = right_of(self.player.yaw);
        let key = |c: &str| self.keys.contains(c);
        let (mut ix, mut iz) = (0.0f32, 0.0f32);
        if key("KeyW") || key("ArrowUp") {
            iz += 1.0;
        }
        if key("KeyS") || key("ArrowDown") {
            iz -= 1.0;
        }
        if key("KeyD") || key("ArrowRight") {
            ix += 1.0;
        }
        if key("KeyA") || key("ArrowLeft") {
            ix -= 1.0;
        }
        ix += self.touch.move_x + self.pad_move.0;
        iz += self.touch.move_y + self.pad_move.1;
        let len = ix.hypot(iz);
        if len > 1.0 {
            ix /= len;
            iz /= len;
        }
        let launched = (self.player.knockback_timer - dt).max(0.0) > 0.0;
        let crouch = self.player.crouch;
        let wish = right * ix + forward * iz;
        let sprint = !crouch && (key("ShiftLeft") || key("ShiftRight"));
        let class_speed = char_def(&self.profile.character).speed;
        let max = (if crouch { 7.2 } else if sprint { 19.0 } else { 13.5 }) * class_speed;
        let accel = if wish.length_sq() > 0.0 {
            if launched {
                1.15
            } else if crouch {
                7.0
            } else {
                9.0
            }
        } else {
            0.0
        };
        if sprint && !self.last_sprint && self.player.vel.x.hypot(self.player.vel.z) > 2.0 {
            self.audio.dash();
        }
        self.last_sprint = sprint;

        // Launch pads and the regular jump are input events.
        if self.player.pad_cooldown > 0.0 {
            self.player.pad_cooldown = (self.player.pad_cooldown - dt).max(0.0);
        }
        if self.player.grounded && self.player.pad_cooldown <= 0.0 {
            let hit = self.map.as_ref().and_then(|m| {
                m.jump_pads.iter().find_map(|pad| {
                    let (dx, dz) = (self.player.pos.x - pad.x, self.player.pos.z - pad.z);
                    let (c, sn) = (pad.yaw.cos(), pad.yaw.sin());
                    let (lx, lz) = (dx * c - dz * sn, dx * sn + dz * c);
                    (lx.abs() < 2.75 && lz.abs() < 3.55).then_some((pad.x, pad.z, pad.yaw, pad.color))
                })
            });
            if let Some((px, pz, yaw, color)) = hit {
                self.player.vel.y = 15.2;
                self.player.vel.x += -yaw.sin() * 6.5;
                self.player.vel.z += -yaw.cos() * 6.5;
                self.player.grounded = false;
                self.player.pad_cooldown = 1.1;
                self.audio.launch();
                self.spawn_burst(v3(px, 0.9, pz), color, 32, 9.0);
                self.show_toast("JUMP PAD // LAUNCH");
            }
        }
        if (self.keys.contains("Space") || self.touch.jump) && self.player.grounded {
            self.player.vel.y = 8.2;
            self.player.grounded = false;
            self.touch.jump = false;
        }
        if self.jetpack_pending {
            self.jetpack_pending = false;
            if !self.player.grounded {
                self.activate_jetpack();
            }
        }

        let p = &self.player;
        let start = MotionState::new(p.pos.x, p.pos.y, p.pos.z, p.vel.x, p.vel.y, p.vel.z, p.grounded);
        let result = self.physics.step_player(
            start,
            p.knockback_timer,
            PlayerStep {
                dt,
                wish_x: wish.x,
                wish_z: wish.z,
                max_speed: max,
                acceleration: accel,
                jetpack_boost_timer: self.jetpack_boost_timer,
                radius: 0.48,
                height: 1.7,
                gravity: 22.0,
            },
        );
        let p = &mut self.player;
        p.pos = v3(result.x, result.y, result.z);
        p.vel = v3(result.vx, result.vy, result.vz);
        p.grounded = result.grounded;
        p.knockback_timer = result.knockback_timer;
        let speed = result.speed;
        if result.landed && result.fall_speed < -5.0 {
            self.audio.land(clamp(-result.fall_speed / 15.0, 0.35, 1.6));
        }
        if self.player.invuln > 0.0 {
            self.player.invuln -= dt;
        }
        if self.shield_visual > 0.0 {
            self.shield_visual = (self.shield_visual - dt).max(0.0);
        }
        self.recoil *= (-dt * 9.5).exp();
        self.weapon_kick *= (-dt * 22.0).exp();
        let t = self.elapsed;
        let bob = if speed > 0.6 && self.player.grounded {
            (t * 13.0).sin() * (if crouch { 0.014_f32 } else { 0.035 }).min(speed * 0.002)
        } else {
            0.0
        };
        let target = if crouch { 1.04 } else { 1.65 };
        self.player.eye_height += (target - self.player.eye_height) * (1.0 - (-18.0 * dt).exp());
        self.update_camera(bob);
        let target_fov = if self.sniper_aiming {
            24.0
        } else {
            84.0 + if self.jetpack_fx_timer > 0.0 { 10.0 * (self.jetpack_fx_timer / 0.68) } else { 0.0 }
        };
        if (self.cam_fov - target_fov).abs() > 0.15 {
            self.cam_fov = target_fov;
        }
        let k = self.weapon_kick;
        let moving = speed > 0.6;
        let sway = if moving { (t * 13.0).sin() } else { 0.0 };
        let crouch_off = if crouch { 0.075 } else { 0.0 };
        self.pose_weapon(-0.31 - crouch_off + bob * 0.35 - k * 0.14, -0.66 + sway * 0.018 + k, -0.04 + sway * 0.015 + k * 0.45);
    }

    // ---------------------------------------------------------------- effects

    fn tracer(&mut self, a: Vec3, b: Vec3, color: u32, life: f32, opacity: f32) {
        let i = self.tracers.iter().position(|t| t.life <= 0.0).unwrap_or(0);
        self.tracers[i] = Tracer { a, b, color: hex_linear(color), life, opacity };
    }

    fn spawn_burst(&mut self, pos: Vec3, color: u32, count: usize, power: f32) {
        for _ in 0..count {
            let i = match self.particles.iter().position(|p| p.life <= 0.0) {
                Some(i) => i,
                None => self
                    .particles
                    .iter()
                    .enumerate()
                    .min_by(|a, b| a.1.life.partial_cmp(&b.1.life).unwrap_or(std::cmp::Ordering::Equal))
                    .map(|(i, _)| i)
                    .unwrap_or(0),
            };
            let dir = v3(rand_range(-1.0, 1.0), rand_range(-0.1, 1.2), rand_range(-1.0, 1.0)).normalize();
            let p = &mut self.particles[i];
            p.vel = dir * rand_range(power * 0.25, power);
            p.life = rand_range(0.2, 0.62);
            p.max = p.life;
            p.drag = rand_range(0.88, 0.97);
            let n = self.scene.n(p.node);
            n.pos = pos;
            n.mat.set_color(color);
            n.mat.opacity = rand_range(0.72, 1.0);
            n.scale = Vec3::splat(rand_range(0.55, 1.7));
            n.visible = true;
        }
    }

    fn spawn_shell(&mut self, w: usize) {
        let Some(i) = self.shells.iter().position(|s| s.life <= 0.0) else { return };
        let pos = self.cam_world().transform_point(v3(0.57, -0.23, -0.86));
        let right = right_of(self.player.yaw);
        let scale = match w {
            1 => 1.32,
            2 => 0.82,
            3 => 1.18,
            _ => 1.0,
        };
        let pv = self.player.vel;
        let s = &mut self.shells[i];
        s.rot = v3(rand_range(0.0, PI), rand_range(0.0, PI), rand_range(0.0, PI));
        s.vel = right * rand_range(2.8, 4.2)
            + v3(rand_range(-0.6, 0.6), rand_range(2.1, 3.3), rand_range(-0.6, 0.6))
            + pv * 0.12;
        s.spin = v3(rand_range(-16.0, 16.0), rand_range(-18.0, 18.0), rand_range(-20.0, 20.0));
        s.life = s.max;
        let (node, rot) = (s.node, s.rot);
        self.scene.set_pos(node, pos).set_rot(node, rot.x, rot.y, rot.z).set_scale(node, Vec3::splat(scale));
        self.scene.set_visible(node, true);
    }

    fn shockwave_fx(&mut self, pos: Vec3, color: u32) {
        for i in 0..5 {
            let tube = 0.09 - i as f32 * 0.012;
            let m = self.renderer.mesh(&format!("tor:1:{tube}:7:64"), || crate::mesh::torus_mesh(1.0, tube, 7, 64));
            let mat = Material::basic(color).additive(0.94 - i as f32 * 0.13);
            let node = self.scene.mesh(None, m, mat);
            self.scene.set_pos(node, v3(pos.x, pos.y + 0.16 + i as f32 * 0.105, pos.z)).set_rot(node, PI / 2.0, 0.0, 0.0);
            self.shock_waves.push(Ring { node, life: -(i as f32) * 0.045, max: 0.72 + i as f32 * 0.045 });
        }
        self.spawn_burst(v3(pos.x, pos.y + 0.5, pos.z), color, 76, 19.0);
        self.audio.shockwave();
    }

    fn weapon_impact_fx(&mut self, pos: Vec3, w: usize, head: bool) {
        let color = if head {
            0xffe17a
        } else {
            match w {
                1 => 0xffa347,
                2 => 0x9c9bff,
                3 => 0xb18aff,
                _ => 0x66efff,
            }
        };
        let (count, power) = if head {
            (26, 9.0)
        } else {
            match w {
                1 => (18, 7.0),
                2 => (22, 8.0),
                3 => (30, 11.0),
                _ => (12, 5.0),
            }
        };
        self.spawn_burst(pos, color, count, power);
        let sparks = match w {
            1 => 5,
            3 => 6,
            _ => 3,
        };
        for _ in 0..sparks {
            let d = v3(rand_range(-1.0, 1.0), rand_range(-0.35, 1.0), rand_range(-1.0, 1.0)).normalize();
            let len = rand_range(0.5, if w == 3 { 2.8 } else { 1.8 });
            self.tracer(pos, pos + d * len, color, 0.075, 0.9);
        }
        if w == 2 || w == 3 {
            let r = if w == 3 { 0.42 } else { 0.22 };
            let m = self.renderer.mesh(&format!("tor:{r}:0.018:5:28"), || crate::mesh::torus_mesh(r, 0.018, 5, 28));
            let node = self.scene.mesh(None, m, Material::basic(color).additive(0.9));
            let q = Quat::from_unit_vectors(v3(0.0, 0.0, 1.0), -self.cam_forward());
            let n = self.scene.n(node);
            n.pos = pos;
            n.rot = q;
            self.impact_rings.push(Ring { node, life: 0.0, max: if w == 3 { 0.42 } else { 0.28 } });
        }
    }

    fn trigger_muzzle(&mut self, w: usize) {
        let colors = [0x64efff, 0xffa047, 0x9c9bff, 0xffd777];
        let c = colors[w];
        self.muzzle_max = if w == 3 { 0.17 } else { 0.082 };
        self.muzzle_life = self.muzzle_max;
        let s = match w {
            1 => 1.5,
            2 => 1.12,
            3 => 1.3,
            _ => 1.0,
        };
        self.muzzle_scale = v3(
            s,
            match w {
                1 => 1.38,
                3 => 1.18,
                _ => 1.0,
            },
            match w {
                1 => 1.18,
                3 => 1.3,
                _ => 1.0,
            },
        );
        let g = self.viewmodel.muzzle_group;
        self.scene.set_visible(g, true);
        self.scene.set_scale(g, self.muzzle_scale);
        for (i, part) in self.viewmodel.muzzle_parts.clone().into_iter().enumerate() {
            let n = self.scene.n(part);
            n.mat.set_color(if i == 1 { 0xfff4cf } else { c });
            n.mat.opacity = match i {
                0 => 0.98,
                1 => 0.93,
                _ => 0.84,
            };
        }
        let light = self.scene.n(self.viewmodel.muzzle_light);
        light.light = Some(PointLight::new(
            c,
            match w {
                1 => 2.2,
                2 => 1.55,
                3 => 2.5,
                _ => 1.25,
            },
            3.0,
        ));
    }

    fn update_effects(&mut self, dt: f32) {
        if self.fire_timer > 0.0 {
            self.fire_timer = (self.fire_timer - dt).max(0.0);
        }
        if self.jetpack_boost_timer > 0.0 {
            self.jetpack_boost_timer = (self.jetpack_boost_timer - dt).max(0.0);
        }
        if self.jetpack_cooldown > 0.0 {
            self.jetpack_cooldown = (self.jetpack_cooldown - dt).max(0.0);
            if self.jetpack_cooldown == 0.0 {
                self.jetpack_charges = 2;
            }
        }
        if self.jetpack_fx_timer > 0.0 {
            self.jetpack_fx_timer = (self.jetpack_fx_timer - dt).max(0.0);
            if self.jetpack_fx_timer == 0.0 {
                ui::toggle_class("jetpackFlash", "active", false);
            }
        }
        if self.jetpack_boost_timer > 0.0 {
            self.jetpack_trail_timer -= dt;
            if self.jetpack_trail_timer <= 0.0 {
                self.jetpack_trail_timer = 0.065;
                let f = forward_of(self.player.yaw);
                let at = v3(self.player.pos.x - f.x * 0.55, self.player.pos.y + 0.22, self.player.pos.z - f.z * 0.55);
                self.spawn_burst(at, 0x6deeff, 5, 3.5);
            }
        }

        if self.muzzle_life > 0.0 {
            self.muzzle_life = (self.muzzle_life - dt).max(0.0);
            let k = self.muzzle_life / self.muzzle_max;
            for (i, part) in self.viewmodel.muzzle_parts.clone().into_iter().enumerate() {
                self.scene.n(part).mat.opacity = k * match i {
                    0 => 0.98,
                    1 => 0.92,
                    _ => 0.82,
                };
            }
            let base = match self.weapon_index {
                1 => 2.2,
                3 => 2.5,
                _ => 1.4,
            };
            if let Some(l) = &mut self.scene.n(self.viewmodel.muzzle_light).light {
                l.intensity = base * k;
            }
            self.muzzle_scale *= 1.0 + dt * 1.8;
            let g = self.viewmodel.muzzle_group;
            self.scene.set_scale(g, self.muzzle_scale);
            if self.muzzle_life == 0.0 {
                self.scene.set_visible(g, false);
                if let Some(l) = &mut self.scene.n(self.viewmodel.muzzle_light).light {
                    l.intensity = 0.0;
                }
            }
        }

        for p in &mut self.particles {
            if p.life > 0.0 {
                p.life -= dt;
                p.vel.y -= 7.5 * dt;
                p.vel *= p.drag;
                let k = (p.life / p.max).max(0.0);
                let n = self.scene.n(p.node);
                n.pos += p.vel * dt;
                n.mat.opacity = k;
                n.scale = Vec3::splat((0.45 + k) * 1.25);
                if p.life <= 0.0 {
                    n.visible = false;
                }
            }
        }
        for s in &mut self.shells {
            if s.life > 0.0 {
                s.life -= dt;
                s.vel.y -= 19.0 * dt;
                s.vel *= (-0.22 * dt).exp();
                s.rot += s.spin * dt;
                let n = self.scene.n(s.node);
                n.pos += s.vel * dt;
                if n.pos.y < 0.055 {
                    n.pos.y = 0.055;
                    s.vel.y = s.vel.y.abs() * 0.25;
                    s.vel.x *= 0.72;
                    s.vel.z *= 0.72;
                }
                n.rot = Quat::euler(s.rot.x, s.rot.y, s.rot.z);
                if s.life <= 0.0 {
                    n.visible = false;
                }
            }
        }
        for r in &mut self.impact_rings {
            r.life += dt;
            let t = clamp(r.life / r.max, 0.0, 1.0);
            let n = self.scene.n(r.node);
            n.scale = Vec3::splat(0.45 + t * 2.2);
            n.mat.opacity = (1.0 - t) * 0.86;
        }
        let scene = &mut self.scene;
        self.impact_rings.retain(|r| {
            let alive = r.life < r.max;
            if !alive {
                scene.remove(r.node);
            }
            alive
        });
        if let Some(map) = &mut self.map {
            for pad in &mut map.jump_pads {
                pad.ring_spin += dt * 0.7;
                scene.set_rot(pad.ring, -PI / 2.0, pad.ring_spin, 0.0);
            }
        }
        self.update_pickups(dt);
        let scene = &mut self.scene;
        self.shock_waves.retain_mut(|w| {
            w.life += dt;
            let t = clamp(w.life / w.max, 0.0, 1.0);
            let n = scene.n(w.node);
            n.scale = Vec3::splat(1.0 + t * 26.0);
            n.mat.opacity = (1.0 - t) * 0.92;
            if t >= 1.0 {
                scene.remove(w.node);
                false
            } else {
                true
            }
        });
        for t in &mut self.tracers {
            if t.life > 0.0 {
                t.life -= dt;
            }
        }
    }

    fn update_pickups(&mut self, dt: f32) {
        let Some(map) = &mut self.map else { return };
        let mut collected: Option<&'static str> = None;
        for p in &mut map.pickups {
            p.spin += dt * 1.2;
            p.core_spin += dt * 0.8;
            p.ring_spin += dt * 0.6;
            self.scene.set_rot(p.group, 0.0, p.spin, 0.0);
            self.scene.set_rot(p.core, p.core_spin, 0.0, 0.0);
            self.scene.set_rot(p.ring, PI / 2.0, 0.0, p.ring_spin);
            if !p.active {
                p.respawn -= dt;
                if p.respawn <= 0.0 {
                    p.active = true;
                    self.scene.set_visible(p.group, true);
                }
                continue;
            }
            let pl = &self.player.pos;
            if collected.is_none() && (pl.x - p.x).hypot(pl.z - p.z) < 1.8 && pl.y < 2.2 {
                collected = Some(p.kind);
                p.active = false;
                p.respawn = 18.0;
                self.scene.set_visible(p.group, false);
            }
        }
        let Some(kind) = collected else { return };
        self.audio.pickup(kind);
        match kind {
            "ammo" => {
                let mag = WEAPONS[self.weapon_index].mag;
                self.reserve = (self.reserve + 120).min(1200);
                self.ammo = mag.min(self.ammo + (mag as f32 * 0.35).ceil() as i32);
                self.show_toast("AMMO CACHE +120");
            }
            "overdrive" => {
                self.overdrive_timer = self.overdrive_timer.max(7.0);
                if self.online {
                    self.online_ability("overdrive");
                }
                self.show_toast("OVERDRIVE // 7 SEC");
            }
            "shield" => {
                self.shield_visual = self.shield_visual.max(5.0);
                self.activate_shield(true);
            }
            _ => {
                if self.online {
                    self.online_ability("repair");
                } else {
                    self.player.hp = (self.player.hp + 38.0).min(100.0);
                    self.show_toast("REPAIR CELL +38 HP");
                }
            }
        }
        self.update_weapon_hud();
    }

    // ---------------------------------------------------------------- combat

    pub fn fire(&mut self) {
        if !self.running || self.player.hp <= 0.0 || self.reload_timer > 0.0 || self.ammo <= 0 || self.fire_timer > 0.0 {
            return;
        }
        let wi = self.weapon_index;
        let w = WEAPONS[wi];
        if !w.auto && self.semi_fired {
            return;
        }
        if !w.auto {
            self.semi_fired = true;
        }
        self.ammo -= 1;
        self.weapon_ammo[wi] = self.ammo;
        self.fire_timer = 60.0 / (w.rpm * if self.overdrive_timer > 0.0 { 1.42 } else { 1.0 });
        let speed = self.player.vel.x.hypot(self.player.vel.z);
        let spread = w.spread + (speed * 0.0009).min(0.022);
        let base = self.cam_forward();
        let vy = if w.pellets > 1 { 0.72 } else { 1.0 };
        let dirs: Vec<Vec3> = (0..w.pellets)
            .map(|_| {
                (base + v3(
                    rand_range(-spread, spread),
                    rand_range(-spread * vy, spread * vy),
                    rand_range(-spread, spread),
                ))
                .normalize()
            })
            .collect();
        let origin = self.cam_pos;
        let color = match w.id {
            "nova" => 0xffbd62,
            "pulse" => 0x91a8ff,
            "lynx" => 0xffd777,
            _ => 0x6af7ff,
        };
        let muzzle = self.cam_world().transform_point(v3(0.34, -0.305, if wi == 3 { -2.02 } else { -1.67 }));
        let (len, life, opacity) = match w.id {
            "lynx" => (34.0, 0.11, 0.9),
            "nova" => (8.0, 0.045, 0.72),
            _ => (13.0, 0.045, 0.72),
        };
        for d in &dirs {
            self.tracer(muzzle, muzzle + *d * len, color, life, opacity);
        }
        self.audio.shot(wi, false, 0.0);
        self.trigger_muzzle(wi);
        if wi != 2 {
            self.spawn_shell(wi);
        }
        let (count, power) = match w.id {
            "nova" => (13, 4.6),
            "pulse" => (9, 3.1),
            "lynx" => (18, 7.5),
            _ => (7, 3.1),
        };
        self.spawn_burst(muzzle + base * 0.22, color, count, power);
        let (rk, kk) = match w.id {
            "nova" => (0.02, 0.06),
            "pulse" => (0.011, 0.038),
            "lynx" => (0.034, 0.105),
            _ => (0.007, 0.03),
        };
        self.recoil = clamp(self.recoil + rk, 0.0, 0.14);
        self.weapon_kick = (self.weapon_kick + kk).min(0.19);

        if self.online {
            self.online_fire(wi, &dirs);
            if self.ammo == 0 {
                self.start_reload();
            }
            self.update_weapon_hud();
            return;
        }
        let mut total = 0.0;
        for d in &dirs {
            let mut best = f32::INFINITY;
            let mut target: Option<(usize, bool)> = None;
            for (i, b) in self.bots.iter().enumerate() {
                if !b.alive {
                    continue;
                }
                if let Some(h) = self.physics.actor_hit(origin.to_array(), d.to_array(), b.pos.to_array(), w.range, false) {
                    if h.distance < best && !self.physics.line_blocked(origin.to_array(), d.to_array(), h.distance) {
                        best = h.distance;
                        target = Some((i, h.head));
                    }
                }
            }
            if let Some((i, head)) = target {
                let bpos = self.bots[i].pos;
                let dmg = if wi == 3 {
                    self.bots[i].hp
                } else if head {
                    w.head
                } else {
                    w.damage
                };
                self.damage_bot(i, dmg, wi);
                self.weapon_impact_fx(v3(bpos.x, bpos.y + if head { 1.78 } else { 1.05 }, bpos.z), wi, head);
                total += dmg;
                if head {
                    self.headshot_fx();
                }
            }
        }
        if total > 0.0 {
            self.hit_fx();
        }
        if self.ammo == 0 {
            self.start_reload();
        }
        self.update_weapon_hud();
    }

    fn kill_celebration(&mut self, count: u32) {
        let title = match count {
            c if c >= 5 => "RAMPAGE",
            4 => "QUAD ELIM",
            3 => "TRIPLE ELIM",
            2 => "DOUBLE ELIM",
            _ => "ELIMINATION",
        };
        ui::set_text("killTitle", title);
        let sub = if count >= 3 { format!("OVERDRIVE CHAIN // {count}X") } else { "TARGET CONFIRMED".into() };
        ui::set_text("killSub", &sub);
        ui::restart_class("killBanner", "show");
        ui::restart_class("killFlash", "pop");
        self.audio.kill();
    }

    fn damage_bot(&mut self, i: usize, dmg: f32, w: usize) {
        let b = &mut self.bots[i];
        if !b.alive {
            return;
        }
        let applied = if w == 3 { b.hp } else { dmg };
        b.hp -= applied;
        self.total_damage += applied;
        ui::set_text("damageStat", &format!("{}", self.total_damage.round()));
        ui::restart_class("hitmarker", "show");
        let b = &mut self.bots[i];
        if b.hp <= 0.0 {
            b.alive = false;
            b.respawn = if b.elite { 7.5 } else { 4.2 };
            let (root, elite, id, pos) = (b.actor.root, b.elite, b.id, b.pos);
            self.scene.set_visible(root, false);
            self.spawn_burst(v3(pos.x, 1.0, pos.z), if elite { 0xffb64d } else { 0xff4c9a }, 48, 13.0);
            self.audio.explosion(1.15);
            self.kills += 1;
            self.streak += 1;
            ui::set_text("kills", &format!("{:02}", self.kills));
            ui::set_text("streak", &self.streak.to_string());
            self.kill_celebration(self.streak);
            ui::feed(&if elite { "YOU  ›  ELITE TITAN".to_string() } else { format!("YOU  ›  HOSTILE-{id}") });
            if self.streak % 3 == 0 {
                self.overdrive_timer = 6.0;
                self.show_toast("KILL STREAK // OVERDRIVE");
            } else {
                self.show_toast(if elite { "ELITE ELIMINATED" } else { "TARGET ELIMINATED" });
            }
        }
    }

    fn headshot_fx(&mut self) {
        ui::set_text("killSub", "HEADSHOT // CRITICAL HIT");
        self.audio.headshot();
        let at = self.cam_pos + self.cam_forward() * 8.0;
        self.spawn_burst(at, 0xfff078, 16, 5.0);
    }

    fn hit_fx(&mut self) {
        self.audio.hit(false, true);
        ui::restart_class("hitmarker", "show");
    }

    pub fn start_reload(&mut self) {
        if !self.running {
            return;
        }
        let w = WEAPONS[self.weapon_index];
        if self.reload_timer > 0.0 || self.ammo == w.mag || self.reserve <= 0 || self.player.hp <= 0.0 {
            return;
        }
        self.audio.reload();
        self.reload_duration = w.reload;
        self.reload_timer = self.reload_duration;
        ui::set_style("reloadbar", "opacity", "1");
        ui::set_style("reloadfill", "width", "0%");
        self.show_toast("RELOADING");
    }

    fn update_reload(&mut self, dt: f32) {
        if self.reload_timer <= 0.0 {
            return;
        }
        self.reload_timer -= dt;
        ui::set_style("reloadfill", "width", &format!("{}%", (1.0 - self.reload_timer / self.reload_duration) * 100.0));
        if self.reload_timer <= 0.0 {
            let n = (WEAPONS[self.weapon_index].mag - self.ammo).min(self.reserve);
            self.ammo += n;
            self.reserve -= n;
            self.weapon_ammo[self.weapon_index] = self.ammo;
            self.weapon_reserve[self.weapon_index] = self.reserve;
            ui::set_text("mag", &self.ammo.to_string());
            ui::set_text("reserve", &self.reserve.to_string());
            ui::set_style("reloadbar", "opacity", "0");
            self.update_weapon_hud();
        }
    }

    fn player_damaged(&mut self, dmg: f32) {
        if self.player.invuln > 0.0 || self.player.hp <= 0.0 {
            return;
        }
        let reduced = if self.shield_visual > 0.0 { dmg * 0.42 } else { dmg };
        self.player.hp = (self.player.hp - reduced).max(0.0);
        if self.shield_visual > 0.0 {
            self.audio.shield_impact();
        } else {
            self.audio.damage();
        }
        ui::toggle_class("lowHealth", "active", self.player.hp > 0.0 && self.player.hp < 28.0);
        ui::set_style("damage", "opacity", ".68");
        ui::after(110, || ui::set_style("damage", "opacity", "0"));
        if self.player.hp <= 0.0 {
            self.streak = 0;
            ui::set_text("streak", "0");
            self.show_toast("ELIMINATED");
            ui::set_display("deathOverlay", "grid");
            ui::after(1800, || {
                with_game(|g| {
                    if g.running {
                        g.respawn_local();
                        ui::set_display("deathOverlay", "none");
                    }
                });
            });
        }
    }

    fn update_bots(&mut self, dt: f32) {
        let s = self.stage_scale();
        for i in 0..self.bots.len() {
            let b = &mut self.bots[i];
            if !b.alive {
                b.respawn -= dt;
                if b.respawn <= 0.0 {
                    let a = rand_range(0.0, PI * 2.0);
                    b.pos = v3(a.cos() * rand_range(25.0, 38.0) * s, 0.0, a.sin() * rand_range(25.0, 38.0) * s);
                    b.vel = Vec3::ZERO;
                    b.knockback_time = 0.0;
                    b.hp = b.max_hp;
                    b.alive = true;
                    let root = b.actor.root;
                    self.scene.set_visible(root, true);
                }
                continue;
            }
            b.think -= dt;
            if b.think <= 0.0 {
                b.think = rand_range(0.45, 0.9);
                b.strafe = if rand() < 0.5 { -1.0 } else { 1.0 };
            }
            let knocked = b.knockback_time > 0.0;
            if knocked {
                b.knockback_time = (b.knockback_time - dt).max(0.0);
            }
            let pp = self.player.pos;
            let steer = self.physics.steer_bot(b.pos.x, b.pos.z, pp.x, pp.z, b.strafe, b.vel.x, b.vel.z, dt, knocked);
            b.vel.x = steer.vx;
            b.vel.z = steer.vz;
            let dist = steer.distance;
            let previous_y = b.pos.y;
            b.vel.y -= 22.0 * dt;
            b.pos.y += b.vel.y * dt;
            let mut st = MotionState::new(b.pos.x, b.pos.y, b.pos.z, b.vel.x, b.vel.y, b.vel.z, false);
            self.physics.move_actor(&mut st, dt, 0.48, 1.7);
            b.pos = v3(st.x, st.y, st.z);
            b.vel = v3(st.vx, st.vy, st.vz);
            let floor = self.physics.landing_height(b.pos.x, b.pos.z, previous_y, b.pos.y, 0.48);
            if b.vel.y <= 0.0 && b.pos.y <= floor && previous_y >= floor - 0.08 {
                b.pos.y = floor;
                b.vel.y = 0.0;
            }
            let yaw = (pp.x - b.pos.x).atan2(pp.z - b.pos.z);
            let speed = b.vel.x.hypot(b.vel.z);
            let (root, pos) = (b.actor.root, b.pos);
            self.scene.set_pos(root, pos).set_rot(root, 0.0, yaw, 0.0);
            animate_actor(&mut self.scene, &self.bots[i].actor, speed, self.elapsed);
            let b = &mut self.bots[i];
            b.fire_at -= dt;
            if dist < 33.0 && b.fire_at <= 0.0 {
                b.fire_at = rand_range(0.8, 1.5);
                if rand() < clamp(0.65 - dist * 0.012, 0.25, 0.58) {
                    let from = v3(b.pos.x, 1.4 + b.pos.y, b.pos.z);
                    self.player_damaged(rand_range(5.0, 9.0));
                    let to = v3(pp.x, 1.2 + pp.y, pp.z);
                    self.tracer(from, to, 0xff5aab, 0.055, 0.78);
                }
            }
        }
    }

    pub fn activate_shield(&mut self, from_pickup: bool) {
        if !self.running || self.player.hp <= 0.0 {
            return;
        }
        if !from_pickup && self.shield_cooldown > 0.0 {
            return;
        }
        self.shield_cooldown = 12.0;
        self.shield_visual = self.shield_visual.max(3.2);
        self.audio.shield();
        let at = self.player.pos + v3(0.0, 1.0, 0.0);
        self.spawn_burst(at, 0x53dfff, 26, 5.0);
        if self.online {
            self.online_ability("shield");
        }
        self.show_toast("AEGIS SHIELD // ACTIVE");
    }

    pub fn activate_shockwave(&mut self) {
        if !self.running || self.player.hp <= 0.0 || self.shock_cooldown > 0.0 {
            return;
        }
        self.shock_cooldown = 3.0;
        let origin = self.player.pos;
        self.shockwave_fx(origin, 0x5cf4ff);
        if self.online {
            self.online_shockwave();
            self.show_toast("SHOCKWAVE // LAUNCH");
            return;
        }
        for i in 0..self.bots.len() {
            let b = &mut self.bots[i];
            if !b.alive || (b.pos.x - origin.x).hypot(b.pos.z - origin.z) >= 18.0 {
                continue;
            }
            let (mut dx, mut dz) = (b.pos.x - origin.x, b.pos.z - origin.z);
            let mut dist = dx.hypot(dz);
            if dist < 0.001 {
                dx = (b.id as f32 * 2.13).sin();
                dz = (b.id as f32 * 2.13).cos();
                dist = dx.hypot(dz).max(1e-6);
            }
            let falloff = 1.0 - dist / 18.0;
            let force = 19.0 + 11.0 * falloff;
            b.vel.x += dx / dist * force;
            b.vel.z += dz / dist * force;
            b.vel.y = b.vel.y.max(15.0 + 7.0 * falloff);
            b.knockback_time = 1.05;
            self.damage_bot(i, 72.0, self.weapon_index);
        }
        self.show_toast("SHOCKWAVE // LAUNCH");
    }

    pub fn switch_weapon(&mut self, i: usize) {
        if !self.running || i >= WEAPONS.len() || i == self.weapon_index || self.reload_timer > 0.0 || self.player.hp <= 0.0 {
            return;
        }
        self.set_sniper_aiming(false);
        self.audio.switch();
        self.weapon_ammo[self.weapon_index] = self.ammo;
        self.weapon_reserve[self.weapon_index] = self.reserve;
        self.weapon_index = i;
        self.semi_fired = false;
        self.ammo = self.weapon_ammo[i];
        self.reserve = self.weapon_reserve[i];
        self.fire_timer = 0.0;
        let scales = [v3(1.0, 1.0, 1.0), v3(1.18, 1.08, 1.08), v3(0.9, 0.94, 0.92), v3(1.02, 1.04, 1.15)];
        self.weapon_scale = scales[i];
        self.scene.set_visible(self.viewmodel.sniper_kit, i == 3);
        self.scene.n(self.viewmodel.side).mat.set_color([0x59f5ff, 0xffb65e, 0x9a9cff, 0xffd777][i]);
        self.scene.n(self.viewmodel.stripe).mat.set_color([0xff398e, 0xff4d68, 0x55d8ff, 0xffe9a6][i]);
        self.update_weapon_hud();
        self.show_toast(&format!("{} EQUIPPED", WEAPONS[i].name));
    }

    pub fn next_weapon(&mut self) {
        self.switch_weapon((self.weapon_index + 1) % WEAPONS.len());
    }

    fn update_weapon_hud(&self) {
        let w = WEAPONS[self.weapon_index];
        ui::set_text("mag", &self.ammo.to_string());
        ui::set_text("reserve", &self.reserve.to_string());
        ui::set_text("weaponName", w.name);
        let sub = if self.weapon_index == 3 {
            format!("BOLT ACTION // ONE SHOT KILL // {}M", w.range)
        } else {
            format!("{} // {} RPM // {}M", if w.auto { "FULL AUTO" } else { "SEMI AUTO" }, w.rpm, w.range)
        };
        ui::set_text("ammoSub", &sub);
    }

    fn update_ability_hud(&self) {
        for (id, parent, t) in [("shieldState", "shieldAbility", self.shield_cooldown), ("shockState", "shockAbility", self.shock_cooldown)] {
            ui::set_text(id, &if t > 0.0 { format!("{t:.1}s") } else { "READY".into() });
            ui::toggle_class(parent, "cool", t > 0.0);
        }
        ui::set_disabled("shockAbility", self.shock_cooldown > 0.05);
        let brake = if self.air_brake_active {
            format!("HOLD {:.1}s", (2.0 - self.air_brake_elapsed).max(0.0))
        } else if self.air_brake_cooldown > 0.0 {
            format!("{:.1}s", self.air_brake_cooldown)
        } else {
            "READY".into()
        };
        ui::set_text("airBrakeState", &brake);
        ui::toggle_class("airBrakeAbility", "active", self.air_brake_active);
        ui::toggle_class("airBrakeAbility", "cool", !self.air_brake_active && self.air_brake_cooldown > 0.0);
        let jet = if self.jetpack_cooldown > 0.0 {
            format!("{:.1}s", self.jetpack_cooldown)
        } else {
            format!("{}/2", self.jetpack_charges)
        };
        ui::set_text("jetpackState", &jet);
        ui::toggle_class("jetpackAbility", "cool", self.jetpack_cooldown > 0.0);
    }

    fn update_hud(&mut self, dt: f32) {
        // Cooldowns tick on every simulation step, not only on throttled HUD refreshes.
        if self.shield_cooldown > 0.0 {
            self.shield_cooldown = (self.shield_cooldown - dt).max(0.0);
        }
        if self.shock_cooldown > 0.0 {
            self.shock_cooldown = (self.shock_cooldown - dt).max(0.0);
        }
        if self.overdrive_timer > 0.0 {
            self.overdrive_timer = (self.overdrive_timer - dt).max(0.0);
        }
        if self.toast_timer > 0.0 {
            self.toast_timer -= dt;
            if self.toast_timer <= 0.0 {
                ui::toggle_class("toast", "show", false);
            }
        }
        self.ui_timer += dt;
        if self.ui_timer < 0.08 {
            return;
        }
        self.ui_timer = 0.0;
        if !self.online {
            let hp = self.player.hp;
            ui::set_text("hp", &(hp.ceil() as i32).to_string());
            ui::set_style("hpbar", "width", &format!("{}%", hp / self.max_hp() * 100.0));
            ui::toggle_class("lowHealth", "active", hp > 0.0 && hp < 28.0);
            ui::set_display("deathOverlay", if hp <= 0.0 { "grid" } else { "none" });
        } else if let Some(row) = self.online_hud_row() {
            let (hp, max, kills) = (row.hp, row.max_hp, row.kills);
            ui::set_text("hp", &(hp.ceil() as i32).to_string());
            ui::set_style("hpbar", "width", &format!("{}%", hp / max * 100.0));
            ui::set_text("kills", &format!("{kills:02}"));
        }
        ui::set_text("mag", &self.ammo.to_string());
        ui::set_text("reserve", &self.reserve.to_string());
        let secs = self.match_time.ceil().max(0.0) as i32;
        ui::set_text("timer", &format!("{:02}:{:02}", secs / 60, secs % 60));
        self.update_ability_hud();
    }

    // ---------------------------------------------------------------- input devices

    fn poll_gamepad(&mut self, dt: f32) {
        let Ok(pads) = ui::window().navigator().get_gamepads() else {
            self.pad_move = (0.0, 0.0);
            self.pad_look = (0.0, 0.0);
            self.pad_fire = false;
            return;
        };
        let mut pad: Option<web_sys::Gamepad> = None;
        if let Some(i) = self.gamepad_index {
            pad = pads.get(i).dyn_into().ok();
        }
        if pad.is_none() {
            pad = pads.iter().find_map(|p| p.dyn_into::<web_sys::Gamepad>().ok());
            self.gamepad_index = pad.as_ref().map(|p| p.index());
        }
        let Some(pad) = pad else {
            self.pad_move = (0.0, 0.0);
            self.pad_look = (0.0, 0.0);
            self.pad_fire = false;
            return;
        };
        let dead = |v: f32| if v.abs() < 0.14 { 0.0 } else { v.signum() * ((v.abs() - 0.14) / 0.86) };
        let axes = pad.axes();
        let axis = |i: u32| axes.get(i).as_f64().unwrap_or(0.0) as f32;
        self.pad_move = (dead(axis(0)), -dead(axis(1)));
        self.pad_look = (dead(axis(2)), dead(axis(3)));
        if self.running {
            let sens = if self.sniper_aiming { self.profile.sniper_sensitivity } else { self.profile.sensitivity };
            self.player.yaw -= self.pad_look.0 * 2.35 * dt * (sens / 0.00225);
            self.player.pitch = clamp(self.player.pitch + self.pad_look.1 * 1.75 * dt * (sens / 0.00225), -1.42, 1.42);
        }
        let buttons: Vec<(bool, f32)> = pad
            .buttons()
            .iter()
            .map(|b| b.dyn_into::<web_sys::GamepadButton>().map(|b| (b.pressed(), b.value() as f32)).unwrap_or((false, 0.0)))
            .collect();
        let pressed = |i: usize| buttons.get(i).map(|b| b.0).unwrap_or(false);
        let edge = |i: usize, prev: &Vec<bool>| pressed(i) && !prev.get(i).copied().unwrap_or(false);
        self.pad_fire = pressed(7) || buttons.get(7).map(|b| b.1 > 0.22).unwrap_or(false);
        let prev = self.gamepad_prev.clone();
        if self.running {
            if edge(0, &prev) {
                self.touch.jump = true;
            }
            if edge(1, &prev) {
                self.toggle_crouch();
            }
            if edge(2, &prev) {
                self.start_reload();
            }
            if edge(3, &prev) {
                self.next_weapon();
            }
            if edge(4, &prev) {
                self.activate_shield(false);
            }
            if edge(5, &prev) {
                self.activate_shockwave();
            }
            if edge(6, &prev) && self.weapon_index == 3 {
                self.set_sniper_aiming(true);
            }
            if !pressed(6) && self.sniper_aiming {
                self.set_sniper_aiming(false);
            }
            if pressed(10) {
                self.keys.insert("ShiftLeft".into());
            } else {
                self.keys.remove("ShiftLeft");
            }
        }
        self.gamepad_prev = buttons.iter().map(|b| b.0).collect();
    }

    // ---------------------------------------------------------------- frame

    fn simulate(&mut self, dt: f32) {
        if !self.running || self.game_over {
            return;
        }
        self.match_time -= dt;
        if self.match_time <= 0.0 {
            self.match_time = 0.0;
            if !self.online || self.is_host() {
                self.finish_match("MATCH COMPLETE", "TIME LIMIT");
            }
        }
        if self.game_over {
            return;
        }
        self.poll_gamepad(dt);
        self.update_player(dt);
        if !self.online {
            self.update_bots(dt);
        }
        self.update_reload(dt);
        if (self.mouse_down || self.pad_fire) && self.ammo > 0 && self.reload_timer <= 0.0 && self.player.hp > 0.0 {
            self.fire();
        }
        self.update_effects(dt);
        self.update_net(dt);
        self.update_hud(dt);
        if self.player.hp > 0.0 && self.player.grounded && self.player.vel.x.hypot(self.player.vel.z) > 3.0 {
            self.footstep_clock -= dt;
            if self.footstep_clock <= 0.0 {
                self.footstep_clock = 0.42;
                self.audio.footstep();
            }
        }
    }

    fn pixel_ratio(&self) -> f64 {
        let scale = match self.profile.quality.as_str() {
            "low" => 0.72,
            "high" => 1.0,
            "ultra" => 1.2,
            _ => 0.88,
        };
        (ui::window().device_pixel_ratio() * scale).min(1.35)
    }

    fn render(&mut self) {
        let w = ui::window();
        let (cw, ch) = (
            w.inner_width().ok().and_then(|v| v.as_f64()).unwrap_or(800.0),
            w.inner_height().ok().and_then(|v| v.as_f64()).unwrap_or(600.0),
        );
        let pr = self.pixel_ratio();
        self.renderer.resize((cw * pr).round().max(1.0) as u32, (ch * pr).round().max(1.0) as u32);
        for t in &self.tracers {
            if t.life > 0.0 {
                self.renderer.push_line(t.a, t.b, t.color, t.opacity);
            }
        }
        self.scene.update(&mut self.draws, &mut self.lights);
        let (bg, fog) = self.map.as_ref().map(|m| (m.background, m.fog)).unwrap_or((0x070b18, 0x080d1d));
        let q = self.profile.quality.as_str();
        let fog_density = if self.active_map == "jungle" {
            if q == "low" { 0.012 } else { 0.018 }
        } else {
            0.011
        };
        let exposure = match q {
            "low" => 1.05,
            "ultra" => 1.28,
            _ => 1.18,
        };
        let srgb = |hex: u32| [((hex >> 16) & 255) as f32 / 255.0, ((hex >> 8) & 255) as f32 / 255.0, (hex & 255) as f32 / 255.0];
        let env = Environment {
            background: srgb(bg),
            fog_color: hex_linear(fog),
            fog_density,
            exposure,
            hemi_sky: hex_linear(0x8ebdff) * 1.05,
            hemi_ground: hex_linear(0x12172c) * 1.05,
            dir_lights: [
                (v3(-16.0, 28.0, 12.0).normalize(), hex_linear(0xd5f3ff) * 1.45),
                (v3(8.0, 12.0, -30.0).normalize(), hex_linear(0x76dfff) * 0.45),
            ],
        };
        let cam = Camera {
            world: self.cam_world(),
            fov: self.cam_fov,
            aspect: (cw / ch.max(1.0)) as f32,
            near: 0.06,
            far: 180.0,
        };
        let grid: Vec<StaticLines> = self
            .map
            .as_ref()
            .and_then(|m| m.grid)
            .map(|id| StaticLines { id, model: Mat4::compose(v3(0.0, -0.055, 0.0), Quat::IDENTITY, v3(2.0, 1.0, 2.0)), opacity: 0.3 })
            .into_iter()
            .collect();
        self.renderer.render(&self.draws, &self.lights, &grid, &env, &cam);
    }

    /// One animation frame. Returns false when the loop should stop.
    pub fn frame(&mut self, now: f64) -> bool {
        if !self.running {
            self.loop_active = false;
            return false;
        }
        let cap = self.profile.fps_limit;
        if cap > 0.0 && self.last_render_at > 0.0 && now - self.last_render_at < 1000.0 / cap as f64 - 0.35 {
            return true;
        }
        self.last_render_at = now;
        let elapsed = (((now - self.last_frame) / 1000.0) as f32).min(0.05);
        self.last_frame = now;
        self.elapsed = ((now - self.clock_start) / 1000.0) as f32;
        self.accumulator += elapsed;
        let mut steps = 0;
        while self.accumulator >= FIXED_DT && steps < 4 {
            self.simulate(FIXED_DT);
            self.accumulator -= FIXED_DT;
            steps += 1;
        }
        if steps == 4 {
            self.accumulator = 0.0;
        }
        self.render();
        true
    }

    pub fn reset_clock(&mut self) {
        self.last_frame = ui::now_ms();
        self.accumulator = 0.0;
    }

    pub fn apply_volume(&mut self) {
        self.audio.set_volume(self.profile.volume);
    }

    pub fn is_sniper(&self) -> bool {
        self.weapon_index == 3
    }

    pub fn player_alive(&self) -> bool {
        self.player.hp > 0.0
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn forward_and_right_are_orthogonal_unit_vectors() {
        for yaw in [0.0, 0.7, -2.1, 3.0] {
            let f = forward_of(yaw);
            let r = right_of(yaw);
            assert!((f.length() - 1.0).abs() < 1e-5);
            assert!(f.dot(r).abs() < 1e-5);
        }
    }

    #[test]
    fn weapon_table_matches_original_balance() {
        assert_eq!(WEAPONS[0].mag, 160);
        assert_eq!(WEAPONS[1].pellets, 9);
        assert!(!WEAPONS[3].auto);
        assert_eq!(WEAPONS[3].range, 150.0);
    }
}
