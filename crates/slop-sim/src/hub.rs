//! Command center: operative profile and settings panels.

use web_sys::{Event, MouseEvent};

use crate::game::with_game;
use crate::math::clamp;
use crate::profile::{CHARACTER_DEFS, COLOR_OPTIONS};
use crate::ui::{self, escape_html};

pub fn open(tab: &str) {
    ui::set_display("hub", "block");
    render(tab);
}

fn selected(cond: bool) -> &'static str {
    if cond { "selected" } else { "" }
}

pub fn render(tab: &str) {
    for b in ui::query_all(".hub-tab") {
        let active = b.get_attribute("data-tab").as_deref() == Some(tab);
        let _ = b.class_list().toggle_with_force("active", active);
    }
    let Some(body) = ui::el("hubBody") else { return };
    let Some(html) = with_game(|g| {
        let p = &g.profile;
        if tab == "profile" {
            let classes: String = CHARACTER_DEFS
                .iter()
                .map(|c| {
                    format!(
                        r#"<option value="{}" {}>{} / {} / HP {}</option>"#,
                        c.id,
                        selected(p.character == c.id),
                        c.name,
                        c.label,
                        c.hp
                    )
                })
                .collect();
            let skins: String = [("standard", "TACTICAL"), ("urban", "URBAN"), ("jungle", "JUNGLE"), ("carbon", "CARBON")]
                .iter()
                .map(|(v, n)| format!(r#"<option value="{v}" {}>{n}</option>"#, selected(p.body_skin == *v)))
                .collect();
            let swatches: String = COLOR_OPTIONS
                .iter()
                .map(|c| {
                    format!(
                        r#"<button class="swatch {}" data-color="{c}" style="background:{c}" title="{c}"></button>"#,
                        selected(p.color == *c)
                    )
                })
                .collect();
            format!(
                r#"<div class="hub-grid"><div class="hub-card"><h3>OPERATOR IDENTITY</h3><div class="hub-row"><label>CALLSIGN</label><input class="hub-input" id="profileName" maxlength="16" value="{}"></div><div class="hub-row"><label>CLASS</label><select class="hub-select" id="characterSelect">{classes}</select></div><div class="hub-row"><label>BODY FINISH</label><select class="hub-select" id="bodySkin">{skins}</select></div><p class="hub-muted">CLASS affects movement speed and maximum HP.</p><button class="hub-btn primary" id="saveProfileBtn">SAVE OPERATIVE</button></div><div class="hub-card"><h3>PLAYER COLOR</h3><div class="swatches">{swatches}</div></div></div>"#,
                escape_html(&p.name)
            )
        } else {
            let maps: String = [("arena", "NEON ARENA"), ("jungle", "JADE JUNGLE"), ("city", "NIGHT CITY")]
                .iter()
                .map(|(v, n)| format!(r#"<option value="{v}" {}>{n}</option>"#, selected(g.selected_map == *v)))
                .collect();
            let qualities: String = ["low", "medium", "high", "ultra"]
                .iter()
                .map(|q| format!(r#"<option value="{q}" {}>{}</option>"#, selected(p.quality == *q), q.to_uppercase()))
                .collect();
            let fps: String = [(0, "UNLOCKED"), (60, "60 FPS"), (120, "120 FPS"), (144, "144 FPS"), (240, "240 FPS")]
                .iter()
                .map(|(v, n)| format!(r#"<option value="{v}" {}>{n}</option>"#, selected(p.fps_limit as i32 == *v)))
                .collect();
            format!(
                r#"<div class="hub-grid"><div class="hub-card"><h3>AIM SENSITIVITY</h3><div class="hub-row"><label>GENERAL</label><input id="sensRange" type="range" min="0.0007" max="0.006" step="0.00005" value="{sens}"></div><div id="sensValue">{sens:.5}</div><div class="hub-row"><label>SNIPER 4X</label><input id="sniperSensRange" type="range" min="0.00015" max="0.003" step="0.00005" value="{snip}"></div><div id="sniperSensValue">{snip:.5}</div><p class="hub-muted">SNIPER sensitivity is independent from general mouse, touch and gamepad look sensitivity.</p></div><div class="hub-card"><h3>GAME SETTINGS</h3><div class="hub-row"><label>ARENA</label><select class="hub-select" id="mapSelect">{maps}</select></div><div class="hub-row"><label>MASTER VOLUME</label><input id="volumeRange" type="range" min="0" max="100" value="{vol}"></div><div id="volumeValue">{vol}%</div><div class="hub-row"><label>QUALITY</label><select class="hub-select" id="qualitySelect">{qualities}</select></div><div class="hub-row"><label>FPS LIMIT</label><select class="hub-select" id="fpsSelect">{fps}</select></div><p class="hub-muted">LOW quality also disables antialiasing after a page reload.</p><button class="hub-btn primary" id="applySettingsBtn">APPLY SETTINGS</button></div></div>"#,
                sens = p.sensitivity,
                snip = p.sniper_sensitivity,
                vol = p.volume,
            )
        }
    }) else {
        return;
    };
    ui::set_text("hubHeading", if tab == "profile" { "OPERATIVE PROFILE" } else { "CONTROL SETTINGS" });
    body.set_inner_html(&html);

    if tab == "profile" {
        for b in ui::query_all("#hubBody [data-color]") {
            let color = b.get_attribute("data-color").unwrap_or_default();
            ui::on(&b, "click", move |_: MouseEvent| {
                with_game(|g| {
                    g.profile.color = color.clone();
                    g.profile.save();
                });
                render("profile");
            });
        }
        ui::on_id("saveProfileBtn", "click", |_: MouseEvent| {
            let name: String = ui::input_value("profileName").trim().chars().take(16).filter(|c| *c != '<' && *c != '>').collect();
            let character = ui::input_value("characterSelect");
            let skin = ui::input_value("bodySkin");
            with_game(|g| {
                g.profile.name = if name.is_empty() { "OPERATOR".into() } else { name.clone() };
                g.profile.character = character.clone();
                g.profile.body_skin = skin.clone();
                g.profile = g.profile.clone().sanitize();
                g.profile.save();
            });
            render("profile");
            with_game(|g| g.show_toast("OPERATIVE SAVED"));
        });
        return;
    }

    ui::on_id("sensRange", "input", |_: Event| {
        let v: f32 = ui::input_value("sensRange").parse().unwrap_or(0.0);
        ui::set_text("sensValue", &format!("{v:.5}"));
    });
    ui::on_id("sniperSensRange", "input", |_: Event| {
        let v: f32 = ui::input_value("sniperSensRange").parse().unwrap_or(0.0);
        ui::set_text("sniperSensValue", &format!("{v:.5}"));
    });
    ui::on_id("volumeRange", "input", |_: Event| {
        let v = clamp(ui::input_value("volumeRange").parse().unwrap_or(75.0), 0.0, 100.0);
        ui::set_text("volumeValue", &format!("{v}%"));
        with_game(|g| {
            g.profile.volume = v;
            g.apply_volume();
        });
    });
    ui::on_id("volumeRange", "change", |_: Event| {
        with_game(|g| g.profile.save());
    });
    ui::on_id("applySettingsBtn", "click", |_: MouseEvent| {
        let map = ui::input_value("mapSelect");
        let sens = ui::input_value("sensRange").parse().unwrap_or(f32::NAN);
        let snip = ui::input_value("sniperSensRange").parse().unwrap_or(f32::NAN);
        let vol = ui::input_value("volumeRange").parse().unwrap_or(f32::NAN);
        let quality = ui::input_value("qualitySelect");
        let fps = ui::input_value("fpsSelect").parse().unwrap_or(0.0);
        with_game(|g| {
            let p = &mut g.profile;
            p.sensitivity = sens;
            p.sniper_sensitivity = snip;
            p.volume = vol;
            p.quality = quality.clone();
            p.fps_limit = fps;
            p.selected_map = map.clone();
            *p = p.clone().sanitize();
            p.save();
            g.selected_map = g.profile.selected_map.clone();
            g.apply_volume();
            g.show_toast("SETTINGS APPLIED");
        });
    });
}
