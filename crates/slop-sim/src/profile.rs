//! Player profile persisted in localStorage (same key and JSON shape as the JS version).

use wasm_bindgen::JsValue;

use crate::math::clamp;

const PROFILE_KEY: &str = "slopshooter_profile_v1";
const LEGACY_KEY: &str = "neon_overdrive_profile_v1";

pub const MAPS: [&str; 3] = ["arena", "jungle", "city"];
pub const CHARACTERS: [&str; 4] = ["vanguard", "scout", "heavy", "medic"];
pub const SKINS: [&str; 4] = ["standard", "urban", "jungle", "carbon"];
pub const QUALITIES: [&str; 4] = ["low", "medium", "high", "ultra"];
pub const COLOR_OPTIONS: [&str; 8] = ["#39dfff", "#ff4c9a", "#b76cff", "#ffb64a", "#74ff9b", "#ff6c59", "#f5f5f5", "#f4dc57"];

pub struct CharDef {
    pub id: &'static str,
    pub name: &'static str,
    pub label: &'static str,
    pub speed: f32,
    pub hp: f32,
}

pub const CHARACTER_DEFS: [CharDef; 4] = [
    CharDef { id: "vanguard", name: "VANGUARD", label: "標準装備", speed: 1.0, hp: 100.0 },
    CharDef { id: "scout", name: "SCOUT", label: "高速偵察", speed: 1.13, hp: 90.0 },
    CharDef { id: "heavy", name: "HEAVY", label: "重装甲", speed: 0.88, hp: 125.0 },
    CharDef { id: "medic", name: "MEDIC", label: "支援兵", speed: 0.96, hp: 110.0 },
];

pub fn char_def(id: &str) -> &'static CharDef {
    CHARACTER_DEFS.iter().find(|c| c.id == id).unwrap_or(&CHARACTER_DEFS[0])
}

#[derive(Clone, Debug, PartialEq)]
pub struct Profile {
    pub name: String,
    pub character: String,
    pub color: String,
    pub body_skin: String,
    pub selected_map: String,
    pub sensitivity: f32,
    pub sniper_sensitivity: f32,
    pub volume: f32,
    pub quality: String,
    pub fps_limit: f32,
}

impl Default for Profile {
    fn default() -> Self {
        Profile {
            name: "OPERATOR".into(),
            character: "vanguard".into(),
            color: "#39dfff".into(),
            body_skin: "standard".into(),
            selected_map: "arena".into(),
            sensitivity: 0.00225,
            sniper_sensitivity: 0.0007,
            volume: 0.0,
            quality: "medium".into(),
            fps_limit: 0.0,
        }
    }
}

fn storage() -> Option<web_sys::Storage> {
    web_sys::window()?.local_storage().ok().flatten()
}

fn get_str(obj: &JsValue, key: &str) -> Option<String> {
    js_sys::Reflect::get(obj, &key.into()).ok()?.as_string()
}

fn get_num(obj: &JsValue, key: &str) -> Option<f32> {
    let v = js_sys::Reflect::get(obj, &key.into()).ok()?.as_f64()? as f32;
    v.is_finite().then_some(v)
}

impl Profile {
    /// Applies the same validation rules as the original `loadProfile`.
    pub fn sanitize(mut self) -> Profile {
        let d = Profile::default();
        if !MAPS.contains(&self.selected_map.as_str()) {
            self.selected_map = d.selected_map.clone();
        }
        if !CHARACTERS.contains(&self.character.as_str()) {
            self.character = d.character.clone();
        }
        if !QUALITIES.contains(&self.quality.as_str()) {
            self.quality = d.quality.clone();
        }
        if !self.sensitivity.is_finite() {
            self.sensitivity = d.sensitivity;
        }
        if !self.sniper_sensitivity.is_finite() {
            self.sniper_sensitivity = d.sniper_sensitivity;
        }
        if !self.volume.is_finite() {
            self.volume = d.volume;
        }
        self.volume = clamp(self.volume, 0.0, 100.0);
        if !SKINS.contains(&self.body_skin.as_str()) {
            self.body_skin = d.body_skin;
        }
        self
    }

    pub fn load() -> Profile {
        let mut p = Profile::default();
        let Some(store) = storage() else { return p };
        let raw = store
            .get_item(PROFILE_KEY)
            .ok()
            .flatten()
            .or_else(|| store.get_item(LEGACY_KEY).ok().flatten());
        let Some(raw) = raw else { return p };
        let Ok(v) = js_sys::JSON::parse(&raw) else { return p };
        if !v.is_object() {
            return p;
        }
        if let Some(s) = get_str(&v, "name") {
            p.name = s;
        }
        if let Some(s) = get_str(&v, "character") {
            p.character = s;
        }
        if let Some(s) = get_str(&v, "color") {
            p.color = s;
        }
        if let Some(s) = get_str(&v, "bodySkin") {
            p.body_skin = s;
        }
        if let Some(s) = get_str(&v, "selectedMap") {
            p.selected_map = s;
        }
        if let Some(n) = get_num(&v, "sensitivity") {
            p.sensitivity = n;
        }
        if let Some(n) = get_num(&v, "sniperSensitivity") {
            p.sniper_sensitivity = n;
        }
        if let Some(n) = get_num(&v, "volume") {
            p.volume = n;
        }
        if let Some(s) = get_str(&v, "quality") {
            p.quality = s;
        }
        if let Some(n) = get_num(&v, "fpsLimit") {
            p.fps_limit = n;
        }
        p.sanitize()
    }

    pub fn save(&self) {
        let o = js_sys::Object::new();
        let set = |k: &str, v: JsValue| {
            let _ = js_sys::Reflect::set(&o, &k.into(), &v);
        };
        set("name", self.name.as_str().into());
        set("character", self.character.as_str().into());
        set("color", self.color.as_str().into());
        set("bodySkin", self.body_skin.as_str().into());
        set("selectedMap", self.selected_map.as_str().into());
        set("sensitivity", self.sensitivity.into());
        set("sniperSensitivity", self.sniper_sensitivity.into());
        set("volume", self.volume.into());
        set("quality", self.quality.as_str().into());
        set("fpsLimit", self.fps_limit.into());
        if let (Some(store), Ok(json)) = (storage(), js_sys::JSON::stringify(&o)) {
            if let Some(s) = json.as_string() {
                if store.set_item(PROFILE_KEY, &s).is_err() {
                    web_sys::console::warn_1(&"Profile storage unavailable".into());
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sanitize_repairs_invalid_values() {
        let p = Profile {
            selected_map: "moon".into(),
            character: "ninja".into(),
            quality: "max".into(),
            volume: 400.0,
            sensitivity: f32::NAN,
            ..Profile::default()
        }
        .sanitize();
        assert_eq!(p.selected_map, "arena");
        assert_eq!(p.character, "vanguard");
        assert_eq!(p.quality, "medium");
        assert_eq!(p.volume, 100.0);
        assert_eq!(p.sensitivity, 0.00225);
    }

    #[test]
    fn unknown_character_falls_back_to_vanguard() {
        assert_eq!(char_def("ghost").name, "VANGUARD");
        assert_eq!(char_def("heavy").hp, 125.0);
    }
}
