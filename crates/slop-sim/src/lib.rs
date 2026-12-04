//! SLOPSHOOTER: browser arena FPS. Rendering (WebGL2), audio, input, HUD and
//! gameplay all live in this crate; the page only hosts markup and styles.

pub mod audio;
pub mod game;
pub mod hub;
pub mod math;
pub mod mesh;
pub mod physics;
pub mod profile;
pub mod render;
pub mod scene;
pub mod ui;
pub mod world;

use std::cell::RefCell;
use std::rc::Rc;

use wasm_bindgen::prelude::*;
use wasm_bindgen::JsCast;
use web_sys::{HtmlCanvasElement, KeyboardEvent, MouseEvent, PointerEvent, TouchEvent};

use game::{with_game, Game};

/// Starts the requestAnimationFrame loop. It stops itself once `Game::frame` returns false.
pub fn start_loop() {
    let slot: Rc<RefCell<Option<Closure<dyn FnMut(f64)>>>> = Rc::new(RefCell::new(None));
    let slot2 = slot.clone();
    *slot2.borrow_mut() = Some(Closure::new(move |now: f64| {
        let keep = with_game(|g| g.frame(now)).unwrap_or(true);
        if keep {
            if let Some(cb) = slot.borrow().as_ref() {
                let _ = ui::window().request_animation_frame(cb.as_ref().unchecked_ref());
            }
        } else {
            // Drop the closure on the next tick (cannot drop while it is running).
            let slot = slot.clone();
            ui::after(0, move || drop(slot.borrow_mut().take()));
        }
    }));
    if let Some(cb) = slot2.borrow().as_ref() {
        let _ = ui::window().request_animation_frame(cb.as_ref().unchecked_ref());
    };
}

fn click(id: &str, f: impl FnMut() + 'static) {
    let mut f = f;
    ui::on_id(id, "click", move |e: MouseEvent| {
        e.prevent_default();
        f();
    });
}

fn pointerdown(id: &str, f: impl FnMut(&PointerEvent) + 'static) {
    let mut f = f;
    ui::on_id(id, "pointerdown", move |e: PointerEvent| f(&e));
}

#[wasm_bindgen(start)]
pub fn main() -> Result<(), JsValue> {
    let doc = ui::document();
    let canvas: HtmlCanvasElement = doc
        .get_element_by_id("view")
        .ok_or("missing #view canvas")?
        .dyn_into()?;
    let game = Game::new(canvas.clone())?;
    game::install(game);

    let win = ui::window();

    // ---- keyboard
    ui::on(&win, "keydown", |e: KeyboardEvent| {
        let code = e.code();
        if matches!(code.as_str(), "Space" | "ArrowUp" | "ArrowDown" | "ArrowLeft" | "ArrowRight") {
            e.prevent_default();
        }
        let repeat = e.repeat();
        with_game(|g| {
            g.keys.insert(code.clone());
            match code.as_str() {
                "Space" if !repeat => g.space_pressed(),
                "KeyR" => g.start_reload(),
                "Digit1" => g.switch_weapon(0),
                "Digit2" => g.switch_weapon(1),
                "Digit3" => g.switch_weapon(2),
                "Digit4" => g.switch_weapon(3),
                "KeyC" if !repeat => g.toggle_crouch(),
                "KeyQ" if !repeat => g.activate_shield(false),
                "KeyF" if !repeat => g.activate_shockwave(),
                "KeyE" if !repeat => g.start_air_brake(),
                "Escape" if g.running && g.pointer_locked => g.pause_game(),
                _ => {}
            }
        });
    });
    ui::on(&win, "keyup", |e: KeyboardEvent| {
        let code = e.code();
        with_game(|g| {
            g.keys.remove(&code);
            if code == "KeyE" {
                g.stop_air_brake(true);
            }
        });
    });

    // ---- mouse
    ui::on(&doc, "mousemove", |e: MouseEvent| {
        with_game(|g| {
            if g.running && g.pointer_locked {
                g.look(e.movement_x() as f32, e.movement_y() as f32, false);
            }
        });
    });
    ui::on(&canvas, "mousedown", |e: MouseEvent| {
        with_game(|g| match e.button() {
            0 => {
                if g.running && !g.pointer_locked {
                    g.canvas.request_pointer_lock();
                    return;
                }
                g.mouse_down = true;
                g.semi_fired = false;
                g.audio.unlock();
            }
            2 => {
                e.prevent_default();
                if g.running && g.pointer_locked {
                    g.audio.unlock();
                    if g.is_sniper() {
                        g.set_sniper_aiming(true);
                    } else {
                        g.activate_shockwave();
                    }
                }
            }
            _ => {}
        });
    });
    ui::on(&win, "mouseup", |e: MouseEvent| {
        with_game(|g| match e.button() {
            0 => {
                g.mouse_down = false;
                g.semi_fired = false;
            }
            2 => g.set_sniper_aiming(false),
            _ => {}
        });
    });
    ui::on(&canvas, "contextmenu", |e: MouseEvent| e.prevent_default());
    {
        let canvas = canvas.clone();
        ui::on(&doc, "pointerlockchange", move |_: web_sys::Event| {
            let locked = ui::document()
                .pointer_lock_element()
                .is_some_and(|el| el == *canvas.unchecked_ref::<web_sys::Element>());
            with_game(|g| g.on_pointer_lock_change(locked));
        });
    }

    // ---- menu / overlay buttons
    click("resumeBtn", || {
        with_game(|g| g.resume());
    });
    click("exitBtn", || {
        with_game(|g| g.exit_to_menu());
    });
    click("rematchBtn", || {
        with_game(|g| g.start_next_round());
    });
    click("matchExitBtn", || {
        with_game(|g| g.exit_to_menu());
    });
    click("soloBtn", || {
        with_game(|g| g.start_solo());
    });
    click("hostBtn", || {
        with_game(|g| g.host_room());
    });
    click("joinBtn", || {
        with_game(|g| g.join_room());
    });
    ui::on_id("joinCode", "keydown", |e: KeyboardEvent| {
        if e.key() == "Enter" {
            with_game(|g| g.join_room());
        }
    });
    click("shockAbility", || {
        with_game(|g| {
            g.audio.unlock();
            g.activate_shockwave();
        });
    });
    click("crouchBtn", || {
        with_game(|g| g.toggle_crouch());
    });
    click("sniperBtn", || {
        with_game(|g| g.toggle_touch_sniper());
    });

    // ---- command center
    click("hubBtn", || hub::open("settings"));
    click("hubClose", || ui::set_display("hub", "none"));
    for tab in ui::query_all(".hub-tab") {
        let name = tab.get_attribute("data-tab").unwrap_or_default();
        ui::on(&tab, "click", move |_: MouseEvent| hub::render(&name));
    }
    if let Some(hub_el) = ui::el("hub") {
        let target = hub_el.clone();
        ui::on(&hub_el, "click", move |e: MouseEvent| {
            let on_backdrop = e
                .target()
                .and_then(|t| t.dyn_into::<web_sys::Element>().ok())
                .is_some_and(|t| t == *target.unchecked_ref::<web_sys::Element>());
            if on_backdrop {
                ui::set_display("hub", "none");
            }
        });
    }

    // ---- touch controls
    if let (Some(joy), Some(stick)) = (ui::el("joy"), ui::el("stick")) {
        let move_joy = {
            let joy = joy.clone();
            let stick = stick.clone();
            move |e: &PointerEvent| {
                let r = joy.get_bounding_client_rect();
                let dx = e.client_x() as f64 - (r.left() + r.width() / 2.0);
                let dy = e.client_y() as f64 - (r.top() + r.height() / 2.0);
                let m = (dx.hypot(dy) / 42.0).min(1.0);
                let ang = dy.atan2(dx);
                let (mx, my) = ((ang.cos() * m) as f32, (-ang.sin() * m) as f32);
                with_game(|g| {
                    g.touch.move_x = mx;
                    g.touch.move_y = my;
                });
                let _ = stick
                    .style()
                    .set_property("transform", &format!("translate({}px,{}px)", mx * 35.0, -my * 35.0));
            }
        };
        let mj = move_joy.clone();
        let joy2 = joy.clone();
        ui::on(&joy, "pointerdown", move |e: PointerEvent| {
            with_game(|g| g.touch.joy_pointer = Some(e.pointer_id()));
            let _ = joy2.set_pointer_capture(e.pointer_id());
            mj(&e);
        });
        ui::on(&joy, "pointermove", move |e: PointerEvent| {
            if with_game(|g| g.touch.joy_pointer == Some(e.pointer_id())).unwrap_or(false) {
                move_joy(&e);
            }
        });
        for ev in ["pointerup", "pointercancel"] {
            let stick = stick.clone();
            ui::on(&joy, ev, move |_: PointerEvent| {
                with_game(|g| {
                    g.touch.joy_pointer = None;
                    g.touch.move_x = 0.0;
                    g.touch.move_y = 0.0;
                });
                let _ = stick.style().set_property("transform", "");
            });
        }
    }
    pointerdown("fireBtn", |e| {
        e.prevent_default();
        with_game(|g| {
            g.mouse_down = true;
            g.semi_fired = false;
        });
    });
    for ev in ["pointerup", "pointercancel"] {
        ui::on_id("fireBtn", ev, |_: PointerEvent| {
            with_game(|g| {
                g.mouse_down = false;
                g.semi_fired = false;
            });
        });
    }
    pointerdown("jumpBtn", |_| {
        with_game(|g| g.touch.jump = true);
    });
    pointerdown("reloadBtn", |_| {
        with_game(|g| g.start_reload());
    });
    pointerdown("shieldBtn", |e| {
        e.prevent_default();
        with_game(|g| {
            g.audio.unlock();
            g.activate_shield(false);
        });
    });
    pointerdown("shockBtn", |e| {
        e.prevent_default();
        with_game(|g| {
            g.audio.unlock();
            g.activate_shockwave();
        });
    });

    // Right side of the screen is a look pad.
    ui::on_passive(&canvas, "touchstart", |e: TouchEvent| {
        let half = ui::window().inner_width().ok().and_then(|v| v.as_f64()).unwrap_or(0.0) * 0.42;
        let list = e.changed_touches();
        for i in 0..list.length() {
            if let Some(t) = list.get(i) {
                if t.client_x() as f64 > half {
                    with_game(|g| {
                        g.touch.look_touch = Some(t.identifier());
                        g.touch.last_x = t.client_x() as f32;
                        g.touch.last_y = t.client_y() as f32;
                    });
                }
            }
        }
    });
    ui::on_passive(&canvas, "touchmove", |e: TouchEvent| {
        let list = e.changed_touches();
        for i in 0..list.length() {
            if let Some(t) = list.get(i) {
                with_game(|g| {
                    if g.touch.look_touch == Some(t.identifier()) && g.running {
                        let (x, y) = (t.client_x() as f32, t.client_y() as f32);
                        let (dx, dy) = (x - g.touch.last_x, y - g.touch.last_y);
                        g.look(dx, dy, true);
                        g.touch.last_x = x;
                        g.touch.last_y = y;
                    }
                });
            }
        }
    });
    ui::on_passive(&canvas, "touchend", |e: TouchEvent| {
        let list = e.changed_touches();
        for i in 0..list.length() {
            if let Some(t) = list.get(i) {
                with_game(|g| {
                    if g.touch.look_touch == Some(t.identifier()) {
                        g.touch.look_touch = None;
                    }
                });
            }
        }
    });

    // ---- focus
    ui::on(&doc, "visibilitychange", |_: web_sys::Event| {
        let hidden = ui::document().hidden();
        with_game(|g| {
            if hidden {
                g.on_focus_lost();
            } else {
                g.reset_clock();
            }
        });
    });
    ui::on(&win, "blur", |_: web_sys::Event| {
        with_game(|g| g.on_focus_lost());
    });
    ui::on(&win, "gamepadconnected", |_: web_sys::Event| {
        with_game(|g| g.show_toast("GAMEPAD CONNECTED"));
    });

    web_sys::console::info_1(&"[SLOPSHOOTER] Rust/WASM runtime ready".into());
    Ok(())
}
