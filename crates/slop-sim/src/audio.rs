//! Web Audio: synthesized combat sounds plus optional local CC0 sample playback.

use std::cell::RefCell;
use std::collections::HashMap;
use std::rc::Rc;

use wasm_bindgen::{JsCast, JsValue};
use wasm_bindgen_futures::JsFuture;
use web_sys::{
    AudioBuffer, AudioContext, AudioContextState, AudioNode, BiquadFilterType, GainNode, OscillatorType, Response,
};

use crate::math::clamp;

/// Sample roles from `Assets/audio/manifest.json` (written by the Freesound downloader).
const SFX_ROLES: [&str; 16] = [
    "rifle",
    "machineGun",
    "shotgun",
    "sniper",
    "distant",
    "fleshHit",
    "headImpact",
    "metalHit",
    "wallImpact",
    "ricochet",
    "reload",
    "casing",
    "explosion",
    "hitmarker",
    "jetpack",
    "damageHit",
];

#[derive(Clone, Copy)]
enum Env {
    /// Set `peak` at start, exponential decay to 0.001 at `end`.
    Decay { peak: f32, end: f64 },
    /// Linear attack from ~0 to `peak` over `attack`, exponential decay to 0.001 at `end`.
    AttackDecay { peak: f32, attack: f64, end: f64 },
}

struct Filt {
    kind: BiquadFilterType,
    /// First entry is set, later ones are exponential ramps: (frequency, time offset).
    freq: Vec<(f32, f64)>,
    q: Option<f32>,
}

fn filt(kind: BiquadFilterType, freq: &[(f32, f64)]) -> Option<Filt> {
    Some(Filt { kind, freq: freq.to_vec(), q: None })
}

pub struct Audio {
    ctx: Option<AudioContext>,
    master: Option<GainNode>,
    noise: Option<AudioBuffer>,
    ambient_started: bool,
    sfx_load_started: bool,
    sfx: Rc<RefCell<HashMap<String, AudioBuffer>>>,
    volume: f32,
}

impl Audio {
    pub fn new(volume_percent: f32) -> Audio {
        Audio {
            ctx: None,
            master: None,
            noise: None,
            ambient_started: false,
            sfx_load_started: false,
            sfx: Rc::new(RefCell::new(HashMap::new())),
            volume: clamp(volume_percent / 100.0, 0.0, 1.0),
        }
    }

    fn out(&self) -> Option<AudioNode> {
        self.master.as_ref().map(|g| g.clone().unchecked_into())
    }

    /// Creates/resumes the context. Must be called from a user gesture at least once.
    pub fn unlock(&mut self) {
        if self.ctx.is_none() {
            let Ok(ctx) = AudioContext::new() else { return };
            let Ok(master) = ctx.create_gain() else { return };
            master.gain().set_value(self.volume);
            let _ = master.connect_with_audio_node(&ctx.destination());
            self.ctx = Some(ctx);
            self.master = Some(master);
        }
        let Some(ctx) = self.ctx.clone() else { return };
        if ctx.state() == AudioContextState::Suspended {
            let _ = ctx.resume();
        }
        if self.noise.is_none() {
            let rate = ctx.sample_rate();
            let len = (rate * 0.095) as u32;
            if let Ok(buf) = ctx.create_buffer(1, len, rate) {
                let mut data: Vec<f32> = (0..len)
                    .map(|i| (js_sys::Math::random() as f32 * 2.0 - 1.0) * (1.0 - i as f32 / len as f32).powf(2.2))
                    .collect();
                let _ = buf.copy_to_channel(&mut data, 0);
                self.noise = Some(buf);
            }
        }
        if !self.ambient_started {
            self.ambient_started = true;
            let _ = self.start_ambient(&ctx);
        }
        self.load_samples();
    }

    fn start_ambient(&self, ctx: &AudioContext) -> Result<(), JsValue> {
        let out = self.out().ok_or("no master")?;
        let bus = ctx.create_gain()?;
        bus.gain().set_value(0.18);
        bus.connect_with_audio_node(&out)?;
        let low = ctx.create_oscillator()?;
        low.set_type(OscillatorType::Sine);
        low.frequency().set_value(48.0);
        let lf = ctx.create_biquad_filter()?;
        lf.set_type(BiquadFilterType::Lowpass);
        lf.frequency().set_value(110.0);
        let lg = ctx.create_gain()?;
        lg.gain().set_value(0.11);
        low.connect_with_audio_node(&lf)?;
        lf.connect_with_audio_node(&lg)?;
        lg.connect_with_audio_node(&bus)?;
        low.start()?;
        let pulse = ctx.create_oscillator()?;
        pulse.set_type(OscillatorType::Triangle);
        pulse.frequency().set_value(73.0);
        let pg = ctx.create_gain()?;
        pg.gain().set_value(0.018);
        pulse.connect_with_audio_node(&pg)?;
        pg.connect_with_audio_node(&bus)?;
        pulse.start()?;
        Ok(())
    }

    fn load_samples(&mut self) {
        if self.sfx_load_started {
            return;
        }
        let Some(ctx) = self.ctx.clone() else { return };
        self.sfx_load_started = true;
        let store = self.sfx.clone();
        wasm_bindgen_futures::spawn_local(async move {
            let Ok(manifest) = fetch_json("Assets/audio/manifest.json").await else {
                web_sys::console::info_1(&"[SLOPSHOOTER] no local SFX manifest; using synthesized sounds".into());
                return;
            };
            let assets = js_sys::Reflect::get(&manifest, &"assets".into()).unwrap_or(JsValue::UNDEFINED);
            for role in SFX_ROLES {
                let entry = js_sys::Reflect::get(&assets, &role.into()).unwrap_or(JsValue::UNDEFINED);
                let Some(file) = js_sys::Reflect::get(&entry, &"file".into()).ok().and_then(|f| f.as_string()) else {
                    continue;
                };
                if let Ok(buf) = fetch_audio(&ctx, &file).await {
                    store.borrow_mut().insert(role.to_string(), buf);
                }
            }
            let n = store.borrow().len();
            web_sys::console::info_1(&format!("[SLOPSHOOTER] loaded {n}/{} SFX samples", SFX_ROLES.len()).into());
        });
    }

    pub fn set_volume(&mut self, percent: f32) {
        self.volume = clamp(percent / 100.0, 0.0, 1.0);
        if let (Some(ctx), Some(m)) = (&self.ctx, &self.master) {
            let _ = m.gain().set_target_at_time(self.volume, ctx.current_time(), 0.035);
        }
    }

    fn sample(&self, key: &str, volume: f32, lowpass: f32) -> bool {
        let (Some(ctx), Some(out)) = (&self.ctx, self.out()) else { return false };
        let Some(buffer) = self.sfx.borrow().get(key).cloned() else { return false };
        let run = || -> Result<(), JsValue> {
            let src = ctx.create_buffer_source()?;
            src.set_buffer(Some(&buffer));
            let gain = ctx.create_gain()?;
            gain.gain().set_value_at_time(volume.max(0.0), ctx.current_time())?;
            src.connect_with_audio_node(&gain)?;
            let mut node: AudioNode = gain.unchecked_into();
            if lowpass > 0.0 {
                let f = ctx.create_biquad_filter()?;
                f.set_type(BiquadFilterType::Lowpass);
                f.frequency().set_value(lowpass);
                node.connect_with_audio_node(&f)?;
                node = f.unchecked_into();
            }
            node.connect_with_audio_node(&out)?;
            src.start()?;
            Ok(())
        };
        run().is_ok()
    }

    fn tone(&self, wave: OscillatorType, freq: &[(f32, f64)], filter: Option<Filt>, env: Env, offset: f64) {
        let (Some(ctx), Some(out)) = (&self.ctx, self.out()) else { return };
        let t = ctx.current_time() + offset;
        let run = || -> Result<(), JsValue> {
            let o = ctx.create_oscillator()?;
            o.set_type(wave);
            for (i, (f, at)) in freq.iter().enumerate() {
                if i == 0 {
                    o.frequency().set_value_at_time(*f, t + at)?;
                } else {
                    o.frequency().exponential_ramp_to_value_at_time(*f, t + at)?;
                }
            }
            let g = ctx.create_gain()?;
            let end = match env {
                Env::Decay { peak, end } => {
                    g.gain().set_value_at_time(peak, t)?;
                    g.gain().exponential_ramp_to_value_at_time(0.001, t + end)?;
                    end
                }
                Env::AttackDecay { peak, attack, end } => {
                    g.gain().set_value_at_time(0.0001, t)?;
                    g.gain().linear_ramp_to_value_at_time(peak, t + attack)?;
                    g.gain().exponential_ramp_to_value_at_time(0.001, t + end)?;
                    end
                }
            };
            match filter {
                Some(fl) => {
                    let f = ctx.create_biquad_filter()?;
                    f.set_type(fl.kind);
                    for (i, (v, at)) in fl.freq.iter().enumerate() {
                        if i == 0 {
                            f.frequency().set_value_at_time(*v, t + at)?;
                        } else {
                            f.frequency().exponential_ramp_to_value_at_time(*v, t + at)?;
                        }
                    }
                    if let Some(q) = fl.q {
                        f.q().set_value(q);
                    }
                    o.connect_with_audio_node(&f)?;
                    f.connect_with_audio_node(&g)?;
                }
                None => {
                    o.connect_with_audio_node(&g)?;
                }
            }
            g.connect_with_audio_node(&out)?;
            o.start_with_when(t)?;
            o.stop_with_when(t + end + 0.01)?;
            Ok(())
        };
        let _ = run();
    }

    fn noise_burst(&self, len_s: f32, filter: Option<Filt>, env: Env, looped: bool, use_shared: bool) {
        let (Some(ctx), Some(out)) = (&self.ctx, self.out()) else { return };
        let t = ctx.current_time();
        let run = || -> Result<(), JsValue> {
            let buf = if use_shared {
                self.noise.clone().ok_or("no noise")?
            } else {
                let rate = ctx.sample_rate();
                let len = (rate * len_s) as u32;
                let b = ctx.create_buffer(1, len, rate)?;
                let mut d: Vec<f32> = (0..len)
                    .map(|i| (js_sys::Math::random() as f32 * 2.0 - 1.0) * (1.0 - i as f32 / len as f32))
                    .collect();
                b.copy_to_channel(&mut d, 0)?;
                b
            };
            let src = ctx.create_buffer_source()?;
            src.set_buffer(Some(&buf));
            src.set_loop(looped);
            let g = ctx.create_gain()?;
            let end = match env {
                Env::Decay { peak, end } => {
                    g.gain().set_value_at_time(peak, t)?;
                    g.gain().exponential_ramp_to_value_at_time(0.001, t + end)?;
                    end
                }
                Env::AttackDecay { peak, attack, end } => {
                    g.gain().set_value_at_time(0.0001, t)?;
                    g.gain().linear_ramp_to_value_at_time(peak, t + attack)?;
                    g.gain().exponential_ramp_to_value_at_time(0.001, t + end)?;
                    end
                }
            };
            if let Some(fl) = filter {
                let f = ctx.create_biquad_filter()?;
                f.set_type(fl.kind);
                for (i, (v, at)) in fl.freq.iter().enumerate() {
                    if i == 0 {
                        f.frequency().set_value_at_time(*v, t + at)?;
                    } else {
                        f.frequency().exponential_ramp_to_value_at_time(*v, t + at)?;
                    }
                }
                if let Some(q) = fl.q {
                    f.q().set_value(q);
                }
                src.connect_with_audio_node(&f)?;
                f.connect_with_audio_node(&g)?;
            } else {
                src.connect_with_audio_node(&g)?;
            }
            g.connect_with_audio_node(&out)?;
            src.start_with_when(t)?;
            if looped {
                src.unchecked_ref::<web_sys::AudioScheduledSourceNode>().stop_with_when(t + end + 0.02)?;
            }
            Ok(())
        };
        let _ = run();
    }

    pub fn shot(&self, weapon: usize, remote: bool, distance: f32) {
        if self.ctx.is_none() {
            return;
        }
        let sniper = weapon == 3;
        let dist_gain = if remote { clamp(1.0 - distance / 95.0, 0.12, 0.78) } else { 1.0 };
        let key = if sniper {
            if remote { "distant" } else { "sniper" }
        } else if weapon == 1 {
            "shotgun"
        } else if weapon == 0 {
            "machineGun"
        } else {
            "rifle"
        };
        let volume = if remote {
            dist_gain * if sniper { 1.65 } else { 1.2 }
        } else if sniper {
            3.8
        } else if weapon == 0 {
            2.2
        } else {
            2.6
        };
        let lp = if remote { clamp(7800.0 - distance * 65.0, 1100.0, 7800.0) } else { 0.0 };
        if self.sample(key, volume, lp) {
            return;
        }
        let gain = if remote { 0.68 } else { 1.0 };
        let base = match weapon {
            1 => 1.25,
            2 => 0.82,
            3 => 1.9,
            _ => 1.0,
        };
        let (f0, f1) = match weapon {
            1 => (92.0, 31.0),
            2 => (168.0, 44.0),
            3 => (54.0, 24.0),
            _ => (126.0, 44.0),
        };
        let fl0 = match weapon {
            1 => 510.0,
            3 => 1250.0,
            _ => 1050.0,
        };
        let s = |a: f64, b: f64| if sniper { a } else { b };
        self.tone(
            OscillatorType::Sawtooth,
            &[(f0, 0.0), (f1, s(0.34, 0.105))],
            filt(BiquadFilterType::Lowpass, &[(fl0, 0.0), (if sniper { 155.0 } else { 190.0 }, s(0.37, 0.11))]),
            Env::Decay { peak: (if sniper { 0.42 } else { 0.15 }) * gain * dist_gain * base, end: s(0.4, 0.12) },
            0.0,
        );
        let c0 = match weapon {
            2 => 1180.0,
            3 => 3400.0,
            _ => 2100.0,
        };
        self.tone(
            OscillatorType::Square,
            &[(c0, 0.0), (if sniper { 430.0 } else { 320.0 }, s(0.12, 0.028))],
            None,
            Env::Decay { peak: (if sniper { 0.14 } else { 0.028 }) * gain * dist_gain, end: s(0.14, 0.034) },
            0.0,
        );
        if sniper {
            self.tone(
                OscillatorType::Sine,
                &[(48.0, 0.0), (25.0, 0.42)],
                filt(BiquadFilterType::Lowpass, &[(95.0, 0.0)]),
                Env::Decay { peak: 0.24, end: 0.44 },
                0.0,
            );
        }
    }

    pub fn hit(&self, head: bool, confirmed: bool) {
        if self.ctx.is_none() {
            return;
        }
        if confirmed && self.sample("hitmarker", 0.95, 0.0) {
            return;
        }
        if !confirmed && self.sample(if head { "headImpact" } else { "fleshHit" }, if head { 1.05 } else { 0.9 }, 0.0) {
            return;
        }
        let freqs = if head { [1380.0, 1960.0] } else { [920.0, 620.0] };
        for (i, f) in freqs.iter().enumerate() {
            let d = i as f64 * 0.018;
            self.tone(
                OscillatorType::Triangle,
                &[(*f, 0.0), (f * 0.48, 0.095)],
                None,
                Env::Decay { peak: if head { 0.075 } else { 0.052 }, end: 0.11 },
                d,
            );
        }
    }

    pub fn kill(&self) {
        for (i, f) in [110.0, 440.0, 660.0, 990.0, 1320.0].iter().enumerate() {
            let d = i as f64 * 0.035;
            if i == 0 {
                self.tone(OscillatorType::Sawtooth, &[(*f, 0.0), (42.0, 0.4)], None, Env::Decay { peak: 0.11, end: 0.42 }, d);
            } else {
                self.tone(OscillatorType::Sine, &[(*f, 0.0)], None, Env::Decay { peak: 0.045, end: 0.42 - d }, d);
            }
        }
    }

    pub fn explosion(&self, power: f32) {
        if self.ctx.is_none() {
            return;
        }
        if self.sample("explosion", (0.95 * power).min(2.4), 0.0) {
            return;
        }
        self.tone(
            OscillatorType::Sawtooth,
            &[(88.0, 0.0), (24.0, 0.42)],
            filt(BiquadFilterType::Lowpass, &[(420.0, 0.0), (70.0, 0.4)]),
            Env::Decay { peak: 0.19 * power, end: 0.46 },
            0.0,
        );
        self.noise_burst(0.28, filt(BiquadFilterType::Lowpass, &[(950.0, 0.0)]), Env::Decay { peak: 0.13 * power, end: 0.28 }, false, false);
    }

    pub fn shockwave(&self) {
        self.tone(
            OscillatorType::Sine,
            &[(58.0, 0.0), (22.0, 0.5)],
            filt(BiquadFilterType::Lowpass, &[(115.0, 0.0)]),
            Env::Decay { peak: 0.24, end: 0.55 },
            0.0,
        );
        self.tone(OscillatorType::Triangle, &[(170.0, 0.0), (42.0, 0.36)], None, Env::Decay { peak: 0.075, end: 0.38 }, 0.0);
        self.explosion(0.72);
    }

    pub fn shield(&self) {
        for (i, f) in [540.0, 810.0, 1215.0].iter().enumerate() {
            let d = i as f64 * 0.045;
            self.tone(OscillatorType::Sine, &[(*f, 0.0), (f * 1.35, 0.14)], None, Env::Decay { peak: 0.065, end: 0.24 }, d);
        }
    }

    pub fn jetpack(&self) {
        if self.ctx.is_none() {
            return;
        }
        if self.sample("jetpack", 1.2, 0.0) {
            self.launch();
            return;
        }
        if self.noise.is_some() {
            let f = Filt { kind: BiquadFilterType::Bandpass, freq: vec![(680.0, 0.0), (240.0, 1.05)], q: Some(0.72) };
            self.noise_burst(0.0, Some(f), Env::AttackDecay { peak: 0.16, attack: 0.055, end: 1.08 }, true, true);
        }
        self.tone(
            OscillatorType::Sawtooth,
            &[(104.0, 0.0), (38.0, 1.12)],
            filt(BiquadFilterType::Lowpass, &[(390.0, 0.0), (105.0, 1.1)]),
            Env::AttackDecay { peak: 0.12, attack: 0.04, end: 1.12 },
            0.0,
        );
        self.launch();
    }

    pub fn launch(&self) {
        self.tone(
            OscillatorType::Sawtooth,
            &[(180.0, 0.0), (980.0, 0.22)],
            filt(BiquadFilterType::Highpass, &[(220.0, 0.0)]),
            Env::Decay { peak: 0.075, end: 0.28 },
            0.0,
        );
    }

    pub fn headshot(&self) {
        if self.ctx.is_none() {
            return;
        }
        if self.sample("hitmarker", 1.15, 0.0) {
            return;
        }
        self.tone(
            OscillatorType::Sine,
            &[(1450.0, 0.0), (2850.0, 0.075), (1180.0, 0.24)],
            filt(BiquadFilterType::Highpass, &[(700.0, 0.0)]),
            Env::Decay { peak: 0.095, end: 0.27 },
            0.0,
        );
    }

    pub fn pickup(&self, kind: &str) {
        let notes = match kind {
            "repair" => [420.0, 630.0, 840.0],
            "shield" => [390.0, 585.0, 880.0],
            "overdrive" => [520.0, 780.0, 1170.0],
            _ => [330.0, 495.0, 740.0],
        };
        for (i, f) in notes.iter().enumerate() {
            let d = i as f64 * 0.045;
            self.tone(OscillatorType::Sine, &[(*f, 0.0), (f * 1.18, 0.12)], None, Env::Decay { peak: 0.045, end: 0.22 }, d);
        }
    }

    pub fn switch(&self) {
        for (i, f) in [740.0, 1080.0, 560.0].iter().enumerate() {
            let d = i as f64 * 0.055;
            self.tone(OscillatorType::Square, &[(*f, 0.0), (250.0, 0.045)], None, Env::Decay { peak: 0.025, end: 0.055 }, d);
        }
    }

    pub fn dash(&self) {
        self.tone(
            OscillatorType::Sawtooth,
            &[(95.0, 0.0), (520.0, 0.18)],
            filt(BiquadFilterType::Highpass, &[(130.0, 0.0)]),
            Env::Decay { peak: 0.045, end: 0.21 },
            0.0,
        );
    }

    pub fn land(&self, power: f32) {
        self.tone(
            OscillatorType::Sine,
            &[(92.0, 0.0), (34.0, 0.13)],
            filt(BiquadFilterType::Lowpass, &[(190.0, 0.0)]),
            Env::Decay { peak: 0.07 * power, end: 0.15 },
            0.0,
        );
    }

    pub fn shield_impact(&self) {
        self.tone(
            OscillatorType::Triangle,
            &[(960.0, 0.0), (170.0, 0.16)],
            filt(BiquadFilterType::Bandpass, &[(720.0, 0.0)]),
            Env::Decay { peak: 0.085, end: 0.18 },
            0.0,
        );
    }

    pub fn damage(&self) {
        if self.ctx.is_none() {
            return;
        }
        if self.sample("damageHit", 0.95, 0.0) {
            return;
        }
        self.tone(
            OscillatorType::Sawtooth,
            &[(115.0, 0.0), (42.0, 0.19)],
            filt(BiquadFilterType::Lowpass, &[(260.0, 0.0)]),
            Env::Decay { peak: 0.075, end: 0.2 },
            0.0,
        );
    }

    pub fn reload(&self) {
        if self.ctx.is_none() {
            return;
        }
        if self.sample("reload", 1.15, 0.0) {
            return;
        }
        for (i, d) in [0.0, 0.12, 0.34].iter().enumerate() {
            let f = [520.0, 760.0, 430.0][i];
            self.tone(OscillatorType::Square, &[(f, 0.0), (180.0, 0.055)], None, Env::Decay { peak: 0.028, end: 0.065 }, *d);
        }
    }

    pub fn footstep(&self) {
        self.tone(
            OscillatorType::Triangle,
            &[(105.0, 0.0), (48.0, 0.07)],
            filt(BiquadFilterType::Lowpass, &[(240.0, 0.0)]),
            Env::Decay { peak: 0.022, end: 0.075 },
            0.0,
        );
    }
}

async fn fetch_response(url: &str) -> Result<Response, JsValue> {
    let window = web_sys::window().ok_or("no window")?;
    let resp: Response = JsFuture::from(window.fetch_with_str(url)).await?.dyn_into()?;
    if !resp.ok() {
        return Err(JsValue::from_str("HTTP error"));
    }
    Ok(resp)
}

async fn fetch_json(url: &str) -> Result<JsValue, JsValue> {
    let resp = fetch_response(url).await?;
    JsFuture::from(resp.json()?).await
}

async fn fetch_audio(ctx: &AudioContext, url: &str) -> Result<AudioBuffer, JsValue> {
    let resp = fetch_response(url).await?;
    let bytes: js_sys::ArrayBuffer = JsFuture::from(resp.array_buffer()?).await?.dyn_into()?;
    if bytes.byte_length() == 0 {
        return Err(JsValue::from_str("empty audio"));
    }
    let buf: AudioBuffer = JsFuture::from(ctx.decode_audio_data(&bytes)?).await?.dyn_into()?;
    Ok(buf)
}
