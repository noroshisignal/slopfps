//! Online free-for-all over PeerJS (loaded from the CDN, PeerJS Cloud signaling).
//!
//! Same host-authoritative protocol as the original JavaScript client:
//! guests send 30 Hz `state` snapshots, `shot` and `ability` events; the host
//! resolves hits and damage and broadcasts `world` snapshots plus FX events.

use std::collections::{HashMap, HashSet, VecDeque};

use js_sys::{Array, Function, Object, Reflect};
use wasm_bindgen::prelude::*;
use wasm_bindgen::JsCast;

use super::{Game, WEAPONS};
use crate::math::{clamp, lerp_angle, parse_hex_color, v3, Vec3, PI};
use crate::profile::{char_def, CHARACTERS, SKINS};
use crate::ui;
use crate::world::{animate_actor, make_actor, rand, rand_range, Actor, Builder};

const PLAYER_LIMIT: usize = 6;
const NET_HZ: f32 = 30.0;
const INTERP_DELAY: f64 = 105.0;
const PALETTE: [u32; 6] = [0x39dfff, 0xff4c9a, 0xb76cff, 0xffb64a, 0x74ff9b, 0xff6c59];

// ------------------------------------------------------------------ PeerJS bindings

#[wasm_bindgen]
extern "C" {
    #[derive(Clone)]
    pub type Peer;
    #[wasm_bindgen(constructor, catch)]
    fn new(id: &JsValue, opts: &JsValue) -> Result<Peer, JsValue>;
    #[wasm_bindgen(method)]
    fn on(this: &Peer, event: &str, cb: &Function);
    #[wasm_bindgen(method)]
    fn connect(this: &Peer, id: &str, opts: &JsValue) -> DataConnection;
    #[wasm_bindgen(method)]
    fn destroy(this: &Peer);

    #[derive(Clone)]
    pub type DataConnection;
    #[wasm_bindgen(method, js_name = on)]
    fn on_conn(this: &DataConnection, event: &str, cb: &Function);
    #[wasm_bindgen(method, catch)]
    fn send(this: &DataConnection, data: &JsValue) -> Result<(), JsValue>;
    #[wasm_bindgen(method)]
    fn close(this: &DataConnection);
    #[wasm_bindgen(method, getter)]
    fn open(this: &DataConnection) -> bool;
    #[wasm_bindgen(method, getter)]
    fn peer(this: &DataConnection) -> String;
}

fn peerjs_loaded() -> bool {
    Reflect::get(&ui::window(), &"Peer".into()).map(|v| v.is_function()).unwrap_or(false)
}

fn cb0(f: impl FnMut() + 'static) -> Function {
    Closure::<dyn FnMut()>::new(f).into_js_value().unchecked_into()
}

fn cb1(f: impl FnMut(JsValue) + 'static) -> Function {
    Closure::<dyn FnMut(JsValue)>::new(f).into_js_value().unchecked_into()
}

fn try_send(c: &DataConnection, p: &JsValue) {
    if c.open() {
        let _ = c.send(p);
    }
}

// ------------------------------------------------------------------ JS object helpers

struct O(Object);

impl O {
    fn new(t: &str) -> O {
        let o = O(Object::new());
        o.s("t", t)
    }
    fn set(self, k: &str, v: JsValue) -> O {
        let _ = Reflect::set(&self.0, &k.into(), &v);
        self
    }
    fn s(self, k: &str, v: &str) -> O {
        self.set(k, v.into())
    }
    fn n(self, k: &str, v: f64) -> O {
        self.set(k, v.into())
    }
    fn b(self, k: &str, v: bool) -> O {
        self.set(k, v.into())
    }
    fn js(self) -> JsValue {
        self.0.into()
    }
}

fn get(o: &JsValue, k: &str) -> JsValue {
    Reflect::get(o, &k.into()).unwrap_or(JsValue::UNDEFINED)
}
fn gf(o: &JsValue, k: &str) -> Option<f64> {
    get(o, k).as_f64().filter(|v| v.is_finite())
}
/// `Number(x) || 0` semantics.
fn gn(o: &JsValue, k: &str) -> f32 {
    gf(o, k).unwrap_or(0.0) as f32
}
fn gs(o: &JsValue, k: &str) -> Option<String> {
    get(o, k).as_string()
}
fn gb(o: &JsValue, k: &str) -> bool {
    get(o, k).is_truthy()
}
fn safe_int(v: Option<f64>) -> Option<f64> {
    v.filter(|v| v.fract() == 0.0 && v.abs() <= 9_007_199_254_740_991.0)
}

fn id_number(id: &str) -> usize {
    id.chars().filter(|c| c.is_ascii_digit()).collect::<String>().parse().unwrap_or(0)
}

fn palette_color(id: &str) -> u32 {
    let n = if id == "host" { 0 } else { id_number(id).clamp(1, 5) };
    PALETTE[n % PALETTE.len()]
}

pub fn player_name(id: &str) -> String {
    if id == "host" {
        "HOST".into()
    } else {
        match id_number(id) {
            0 => "PLAYER ?".into(),
            n => format!("PLAYER {n}"),
        }
    }
}

// ------------------------------------------------------------------ roster rows

#[derive(Clone, Debug, Default)]
pub struct Row {
    pub id: String,
    pub name: String,
    pub color: String,
    pub character: String,
    pub body_skin: String,
    pub x: f32,
    pub y: f32,
    pub z: f32,
    pub yaw: f32,
    pub pitch: f32,
    pub vx: f32,
    pub vy: f32,
    pub vz: f32,
    pub hp: f32,
    pub max_hp: f32,
    pub kills: u32,
    pub score: u32,
    pub streak: u32,
    pub respawn: f32,
    pub shield: f32,
    pub overdrive: f32,
    pub repair_lock: f32,
    pub shock_cooldown: f32,
    pub crouch: bool,
    pub air_brake: bool,
    pub q: f64,
}

impl Row {
    fn to_js(&self) -> JsValue {
        let o = O(Object::new())
            .s("id", &self.id)
            .s("name", &self.name)
            .s("color", &self.color)
            .s("character", &self.character)
            .s("bodySkin", &self.body_skin);
        o.n("x", self.x as f64)
            .n("y", self.y as f64)
            .n("z", self.z as f64)
            .n("yaw", self.yaw as f64)
            .n("pitch", self.pitch as f64)
            .n("vx", self.vx as f64)
            .n("vy", self.vy as f64)
            .n("vz", self.vz as f64)
            .n("hp", self.hp as f64)
            .n("maxHp", self.max_hp as f64)
            .n("kills", self.kills as f64)
            .n("score", self.score as f64)
            .n("streak", self.streak as f64)
            .n("respawn", self.respawn as f64)
            .n("shield", self.shield as f64)
            .n("overdrive", self.overdrive as f64)
            .n("repairLock", self.repair_lock as f64)
            .n("shockCooldown", self.shock_cooldown as f64)
            .b("crouch", self.crouch)
            .b("airBrake", self.air_brake)
            .n("q", self.q)
            .js()
    }

    fn from_js(v: &JsValue) -> Option<Row> {
        if !v.is_object() {
            return None;
        }
        let id = gs(v, "id")?;
        let u = |k: &str| gf(v, k).unwrap_or(0.0).max(0.0) as u32;
        Some(Row {
            name: gs(v, "name").unwrap_or_default(),
            color: gs(v, "color").unwrap_or_default(),
            character: gs(v, "character").unwrap_or_else(|| "vanguard".into()),
            body_skin: gs(v, "bodySkin").unwrap_or_else(|| "standard".into()),
            x: gn(v, "x"),
            y: gn(v, "y"),
            z: gn(v, "z"),
            yaw: gn(v, "yaw"),
            pitch: gn(v, "pitch"),
            vx: gn(v, "vx"),
            vy: gn(v, "vy"),
            vz: gn(v, "vz"),
            hp: gn(v, "hp"),
            max_hp: gf(v, "maxHp").map(|v| v as f32).filter(|v| *v > 0.0).unwrap_or(100.0),
            kills: u("kills"),
            score: u("score"),
            streak: u("streak"),
            respawn: gn(v, "respawn"),
            shield: gn(v, "shield"),
            overdrive: gn(v, "overdrive"),
            repair_lock: gn(v, "repairLock"),
            shock_cooldown: gn(v, "shockCooldown"),
            crouch: gb(v, "crouch"),
            air_brake: gb(v, "airBrake"),
            q: gf(v, "q").unwrap_or(0.0),
            id,
        })
    }
}

struct Sample {
    x: f32,
    y: f32,
    z: f32,
    yaw: f32,
    vx: f32,
    vz: f32,
    air_brake: bool,
    at: f64,
}

pub struct Remote {
    actor: Actor,
    samples: VecDeque<Sample>,
    state: Row,
    cosmetic_key: String,
}

struct HostEntry {
    peer_id: String,
    id: String,
    conn: DataConnection,
    state_seq: f64,
    last_shot_at: f64,
    last_state_at: f64,
}

#[derive(Default)]
pub struct Net {
    peer: Option<Peer>,
    conn: Option<DataConnection>,
    hosts: Vec<HostEntry>,
    pending: HashSet<String>,
    pub room_code: String,
    pub is_host: bool,
    pub my_id: String,
    pub roster: Vec<Row>,
    remotes: HashMap<String, Remote>,
    world_seq: f64,
    last_world_seq: f64,
    seq: f64,
    shot_seq: f64,
    net_timer: f32,
    ping_sent: f64,
    seen_shots: VecDeque<String>,
    seen_fx: VecDeque<String>,
    last_hud_kills: u32,
    remote_audio_clock: HashMap<String, f64>,
}

impl Net {
    pub fn new() -> Net {
        Net { my_id: "host".into(), is_host: true, ..Default::default() }
    }
    fn row(&self, id: &str) -> Option<&Row> {
        self.roster.iter().find(|r| r.id == id)
    }
    fn row_mut(&mut self, id: &str) -> Option<&mut Row> {
        self.roster.iter_mut().find(|r| r.id == id)
    }
    fn entry(&self, id: &str) -> Option<&HostEntry> {
        self.hosts.iter().find(|e| e.id == id)
    }
}

fn remember(seen: &mut VecDeque<String>, key: String) -> bool {
    if seen.contains(&key) {
        return false;
    }
    seen.push_back(key);
    if seen.len() > 1024 {
        seen.pop_front();
    }
    true
}

fn set_net_status(s: &str) {
    ui::set_text("netStatus", s);
}

fn parse_dirs(p: &JsValue, w: usize) -> Option<Vec<Vec3>> {
    let d = get(p, "d");
    if !Array::is_array(&d) {
        return None;
    }
    let d: Array = d.unchecked_into();
    if d.length() as usize != WEAPONS[w].pellets {
        return None;
    }
    let mut out = Vec::new();
    for v in d.iter() {
        if !Array::is_array(&v) {
            return None;
        }
        let a: Array = v.unchecked_into();
        if a.length() != 3 {
            return None;
        }
        let c: Vec<f64> = a.iter().filter_map(|x| x.as_f64().filter(|x| x.is_finite())).collect();
        if c.len() != 3 {
            return None;
        }
        out.push(v3(c[0] as f32, c[1] as f32, c[2] as f32));
    }
    Some(out)
}

fn dirs_js(dirs: &[Vec3]) -> JsValue {
    dirs.iter()
        .map(|d| Array::of3(&(d.x as f64).into(), &(d.y as f64).into(), &(d.z as f64).into()))
        .collect::<Array>()
        .into()
}

fn weapon_of(p: &JsValue) -> Option<usize> {
    gf(p, "w").filter(|w| w.fract() == 0.0 && *w >= 0.0 && (*w as usize) < WEAPONS.len()).map(|w| w as usize)
}

// ------------------------------------------------------------------ game integration

impl Game {
    pub fn is_host(&self) -> bool {
        self.net.is_host
    }

    pub(super) fn my_slot(&self) -> usize {
        if self.net.my_id == "host" {
            0
        } else {
            id_number(&self.net.my_id).clamp(1, 5)
        }
    }

    fn slot_of(id: &str) -> usize {
        if id == "host" {
            0
        } else {
            id_number(id).clamp(1, 5)
        }
    }

    pub(super) fn make_row(&self, id: &str) -> Row {
        let (x, z, yaw) = self.spawn_point(Self::slot_of(id));
        let n = if id == "host" { 0 } else { id_number(id).max(1) };
        let is_local = id == self.net.my_id || id == "host";
        let character = if is_local { self.profile.character.clone() } else { "vanguard".into() };
        let max_hp = char_def(&character).hp;
        Row {
            id: id.into(),
            name: if is_local {
                if self.profile.name.is_empty() { "OPERATOR".into() } else { self.profile.name.clone() }
            } else if id == "host" {
                "HOST".into()
            } else {
                format!("PLAYER {n}")
            },
            color: if is_local { self.profile.color.clone() } else { format!("#{:06x}", PALETTE[n % PALETTE.len()]) },
            character,
            body_skin: if is_local { self.profile.body_skin.clone() } else { "standard".into() },
            x,
            z,
            yaw,
            hp: max_hp,
            max_hp,
            ..Row::default()
        }
    }

    pub fn start_solo(&mut self) {
        self.close_peer();
        self.net.is_host = true;
        self.net.my_id = "host".into();
        self.start_game(false);
    }

    /// Called from `start_game` after actors are cleared.
    pub(super) fn init_online_roster(&mut self) {
        self.net.world_seq = 0.0;
        self.net.last_world_seq = 0.0;
        self.net.seq = 0.0;
        self.net.shot_seq = 0.0;
        self.net.net_timer = 0.0;
        self.net.ping_sent = 0.0;
        self.net.seen_shots.clear();
        self.net.seen_fx.clear();
        self.net.last_hud_kills = 0;
        self.net.remote_audio_clock.clear();
        self.net.roster.clear();
        if !self.online {
            return;
        }
        if self.net.is_host {
            let mut ids = vec!["host".to_string()];
            ids.extend(self.net.hosts.iter().map(|e| e.id.clone()));
            for id in ids {
                let row = self.make_row(&id);
                self.net.roster.push(row);
            }
            let rows: Vec<Row> = self.net.roster.iter().filter(|r| r.id != "host").cloned().collect();
            for r in rows {
                self.ensure_remote(&r.id, Some(&r));
            }
        } else {
            let row = self.make_row(&self.net.my_id.clone());
            self.net.roster.push(row);
        }
    }

    pub(super) fn clear_remotes(&mut self) {
        for (_, r) in self.net.remotes.drain() {
            self.scene.remove(r.actor.root);
        }
    }

    pub fn close_peer(&mut self) {
        for e in self.net.hosts.drain(..) {
            e.conn.close();
        }
        self.net.pending.clear();
        if let Some(c) = self.net.conn.take() {
            c.close();
        }
        if let Some(p) = self.net.peer.take() {
            p.destroy();
        }
        self.clear_remotes();
        self.net.room_code.clear();
        self.net.roster.clear();
        self.net.my_id = "host".into();
        self.net.last_world_seq = 0.0;
    }

    // -------------------------------------------------------------- room setup

    pub fn host_room(&mut self) {
        self.audio.unlock();
        if !peerjs_loaded() {
            set_net_status("PeerJSを読み込めません。CDN接続を確認してください。");
            return;
        }
        self.close_peer();
        self.net.is_host = true;
        self.net.my_id = "host".into();
        const CHARS: &[u8] = b"ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
        let code: String = (0..6).map(|_| CHARS[(rand() * CHARS.len() as f32) as usize % CHARS.len()] as char).collect();
        self.net.room_code = code.clone();
        set_net_status(&format!("ROOM {code} を作成中... 最大6人"));
        let opts = O(Object::new()).n("debug", 0.0).js();
        let peer = match Peer::new(&format!("slopshooter-{code}").into(), &opts) {
            Ok(p) => p,
            Err(e) => {
                set_net_status(&format!("接続エラー: {}", e.as_string().unwrap_or_default()));
                return;
            }
        };
        let c2 = code.clone();
        peer.on(
            "open",
            &cb1(move |_| {
                set_net_status(&format!("ROOM CODE: {c2} // 参加者を待っています 1/6"));
                let c3 = c2.clone();
                super::with_game(|g| g.show_toast(&format!("ROOM {c3} CREATED")));
            }),
        );
        peer.on(
            "connection",
            &cb1(|c| {
                let c: DataConnection = c.unchecked_into();
                super::with_game(|g| g.on_host_connection(c));
            }),
        );
        peer.on("error", &cb1(|e| set_net_status(&format!("接続エラー: {}", gs(&e, "type").unwrap_or_default()))));
        self.net.peer = Some(peer);
    }

    pub fn join_room(&mut self) {
        self.audio.unlock();
        let code = ui::input_value("joinCode").trim().to_uppercase();
        if code.len() != 6 || !code.chars().all(|c| c.is_ascii_alphanumeric()) {
            set_net_status("6文字のルームコードを入力してください。");
            return;
        }
        if !peerjs_loaded() {
            set_net_status("PeerJSを読み込めません。CDN接続を確認してください。");
            return;
        }
        self.close_peer();
        self.net.is_host = false;
        set_net_status(&format!("ROOM {code} に接続中..."));
        let opts = O(Object::new()).n("debug", 0.0).js();
        let peer = match Peer::new(&JsValue::UNDEFINED, &opts) {
            Ok(p) => p,
            Err(e) => {
                set_net_status(&format!("接続エラー: {}", e.as_string().unwrap_or_default()));
                return;
            }
        };
        peer.on(
            "open",
            &cb1(move |_| {
                let code = code.clone();
                super::with_game(|g| {
                    g.audio.unlock();
                    let Some(peer) = g.net.peer.clone() else { return };
                    let opts = O(Object::new()).b("reliable", true).s("serialization", "json").js();
                    let c = peer.connect(&format!("slopshooter-{code}"), &opts);
                    g.on_guest_connection(c);
                });
            }),
        );
        peer.on(
            "error",
            &cb1(|e| set_net_status(&format!("接続エラー: {}。コードを確認してください。", gs(&e, "type").unwrap_or_default()))),
        );
        self.net.peer = Some(peer);
    }

    fn room_status(&self) -> String {
        format!("ROOM {} // {}/6 OPERATORS", self.net.room_code, self.net.hosts.len() + 1)
    }

    fn on_host_connection(&mut self, c: DataConnection) {
        if self.net.hosts.len() + self.net.pending.len() >= PLAYER_LIMIT - 1 {
            let c2 = c.clone();
            c.on_conn(
                "open",
                &cb0(move || {
                    let _ = c2.send(&O::new("reject").s("reason", "ROOM_FULL").js());
                    let c3 = c2.clone();
                    ui::after(120, move || c3.close());
                }),
            );
            return;
        }
        let peer_id = c.peer();
        self.net.pending.insert(peer_id.clone());
        let (c2, p2) = (c.clone(), peer_id.clone());
        c.on_conn(
            "open",
            &cb0(move || {
                let (c, p) = (c2.clone(), p2.clone());
                super::with_game(|g| g.host_conn_open(c, p));
            }),
        );
        let p3 = peer_id.clone();
        c.on_conn(
            "data",
            &cb1(move |data| {
                let p = p3.clone();
                super::with_game(|g| g.handle_host_packet(&p, &data));
            }),
        );
        let p4 = peer_id;
        c.on_conn(
            "close",
            &cb0(move || {
                let p = p4.clone();
                super::with_game(|g| g.host_conn_close(&p));
            }),
        );
        c.on_conn("error", &cb1(|e| set_net_status(&format!("通信エラー: {}", e.as_string().unwrap_or_else(|| "?".into())))));
    }

    fn host_conn_open(&mut self, c: DataConnection, peer_id: String) {
        self.net.pending.remove(&peer_id);
        let mut slot = 1;
        while self.net.hosts.iter().any(|e| e.id == format!("p{slot}")) && slot < PLAYER_LIMIT {
            slot += 1;
        }
        let id = format!("p{slot}");
        self.net.hosts.push(HostEntry {
            peer_id,
            id: id.clone(),
            conn: c.clone(),
            state_seq: -1.0,
            last_shot_at: 0.0,
            last_state_at: 0.0,
        });
        if !self.running || !self.online {
            self.net.is_host = true;
            self.net.my_id = "host".into();
            self.start_game(true);
        }
        if self.net.row(&id).is_none() {
            let row = self.make_row(&id);
            self.net.roster.push(row.clone());
            self.ensure_remote(&id, Some(&row));
        }
        let welcome = O::new("welcome").s("id", &id).set("players", self.serialize_world()).s("map", &self.active_map.clone()).js();
        try_send(&c, &welcome);
        if self.game_over {
            try_send(
                &c,
                &O::new("matchEnd")
                    .set("winner", JsValue::NULL)
                    .s("title", "MATCH COMPLETE")
                    .s("subtitle", "WAITING FOR NEXT ROUND")
                    .js(),
            );
        }
        set_net_status(&self.room_status());
        ui::set_text("roomLabel", &format!("ROOM {}", self.net.room_code));
        self.show_toast(&format!("{} JOINED", id.to_uppercase()));
        self.broadcast_world();
    }

    fn host_conn_close(&mut self, peer_id: &str) {
        self.net.pending.remove(peer_id);
        let Some(i) = self.net.hosts.iter().position(|e| e.peer_id == peer_id) else { return };
        let entry = self.net.hosts.remove(i);
        self.net.roster.retain(|r| r.id != entry.id);
        if let Some(r) = self.net.remotes.remove(&entry.id) {
            self.scene.remove(r.actor.root);
        }
        let n = self.net.hosts.len() + 1;
        set_net_status(&format!("PLAYER LEFT // {n}/6"));
        ui::set_text("roomLabel", &format!("ROOM {} // {n}/6", self.net.room_code));
        self.broadcast_world();
        self.render_scoreboard();
    }

    fn on_guest_connection(&mut self, c: DataConnection) {
        c.on_conn("open", &cb0(|| set_net_status("ルームに接続。ホストから参加情報を受信中...")));
        c.on_conn(
            "data",
            &cb1(|data| {
                super::with_game(|g| g.on_guest_data(&data));
            }),
        );
        c.on_conn(
            "close",
            &cb0(|| {
                super::with_game(|g| {
                    if g.running && g.online {
                        g.show_toast("HOST CONNECTION LOST");
                        ui::set_text("ping", "--");
                    }
                });
            }),
        );
        c.on_conn("error", &cb1(|e| set_net_status(&format!("通信エラー: {}", e.as_string().unwrap_or_else(|| "?".into())))));
        self.net.conn = Some(c);
    }

    fn send_to_host(&self, p: &JsValue) {
        if let Some(c) = &self.net.conn {
            try_send(c, p);
        }
    }

    fn host_broadcast(&self, p: &JsValue, except: Option<&str>) {
        for e in &self.net.hosts {
            if Some(e.id.as_str()) == except {
                continue;
            }
            try_send(&e.conn, p);
        }
    }

    // -------------------------------------------------------------- roster / world

    fn serialize_world(&self) -> JsValue {
        self.net.roster.iter().map(|r| r.to_js()).collect::<Array>().into()
    }

    fn sync_host_local_row(&mut self) {
        let shield_visual = self.shield_visual;
        let (pos, vel, yaw, pitch, crouch, hp) =
            (self.player.pos, self.player.vel, self.player.yaw, self.player.pitch, self.player.crouch, self.player.hp);
        let (air_brake, overdrive) = (self.air_brake_active, self.overdrive_timer);
        let Some(row) = self.net.row_mut("host") else { return };
        row.x = pos.x;
        row.y = pos.y;
        row.z = pos.z;
        row.yaw = yaw;
        row.pitch = pitch;
        row.crouch = crouch;
        row.vx = vel.x;
        row.vy = vel.y;
        row.vz = vel.z;
        row.air_brake = air_brake;
        row.hp = hp;
        row.shield = row.shield.max(if shield_visual > 0.0 { shield_visual } else { 0.0 });
        row.overdrive = overdrive;
    }

    pub(super) fn broadcast_world(&mut self) {
        if !self.net.is_host {
            return;
        }
        self.sync_host_local_row();
        let rows: Vec<(String, JsValue)> = self.net.roster.iter().map(|r| (r.id.clone(), r.to_js())).collect();
        for i in 0..self.net.hosts.len() {
            if !self.net.hosts[i].conn.open() {
                continue;
            }
            let id = self.net.hosts[i].id.clone();
            let players: Array = rows.iter().filter(|(rid, _)| *rid != id).map(|(_, v)| v.clone()).collect();
            let me = rows.iter().find(|(rid, _)| *rid == id).map(|(_, v)| v.clone()).unwrap_or(JsValue::UNDEFINED);
            self.net.world_seq += 1.0;
            let p = O::new("world")
                .n("q", self.net.world_seq)
                .n("time", self.match_time as f64)
                .set("players", players.into())
                .set("self", me)
                .n("ts", js_sys::Date::now())
                .js();
            let _ = self.net.hosts[i].conn.send(&p);
        }
        self.update_online_hud();
    }

    fn ensure_remote(&mut self, id: &str, row: Option<&Row>) {
        if id == self.net.my_id {
            return;
        }
        if let (Some(rec), Some(row)) = (self.net.remotes.get(id), row) {
            let key = format!("{}|{}|{}", row.color, row.character, row.body_skin);
            if rec.cosmetic_key != key {
                let rec = self.net.remotes.remove(id).unwrap();
                self.scene.remove(rec.actor.root);
            }
        }
        if self.net.remotes.contains_key(id) {
            return;
        }
        let color = row.and_then(|r| parse_hex_color(&r.color)).unwrap_or_else(|| palette_color(id));
        let character = row.map(|r| r.character.clone()).unwrap_or_else(|| "vanguard".into());
        let skin = row.map(|r| r.body_skin.clone()).unwrap_or_else(|| "standard".into());
        let actor = {
            let mut b = Builder { r: &mut self.renderer, s: &mut self.scene };
            make_actor(&mut b, color, 0xe8fdff, &character, &skin)
        };
        let state = row.cloned().unwrap_or_else(|| self.make_row(id));
        let key = format!("{}|{}|{}", row.map(|r| r.color.as_str()).unwrap_or(""), character, skin);
        self.net.remotes.insert(id.into(), Remote { actor, samples: VecDeque::new(), state, cosmetic_key: key });
    }

    fn push_remote_state(&mut self, row: &Row) {
        if row.id == self.net.my_id {
            return;
        }
        self.ensure_remote(&row.id, Some(row));
        let Some(rec) = self.net.remotes.get_mut(&row.id) else { return };
        rec.state = row.clone();
        rec.samples.push_back(Sample {
            x: row.x,
            y: row.y,
            z: row.z,
            yaw: row.yaw,
            vx: row.vx,
            vz: row.vz,
            air_brake: row.air_brake,
            at: ui::now_ms(),
        });
        if rec.samples.len() > 8 {
            rec.samples.pop_front();
        }
    }

    pub(super) fn render_scoreboard(&self) {
        let mut rows: Vec<&Row> = self.net.roster.iter().collect();
        rows.sort_by(|a, b| b.kills.cmp(&a.kills));
        ui::set_text("playerCount", &format!("{}/6", rows.len().max(1)));
        let html: String = rows
            .iter()
            .map(|r| {
                let color = if r.color.is_empty() { format!("#{:06x}", palette_color(&r.id)) } else { r.color.clone() };
                let name = if r.id == self.net.my_id {
                    "YOU".to_string()
                } else if r.name.is_empty() {
                    player_name(&r.id)
                } else {
                    r.name.clone()
                };
                format!(
                    r#"<div class="score-row{}"><i class="score-dot" style="color:{c};background:{c}"></i><span>{}</span><strong>{:02}</strong></div>"#,
                    if r.hp <= 0.0 { " dead" } else { "" },
                    ui::escape_html(&name),
                    r.kills,
                    c = ui::escape_html(&color),
                )
            })
            .collect();
        if let Some(root) = ui::el("playerRows") {
            root.set_inner_html(&html);
        }
    }

    fn update_local_authoritative(&mut self, row: &Row) {
        let old = self.player.hp;
        self.player.hp = row.hp;
        self.shock_cooldown = row.shock_cooldown.max(0.0);
        if self.player.crouch != row.crouch {
            self.player.crouch = row.crouch;
            self.update_crouch_hud();
        }
        self.kills = row.kills;
        self.streak = row.streak;
        self.overdrive_timer = row.overdrive;
        ui::set_text("streak", &self.streak.to_string());
        if old > 0.0 && row.hp <= 0.0 {
            ui::toggle_class("lowHealth", "active", false);
            self.player.vel = Vec3::ZERO;
            self.player.knockback_timer = 0.0;
            ui::set_display("deathOverlay", "grid");
            ui::set_style("damage", "opacity", ".9");
            ui::after(180, || ui::set_style("damage", "opacity", "0"));
            self.audio.explosion(0.75);
            self.show_toast("ELIMINATED");
        }
        if old <= 0.0 && row.hp > 0.0 {
            ui::toggle_class("lowHealth", "active", false);
            self.player.pos = v3(row.x, row.y, row.z);
            self.player.vel = Vec3::ZERO;
            self.player.knockback_timer = 0.0;
            self.player.yaw = row.yaw;
            self.player.pitch = 0.0;
            ui::set_display("deathOverlay", "none");
            self.show_toast("REDEPLOYED");
            let at = self.player.pos + v3(0.0, 1.0, 0.0);
            self.spawn_burst(at, 0x70f5ff, 30, 8.0);
            self.audio.shield();
        }
        let hp = self.player.hp;
        ui::set_text("hp", &(hp.ceil() as i32).to_string());
        ui::set_style("hpbar", "width", &format!("{}%", hp / self.max_hp() * 100.0));
        ui::toggle_class("lowHealth", "active", hp > 0.0 && hp < 28.0);
        ui::set_text("kills", &format!("{:02}", self.kills));
        ui::set_display("deathOverlay", if hp <= 0.0 { "grid" } else { "none" });
    }

    fn update_online_hud(&mut self) {
        if let Some(row) = self.net.row(&self.net.my_id.clone()).cloned() {
            self.update_local_authoritative(&row);
            if row.kills > self.net.last_hud_kills {
                let count = if row.streak > 0 { row.streak } else { row.kills - self.net.last_hud_kills };
                self.kill_celebration(count);
                if row.overdrive > 0.0 {
                    self.overdrive_timer = row.overdrive;
                    self.show_toast("KILL STREAK // OVERDRIVE");
                }
                self.net.last_hud_kills = row.kills;
            }
        }
        self.render_scoreboard();
        let ids: Vec<String> = self.net.remotes.keys().cloned().collect();
        for id in ids {
            let alive = self.net.row(&id).map(|r| r.hp > 0.0).unwrap_or_else(|| self.net.remotes[&id].state.hp > 0.0);
            let root = self.net.remotes[&id].actor.root;
            self.scene.set_visible(root, alive);
        }
    }

    pub(super) fn show_kill_streak_announcement(&mut self, name: &str, count: u32) {
        let tier = match count {
            c if c >= 20 => "UNSTOPPABLE",
            c if c >= 15 => "DOMINATING",
            c if c >= 10 => "RAMPAGE",
            _ => "KILLING SPREE",
        };
        let name = if name.is_empty() { "OPERATOR".to_string() } else { name.to_string() };
        ui::set_text("killTitle", tier);
        ui::set_text("killSub", &format!("{} // {count} KILL STREAK", name.to_uppercase()));
        ui::restart_class("killBanner", "show");
        ui::restart_class("killFlash", "pop");
        self.audio.kill();
        self.show_toast(&format!("{name} // {count} KILL STREAK"));
    }

    // -------------------------------------------------------------- host authority

    fn damage_online_player(&mut self, target_id: &str, damage: f32, attacker_id: &str, head: bool, weapon: i32) -> bool {
        if !self.net.is_host || damage <= 0.0 {
            return false;
        }
        let Some(target) = self.net.row(target_id).cloned() else { return false };
        if target.hp <= 0.0 {
            return false;
        }
        let shielded = target.shield > 0.0;
        let final_damage = if weapon == 3 { target.hp } else if shielded { damage * 0.38 } else { damage };
        let new_hp = (target.hp - final_damage).max(0.0);
        self.net.row_mut(target_id).unwrap().hp = new_hp;
        if shielded {
            self.audio.shield_impact();
        }
        let my_id = self.net.my_id.clone();
        if attacker_id == my_id {
            self.total_damage += final_damage;
            ui::set_text("damageStat", &format!("{}", self.total_damage.round()));
        }
        let impact_y = if head {
            if target.crouch { 1.2 } else { 1.78 }
        } else if target.crouch {
            0.69
        } else {
            1.05
        };
        let impact = v3(target.x, target.y + impact_y, target.z);
        self.weapon_impact_fx(impact, weapon.max(0) as usize, head);
        if shielded {
            self.spawn_burst(impact, 0x55eaff, 10, 4.2);
        }
        if attacker_id != my_id {
            self.audio.hit(head, false);
        }
        let dead = new_hp <= 0.0;
        if dead {
            {
                let t = self.net.row_mut(target_id).unwrap();
                t.respawn = 2.6;
                t.streak = 0;
            }
            let mut announce: Option<(String, u32)> = None;
            let attacker_name;
            if let Some(a) = self.net.row_mut(attacker_id) {
                a.kills += 1;
                a.score += 1;
                a.streak += 1;
                if a.streak % 3 == 0 {
                    a.overdrive = 6.0;
                }
                let nm = if a.name.is_empty() { player_name(attacker_id) } else { a.name.clone() };
                if a.streak >= 5 && a.streak % 5 == 0 {
                    announce = Some((nm.clone(), a.streak));
                }
                attacker_name = nm;
            } else {
                attacker_name = player_name(attacker_id);
            }
            if let Some((nm, s)) = announce {
                self.show_kill_streak_announcement(&nm, s);
                self.host_broadcast(&O::new("killStreak").s("name", &nm).n("streak", s as f64).js(), None);
            }
            self.spawn_burst(v3(target.x, target.y + 1.1, target.z), 0xff4c9a, 52, 15.0);
            self.audio.explosion(1.2);
            let tname = if target.name.is_empty() { player_name(target_id) } else { target.name.clone() };
            ui::feed(&format!("{attacker_name}  ›  {tname}"));
            if attacker_id == my_id {
                if let Some(a) = self.net.row(attacker_id) {
                    self.streak = a.streak;
                }
                ui::set_text("streak", &self.streak.to_string());
                if self.streak % 3 == 0 {
                    self.overdrive_timer = 6.0;
                    self.show_toast("KILL STREAK // OVERDRIVE");
                }
            }
            if target_id == my_id {
                ui::set_display("deathOverlay", "grid");
                self.show_toast("ELIMINATED");
            }
        }
        if target_id == "host" {
            self.player.hp = new_hp;
            if target_id == my_id {
                ui::set_style("damage", "opacity", ".68");
                ui::after(130, || ui::set_style("damage", "opacity", "0"));
                self.audio.damage();
            }
        }
        self.host_broadcast(
            &O::new("combatFx")
                .s("target", target_id)
                .s("attacker", attacker_id)
                .n("x", target.x as f64)
                .n("y", target.y as f64)
                .n("z", target.z as f64)
                .b("dead", dead)
                .b("head", head)
                .b("shield", shielded)
                .js(),
            None,
        );
        self.update_online_hud();
        dead
    }

    fn host_process_shot(&mut self, from: &str, s: f64, w: usize, dirs: &[Vec3]) -> bool {
        if !self.net.is_host {
            return false;
        }
        let Some(shooter) = self.net.row(from).cloned() else { return false };
        if shooter.hp <= 0.0 {
            return false;
        }
        let weapon = WEAPONS[w];
        let now = ui::now_ms();
        let interval = 60000.0 / (weapon.rpm as f64 * if shooter.overdrive > 0.0 { 1.42 } else { 1.0 }) * 0.88;
        if let Some(e) = self.net.hosts.iter_mut().find(|e| e.id == from) {
            if now - e.last_shot_at < interval.max(12.0) {
                return false;
            }
            e.last_shot_at = now;
        }
        let origin = v3(shooter.x, shooter.y + if shooter.crouch { 1.04 } else { 1.65 }, shooter.z);
        let (mut any_hit, mut any_head, mut any_kill, mut total_hit) = (false, false, false, 0.0f32);
        let targets: Vec<Row> = self.net.roster.iter().filter(|t| t.id != from && t.hp > 0.0).cloned().collect();
        for target in targets {
            let (mut total, mut head) = (0.0, false);
            let pos = [target.x, target.y, target.z];
            for d in dirs {
                if d.length_sq() < 1e-8 {
                    continue;
                }
                let d = d.normalize();
                if let Some(h) = self.physics.actor_hit(origin.to_array(), d.to_array(), pos, weapon.range, target.crouch) {
                    if !self.physics.line_blocked(origin.to_array(), d.to_array(), h.distance) {
                        total += if h.head { weapon.head } else { weapon.damage };
                        head |= h.head;
                    }
                }
            }
            if total > 0.0 {
                any_hit = true;
                any_head |= head;
                total_hit += total;
                any_kill |= self.damage_online_player(&target.id, total, from, head, w as i32);
                if from == self.net.my_id {
                    if head {
                        self.headshot_fx();
                    } else {
                        self.hit_fx();
                    }
                }
            }
        }
        if any_hit {
            if let Some(e) = self.net.entry(from) {
                try_send(
                    &e.conn,
                    &O::new("hitConfirm")
                        .n("s", s)
                        .b("hit", true)
                        .b("head", any_head)
                        .b("killed", any_kill)
                        .n("damage", total_hit.round() as f64)
                        .js(),
                );
            }
        }
        self.broadcast_world();
        true
    }

    fn broadcast_shot_fx(&self, from: &str, s: f64, w: usize, dirs: &[Vec3]) {
        self.host_broadcast(&O::new("fx").s("from", from).n("s", s).n("w", w as f64).set("d", dirs_js(dirs)).js(), None);
    }

    /// Hit resolution for a local shot in online mode.
    pub(super) fn online_fire(&mut self, w: usize, dirs: &[Vec3]) {
        self.net.shot_seq += 1.0;
        let s = self.net.shot_seq;
        if self.net.is_host {
            self.sync_host_local_row();
            self.host_process_shot("host", s, w, dirs);
            self.broadcast_shot_fx("host", s, w, dirs);
        } else {
            self.send_to_host(&O::new("shot").n("s", s).n("w", w as f64).set("d", dirs_js(dirs)).js());
        }
    }

    fn show_remote_shot(&mut self, from: &str, w: usize, dirs: &[Vec3]) {
        let Some(rec) = self.net.remotes.get(from) else { return };
        let root = rec.actor.root;
        if !self.scene.visible(root) {
            return;
        }
        let Some(raw) = dirs.first() else { return };
        if raw.length_sq() < 1e-8 {
            return;
        }
        let dir = raw.normalize();
        let muzzle = self.scene.local_to_world(root, v3(0.47, 1.27, 0.49));
        let colors = [0x7deaff, 0xff984b, 0x7deaff, 0xffd777];
        let color = colors[w];
        let start = muzzle + dir * 0.28;
        let end = muzzle + dir * (if w == 3 { 48.0 } else { 13.0f32 }).min(WEAPONS[w].range);
        self.tracer(start, end, color, if w == 3 { 0.12 } else { 0.05 }, if w == 3 { 0.92 } else { 0.76 });
        let side = v3(-dir.z, rand_range(-0.22, 0.22), dir.x).normalize();
        let flash_end = muzzle + (dir + side * 0.12).normalize() * rand_range(2.0, 3.5);
        self.tracer(muzzle, flash_end, 0xffe3a2, 0.035, 0.62);
        let (count, power) = match w {
            1 => (10, 4.2),
            3 => (18, 7.0),
            _ => (7, 3.1),
        };
        self.spawn_burst(muzzle, color, count, power);
        // Remote shot audio, throttled per shooter.
        let now = ui::now_ms();
        let last = self.net.remote_audio_clock.get(from).copied().unwrap_or(0.0);
        if now - last >= 58.0 {
            self.net.remote_audio_clock.insert(from.into(), now);
            let p = self.scene.local_to_world(root, Vec3::ZERO);
            self.audio.shot(w, true, (p - self.cam_pos).length());
        }
    }

    fn apply_online_shock_impulse(&mut self, target_id: &str, origin: Vec3, from: &str) -> bool {
        let Some(t) = self.net.row_mut(target_id) else { return false };
        let (mut dx, mut dz) = (t.x - origin.x, t.z - origin.z);
        let mut dist = dx.hypot(dz);
        if dist < 0.001 {
            dx = -t.yaw.sin();
            dz = -t.yaw.cos();
            dist = dx.hypot(dz).max(1e-6);
        }
        if dist > 18.0 {
            return false;
        }
        let falloff = 1.0 - dist / 18.0;
        let force = 21.0 + 13.0 * falloff;
        let (ix, iz, vy) = (dx / dist * force, dz / dist * force, 16.0 + 8.0 * falloff);
        t.vx = clamp(t.vx + ix, -38.0, 38.0);
        t.vz = clamp(t.vz + iz, -38.0, 38.0);
        t.vy = t.vy.max(vy);
        if target_id == "host" {
            if self.player.hp > 0.0 {
                let p = &mut self.player;
                p.vel.x = clamp(p.vel.x + ix, -38.0, 38.0);
                p.vel.z = clamp(p.vel.z + iz, -38.0, 38.0);
                p.vel.y = p.vel.y.max(vy);
                p.grounded = false;
                p.knockback_timer = 1.05;
            }
        } else if let Some(e) = self.net.entry(target_id) {
            try_send(&e.conn, &O::new("knockback").n("dx", ix as f64).n("dz", iz as f64).n("dy", vy as f64).s("from", from).js());
        }
        true
    }

    /// Online branch of the shockwave ability (local FX already shown).
    pub(super) fn online_shockwave(&mut self) {
        if self.net.is_host {
            let my = self.net.my_id.clone();
            if let Some(r) = self.net.row_mut(&my) {
                r.shock_cooldown = 3.0;
            }
            let origin = self.player.pos;
            let ids: Vec<String> = self.net.roster.iter().filter(|r| r.id != my && r.hp > 0.0).map(|r| r.id.clone()).collect();
            for id in ids {
                if self.apply_online_shock_impulse(&id, origin, &my) {
                    self.damage_online_player(&id, 48.0, &my, false, -1);
                }
            }
            self.host_broadcast(&O::new("abilityFx").s("from", &my).s("a", "shock").js(), Some(&my));
            self.broadcast_world();
        } else {
            self.send_to_host(&O::new("ability").s("a", "shock").js());
        }
    }

    /// Shield / overdrive / repair notifications.
    pub(super) fn online_ability(&mut self, a: &str) {
        if self.net.is_host {
            let my = self.net.my_id.clone();
            match a {
                "shield" => {
                    if let Some(r) = self.net.row_mut(&my) {
                        r.shield = 3.2;
                    }
                }
                "overdrive" => {
                    if let Some(r) = self.net.row_mut(&my) {
                        r.overdrive = 7.0;
                    }
                }
                "repair" => {
                    let hp = self.net.row_mut(&my).map(|r| {
                        r.hp = (r.hp + 35.0).min(100.0);
                        r.hp
                    });
                    if let Some(hp) = hp {
                        self.player.hp = hp;
                    }
                    self.broadcast_world();
                    self.show_toast("REPAIR CELL +35 HP");
                }
                _ => {}
            }
        } else {
            self.send_to_host(&O::new("ability").s("a", a).js());
            if a == "repair" {
                self.show_toast("REPAIR REQUEST");
            }
        }
    }

    fn host_ability(&mut self, from: &str, a: &str) {
        if !self.net.is_host {
            return;
        }
        let Some(row) = self.net.row_mut(from) else { return };
        if row.hp <= 0.0 {
            return;
        }
        match a {
            "shield" => row.shield = 3.2,
            "repair" => {
                if row.repair_lock > 0.0 {
                    return;
                }
                row.hp = (row.hp + 35.0).min(100.0);
                row.repair_lock = 14.0;
            }
            "overdrive" => row.overdrive = row.overdrive.max(7.0),
            "shock" => {
                if row.shock_cooldown > 0.02 {
                    return;
                }
                row.shock_cooldown = 3.0;
                let pos = v3(row.x, row.y, row.z);
                self.shockwave_fx(pos, 0x9b7dff);
                self.host_broadcast(&O::new("abilityFx").s("from", from).s("a", "shock").js(), Some(from));
                let ids: Vec<String> = self.net.roster.iter().filter(|r| r.id != from && r.hp > 0.0).map(|r| r.id.clone()).collect();
                for id in ids {
                    if self.apply_online_shock_impulse(&id, pos, from) {
                        self.damage_online_player(&id, 48.0, from, false, -1);
                    }
                }
                self.broadcast_world();
            }
            _ => {}
        }
    }

    fn update_online_respawns(&mut self, dt: f32) {
        let mut respawned: Vec<String> = Vec::new();
        for row in &mut self.net.roster {
            row.shield = (row.shield - dt).max(0.0);
            row.overdrive = (row.overdrive - dt).max(0.0);
            row.repair_lock = (row.repair_lock - dt).max(0.0);
            row.shock_cooldown = (row.shock_cooldown - dt).max(0.0);
            if row.hp <= 0.0 && row.respawn > 0.0 {
                row.respawn = (row.respawn - dt).max(0.0);
                if row.respawn == 0.0 {
                    respawned.push(row.id.clone());
                }
            }
        }
        if respawned.is_empty() {
            return;
        }
        for id in respawned {
            let (x, z, yaw) = self.spawn_point(Self::slot_of(&id));
            if let Some(row) = self.net.row_mut(&id) {
                row.x = x;
                row.y = 0.0;
                row.z = z;
                row.yaw = yaw;
                row.vx = 0.0;
                row.vy = 0.0;
                row.vz = 0.0;
                row.hp = row.max_hp;
                row.shield = 0.0;
                row.crouch = false;
            }
            if id == "host" {
                self.player.crouch = false;
                self.player.eye_height = 1.65;
                self.update_crouch_hud();
            }
        }
        self.update_online_hud();
    }

    fn remote_render(&mut self) {
        let target = ui::now_ms() - INTERP_DELAY;
        let ids: Vec<String> = self.net.remotes.keys().cloned().collect();
        for id in ids {
            let row = self.net.row(&id).cloned();
            let rec = self.net.remotes.get_mut(&id).unwrap();
            let state = row.as_ref().unwrap_or(&rec.state).clone();
            let visible = row.as_ref().map(|r| r.hp > 0.0).unwrap_or(rec.state.hp > 0.0);
            let root = rec.actor.root;
            self.scene.set_visible(root, visible);
            if !visible {
                continue;
            }
            while rec.samples.len() > 2 && rec.samples[1].at < target {
                rec.samples.pop_front();
            }
            let (pos, yaw) = match (rec.samples.front(), rec.samples.get(1)) {
                (Some(a), Some(b)) if b.at > a.at => {
                    let t = clamp(((target - a.at) / (b.at - a.at)) as f32, 0.0, 1.0);
                    let mut p = v3(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.z + (b.z - a.z) * t);
                    if target > b.at && !b.air_brake {
                        let ahead = clamp(((target - b.at) / 1000.0) as f32, 0.0, 0.07);
                        p.x += b.vx * ahead;
                        p.z += b.vz * ahead;
                    }
                    (p, lerp_angle(a.yaw, b.yaw, t) + PI)
                }
                (Some(a), _) => (v3(a.x, a.y, a.z), a.yaw + PI),
                _ => (v3(state.x, state.y, state.z), state.yaw + PI),
            };
            let actor_scale = v3(1.0, if state.crouch { 0.68 } else { 1.0 }, 1.0);
            self.scene.set_pos(root, pos).set_rot(root, 0.0, yaw, 0.0).set_scale(root, actor_scale);
            let speed = state.vx.hypot(state.vz);
            let actor = &self.net.remotes[&id].actor;
            animate_actor(&mut self.scene, actor, speed, self.elapsed);
        }
    }

    fn net_send_state(&mut self) {
        let Some(c) = &self.net.conn else { return };
        if !c.open() {
            return;
        }
        self.net.seq += 1.0;
        let p = &self.player;
        let pr = &self.profile;
        let packet = O::new("state")
            .n("q", self.net.seq)
            .n("x", p.pos.x as f64)
            .n("y", p.pos.y as f64)
            .n("z", p.pos.z as f64)
            .n("yaw", p.yaw as f64)
            .n("pitch", p.pitch as f64)
            .n("vx", p.vel.x as f64)
            .n("vy", p.vel.y as f64)
            .n("vz", p.vel.z as f64)
            .b("airBrake", self.air_brake_active)
            .b("crouch", p.crouch)
            .s("name", &pr.name)
            .s("color", &pr.color)
            .s("character", &pr.character)
            .s("bodySkin", &pr.body_skin)
            .n("ts", js_sys::Date::now())
            .js();
        let _ = c.send(&packet);
    }

    fn apply_world_packet(&mut self, p: &JsValue) {
        let players = get(p, "players");
        let Some(q) = safe_int(gf(p, "q")) else { return };
        if !Array::is_array(&players) || q <= self.net.last_world_seq {
            return;
        }
        self.net.last_world_seq = q;
        let mut rows: Vec<Row> = Array::from(&players).iter().filter_map(|v| Row::from_js(&v)).collect();
        let me = get(p, "self");
        let has_self = me.is_object();
        if let Some(r) = Row::from_js(&me) {
            rows.push(r);
        }
        let active: HashSet<String> = rows.iter().map(|r| r.id.clone()).collect();
        let gone: Vec<String> = self.net.remotes.keys().filter(|id| !active.contains(*id)).cloned().collect();
        for id in gone {
            if let Some(r) = self.net.remotes.remove(&id) {
                self.scene.remove(r.actor.root);
            }
        }
        self.net.roster.retain(|r| active.contains(&r.id));
        for row in rows {
            match self.net.row_mut(&row.id) {
                Some(r) => *r = row.clone(),
                None => self.net.roster.push(row.clone()),
            }
            if row.id != self.net.my_id {
                self.push_remote_state(&row);
            }
        }
        if let Some(t) = gf(p, "time") {
            self.match_time = t as f32;
        }
        if has_self {
            self.update_online_hud();
        }
    }

    fn handle_host_packet(&mut self, peer_id: &str, p: &JsValue) {
        let Some(t) = gs(p, "t") else { return };
        let Some(ei) = self.net.hosts.iter().position(|e| e.peer_id == peer_id) else { return };
        let id = self.net.hosts[ei].id.clone();
        if self.net.row(&id).is_none() {
            return;
        }
        match t.as_str() {
            "state" => {
                let Some(q) = safe_int(gf(p, "q")) else { return };
                if q <= self.net.hosts[ei].state_seq {
                    return;
                }
                self.net.hosts[ei].state_seq = q;
                let now = ui::now_ms();
                let dead = self.net.row(&id).map(|r| r.hp <= 0.0).unwrap_or(true);
                if now - self.net.hosts[ei].last_state_at < 14.0 || dead {
                    return;
                }
                self.net.hosts[ei].last_state_at = now;
                let limit = 48.0 * self.stage_scale();
                let row = self.net.row_mut(&id).unwrap();
                row.x = clamp(gn(p, "x"), -limit, limit);
                row.y = clamp(gn(p, "y"), 0.0, 28.0);
                row.z = clamp(gn(p, "z"), -limit, limit);
                if let Some(yaw) = gf(p, "yaw") {
                    row.yaw = yaw as f32;
                }
                row.pitch = clamp(gn(p, "pitch"), -1.42, 1.42);
                row.crouch = gb(p, "crouch");
                if let Some(name) = gs(p, "name") {
                    row.name = name.chars().take(16).collect();
                }
                if let Some(color) = gs(p, "color") {
                    if color.len() == 7 && color.starts_with('#') && color[1..].chars().all(|c| c.is_ascii_hexdigit()) {
                        row.color = color;
                    }
                }
                if let Some(ch) = gs(p, "character") {
                    if CHARACTERS.contains(&ch.as_str()) && ch != row.character {
                        let prior = if row.max_hp > 0.0 { row.max_hp } else { 100.0 };
                        let next = char_def(&ch).hp;
                        row.hp = clamp(row.hp / prior * next, 0.0, next);
                        row.max_hp = next;
                        row.character = ch;
                    }
                }
                if let Some(sk) = gs(p, "bodySkin") {
                    if SKINS.contains(&sk.as_str()) {
                        row.body_skin = sk;
                    }
                }
                row.vx = clamp(gn(p, "vx"), -38.0, 38.0);
                row.vy = clamp(gn(p, "vy"), -35.0, 35.0);
                row.vz = clamp(gn(p, "vz"), -38.0, 38.0);
                row.air_brake = gb(p, "airBrake");
                row.q = q;
                let row = row.clone();
                self.ensure_remote(&id, Some(&row));
                self.push_remote_state(&row);
            }
            "shot" => {
                let Some(s) = safe_int(gf(p, "s")).filter(|s| *s >= 0.0) else { return };
                if !remember(&mut self.net.seen_shots, format!("{id}:{s}")) {
                    return;
                }
                let Some(w) = weapon_of(p) else { return };
                let Some(dirs) = parse_dirs(p, w) else { return };
                if self.host_process_shot(&id, s, w, &dirs) {
                    self.show_remote_shot(&id, w, &dirs);
                    self.broadcast_shot_fx(&id, s, w, &dirs);
                }
            }
            "ability" => {
                if let Some(a) = gs(p, "a") {
                    self.host_ability(&id, &a);
                }
            }
            "ping" => {
                if gs(p, "k").as_deref() == Some("q") {
                    try_send(&self.net.hosts[ei].conn, &O::new("ping").s("k", "a").set("id", get(p, "id")).js());
                }
            }
            _ => {}
        }
    }

    fn apply_local_shock_impulse(&mut self, p: &JsValue) {
        if self.player.hp <= 0.0 {
            return;
        }
        self.stop_air_brake(false);
        let dx = clamp(gn(p, "dx"), -36.0, 36.0);
        let dz = clamp(gn(p, "dz"), -36.0, 36.0);
        let dy = clamp(gn(p, "dy"), 0.0, 26.0);
        let pl = &mut self.player;
        pl.vel.x = clamp(pl.vel.x + dx, -40.0, 40.0);
        pl.vel.z = clamp(pl.vel.z + dz, -40.0, 40.0);
        pl.vel.y = pl.vel.y.max(dy);
        pl.grounded = false;
        pl.knockback_timer = 1.05;
    }

    fn on_guest_data(&mut self, p: &JsValue) {
        let Some(t) = gs(p, "t") else { return };
        let valid_map = |m: &Option<String>| m.as_deref().filter(|m| crate::profile::MAPS.contains(m)).map(String::from);
        match t.as_str() {
            "welcome" => {
                let Some(id) = gs(p, "id") else { return };
                self.net.my_id = id.clone();
                self.net.is_host = false;
                if let Some(m) = valid_map(&gs(p, "map")) {
                    self.selected_map = m;
                }
                if !self.running || !self.online {
                    self.start_game(true);
                }
                let players = get(p, "players");
                if Array::is_array(&players) {
                    for row in Array::from(&players).iter().filter_map(|v| Row::from_js(&v)) {
                        match self.net.row_mut(&row.id) {
                            Some(r) => *r = row,
                            None => self.net.roster.push(row),
                        }
                    }
                }
                set_net_status("接続完了。最大6人のフリー・フォー・オール");
                self.show_toast(&format!("JOINED // {}", id.to_uppercase()));
            }
            "reject" => {
                set_net_status(if gs(p, "reason").as_deref() == Some("ROOM_FULL") {
                    "ルーム満員です。最大6人です。"
                } else {
                    "参加できませんでした。"
                });
                self.close_peer();
            }
            "world" => self.apply_world_packet(p),
            "matchEnd" => {
                let title = gs(p, "title").filter(|s| !s.is_empty()).unwrap_or_else(|| "MATCH COMPLETE".into());
                let sub = gs(p, "subtitle").filter(|s| !s.is_empty()).unwrap_or_else(|| title.clone());
                let winner = gs(p, "winner");
                self.finish_match_online(winner.as_deref(), &title, &sub);
            }
            "killStreak" => {
                let name = gs(p, "name").unwrap_or_default();
                let streak = gf(p, "streak").unwrap_or(0.0).max(0.0) as u32;
                self.show_kill_streak_announcement(&name, streak);
            }
            "matchRestart" => {
                if let Some(m) = valid_map(&gs(p, "map")) {
                    self.selected_map = m;
                }
                self.net.is_host = false;
                self.start_game(true);
                self.show_toast("NEW ROUND // SAME ROOM");
            }
            "knockback" => self.apply_local_shock_impulse(p),
            "fx" => {
                let (Some(s), Some(from), Some(w)) = (safe_int(gf(p, "s")), gs(p, "from"), weapon_of(p)) else { return };
                if !remember(&mut self.net.seen_fx, format!("{from}:{s}")) {
                    return;
                }
                if let Some(dirs) = parse_dirs(p, w) {
                    self.show_remote_shot(&from, w, &dirs);
                }
            }
            "abilityFx" => {
                if let Some(from) = gs(p, "from") {
                    if let Some(rec) = self.net.remotes.get(&from) {
                        let pos = self.scene.n(rec.actor.root).pos;
                        self.shockwave_fx(pos, 0x9b7dff);
                    }
                }
            }
            "combatFx" => {
                let pos = v3(gn(p, "x"), gn(p, "y") + 1.0, gn(p, "z"));
                let target = gs(p, "target").unwrap_or_default();
                let attacker = gs(p, "attacker").unwrap_or_default();
                let (dead, head, shield) = (gb(p, "dead"), gb(p, "head"), gb(p, "shield"));
                let me = self.net.my_id.clone();
                if dead {
                    self.shockwave_fx(pos, 0xff4c9a);
                    self.spawn_burst(pos, 0xfff0b0, 34, 12.0);
                    ui::feed(&format!("{}  ›  {}", player_name(&attacker), player_name(&target)));
                } else {
                    let color = if head {
                        0xffe27a
                    } else if shield {
                        0x55eaff
                    } else {
                        0x79f7ff
                    };
                    self.spawn_burst(pos, color, if head { 22 } else { 14 }, if head { 7.0 } else { 5.0 });
                    if head {
                        if attacker != me {
                            self.audio.hit(true, false);
                        }
                    } else if shield {
                        self.audio.shield_impact();
                    } else if attacker != me {
                        self.audio.hit(false, false);
                    }
                }
                if target == me {
                    ui::set_style("damage", "opacity", ".68");
                    ui::after(130, || ui::set_style("damage", "opacity", "0"));
                    self.audio.damage();
                    if self.player.hp < 28.0 {
                        ui::toggle_class("lowHealth", "active", true);
                    }
                    if dead {
                        ui::set_display("deathOverlay", "grid");
                    }
                }
            }
            "hitConfirm" => {
                if gb(p, "hit") {
                    if gb(p, "head") {
                        self.headshot_fx();
                    } else {
                        self.hit_fx();
                    }
                    if gb(p, "killed") {
                        self.show_toast("ELIMINATION CONFIRMED");
                    }
                }
            }
            "ping" => match gs(p, "k").as_deref() {
                Some("q") => self.send_to_host(&O::new("ping").s("k", "a").set("id", get(p, "id")).js()),
                Some("a") => {
                    if gf(p, "id") == Some(self.net.ping_sent) {
                        let ms = (ui::now_ms() - self.net.ping_sent).round();
                        ui::set_text("ping", &format!("{ms} MS"));
                    }
                }
                _ => {}
            },
            _ => {}
        }
    }

    /// Per-step network work: snapshots, ping, remote interpolation.
    pub(super) fn update_net(&mut self, dt: f32) {
        if !self.online {
            return;
        }
        if self.net.is_host {
            self.update_online_respawns(dt);
        }
        self.net.net_timer += dt;
        if self.net.net_timer >= 1.0 / NET_HZ {
            self.net.net_timer = 0.0;
            if self.net.is_host {
                self.broadcast_world();
            } else {
                self.net_send_state();
            }
        }
        if !self.net.is_host {
            let open = self.net.conn.as_ref().map(|c| c.open()).unwrap_or(false);
            if open && ui::now_ms() - self.net.ping_sent > 1800.0 {
                self.net.ping_sent = ui::now_ms();
                self.send_to_host(&O::new("ping").s("k", "q").n("id", self.net.ping_sent).js());
            }
        }
        self.remote_render();
    }

    pub(super) fn host_match_end(&mut self, title: &str, subtitle: &str) {
        if self.online && self.net.is_host {
            self.host_broadcast(
                &O::new("matchEnd").set("winner", JsValue::NULL).s("title", title).s("subtitle", subtitle).js(),
                None,
            );
            self.broadcast_world();
        }
    }

    /// Host-only: restart the round for everyone in the room.
    pub(super) fn host_next_round(&mut self) {
        if !self.net.is_host {
            return;
        }
        for e in &mut self.net.hosts {
            e.state_seq = -1.0;
            e.last_shot_at = 0.0;
            e.last_state_at = 0.0;
        }
        let map = self.active_map.clone();
        self.host_broadcast(&O::new("matchRestart").s("map", &map).js(), None);
        self.selected_map = map;
        self.start_game(true);
        set_net_status(&self.room_status());
    }

    pub(super) fn online_hud_row(&self) -> Option<&Row> {
        self.net.row(&self.net.my_id)
    }
}
