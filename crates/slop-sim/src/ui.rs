//! Thin DOM helpers for the HUD, menus and overlays defined in `index.html`.

use wasm_bindgen::closure::Closure;
use wasm_bindgen::JsCast;
use web_sys::{Document, Element, HtmlElement, HtmlInputElement, HtmlSelectElement};

pub fn window() -> web_sys::Window {
    web_sys::window().expect("window")
}

pub fn document() -> Document {
    window().document().expect("document")
}

pub fn el(id: &str) -> Option<HtmlElement> {
    document().get_element_by_id(id).and_then(|e| e.dyn_into::<HtmlElement>().ok())
}

pub fn set_text(id: &str, text: &str) {
    if let Some(e) = el(id) {
        if e.text_content().as_deref() != Some(text) {
            e.set_text_content(Some(text));
        }
    }
}

pub fn set_style(id: &str, prop: &str, value: &str) {
    if let Some(e) = el(id) {
        let _ = e.style().set_property(prop, value);
    }
}

pub fn set_display(id: &str, value: &str) {
    set_style(id, "display", value);
}

pub fn display_of(id: &str) -> String {
    el(id).and_then(|e| e.style().get_property_value("display").ok()).unwrap_or_default()
}

pub fn toggle_class(id: &str, class: &str, on: bool) {
    if let Some(e) = el(id) {
        let _ = e.class_list().toggle_with_force(class, on);
    }
}

/// Restarts a CSS animation by removing the class, forcing reflow and adding it again.
pub fn restart_class(id: &str, class: &str) {
    if let Some(e) = el(id) {
        let _ = e.class_list().remove_1(class);
        let _ = e.offset_width();
        let _ = e.class_list().add_1(class);
    }
}

pub fn set_disabled(id: &str, disabled: bool) {
    if let Some(e) = document().get_element_by_id(id) {
        if disabled {
            let _ = e.set_attribute("disabled", "");
        } else {
            let _ = e.remove_attribute("disabled");
        }
    }
}

pub fn input_value(id: &str) -> String {
    if let Some(e) = document().get_element_by_id(id) {
        if let Some(i) = e.dyn_ref::<HtmlInputElement>() {
            return i.value();
        }
        if let Some(s) = e.dyn_ref::<HtmlSelectElement>() {
            return s.value();
        }
    }
    String::new()
}

pub fn query(selector: &str) -> Option<HtmlElement> {
    document().query_selector(selector).ok().flatten().and_then(|e| e.dyn_into::<HtmlElement>().ok())
}

pub fn query_all(selector: &str) -> Vec<Element> {
    let mut out = Vec::new();
    if let Ok(list) = document().query_selector_all(selector) {
        for i in 0..list.length() {
            if let Some(n) = list.item(i).and_then(|n| n.dyn_into::<Element>().ok()) {
                out.push(n);
            }
        }
    }
    out
}

/// Runs `f` once after `ms` milliseconds.
pub fn after(ms: i32, f: impl FnOnce() + 'static) {
    let cb = Closure::once_into_js(f);
    let _ = window().set_timeout_with_callback_and_timeout_and_arguments_0(cb.unchecked_ref(), ms);
}

/// Adds an event listener that lives for the lifetime of the page.
pub fn on<E: wasm_bindgen::convert::FromWasmAbi + 'static>(
    target: &web_sys::EventTarget,
    event: &str,
    f: impl FnMut(E) + 'static,
) {
    let cb = Closure::<dyn FnMut(E)>::new(f);
    let _ = target.add_event_listener_with_callback(event, cb.as_ref().unchecked_ref());
    cb.forget();
}

/// Passive variant for touch listeners.
pub fn on_passive<E: wasm_bindgen::convert::FromWasmAbi + 'static>(
    target: &web_sys::EventTarget,
    event: &str,
    f: impl FnMut(E) + 'static,
) {
    let cb = Closure::<dyn FnMut(E)>::new(f);
    let opts = web_sys::AddEventListenerOptions::new();
    opts.set_passive(true);
    let _ = target.add_event_listener_with_callback_and_add_event_listener_options(
        event,
        cb.as_ref().unchecked_ref(),
        &opts,
    );
    cb.forget();
}

pub fn on_id<E: wasm_bindgen::convert::FromWasmAbi + 'static>(id: &str, event: &str, f: impl FnMut(E) + 'static) {
    if let Some(e) = document().get_element_by_id(id) {
        on(&e, event, f);
    }
}

pub fn escape_html(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for c in s.chars() {
        match c {
            '&' => out.push_str("&amp;"),
            '<' => out.push_str("&lt;"),
            '>' => out.push_str("&gt;"),
            '"' => out.push_str("&quot;"),
            '\'' => out.push_str("&#39;"),
            _ => out.push(c),
        }
    }
    out
}

/// Prepends a kill-feed line, keeps four lines and fades it out after 4.5 s.
pub fn feed(text: &str) {
    let Some(feed) = el("feed") else { return };
    let doc = document();
    let Ok(line) = doc.create_element("div") else { return };
    line.set_class_name("feedline");
    line.set_text_content(Some(text));
    let _ = feed.prepend_with_node_1(&line);
    while feed.child_element_count() > 4 {
        if let Some(last) = feed.last_element_child() {
            last.remove();
        }
    }
    after(4500, move || line.remove());
}

pub fn now_ms() -> f64 {
    window().performance().map(|p| p.now()).unwrap_or(0.0)
}

#[cfg(test)]
mod tests {
    use super::escape_html;

    #[test]
    fn escapes_markup() {
        assert_eq!(escape_html("<a href=\"x\">'&'</a>"), "&lt;a href=&quot;x&quot;&gt;&#39;&amp;&#39;&lt;/a&gt;");
    }
}
