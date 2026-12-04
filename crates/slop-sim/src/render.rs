//! WebGL2 renderer approximating the three.js look the game was designed with:
//! physically based lighting, exponential fog, ACES filmic tone mapping and sRGB output.

use std::collections::HashMap;

use wasm_bindgen::{JsCast, JsValue};
use web_sys::{
    HtmlCanvasElement, WebGl2RenderingContext as Gl, WebGlBuffer, WebGlProgram, WebGlShader, WebGlUniformLocation,
    WebGlVertexArrayObject,
};

use crate::math::{Mat4, Vec3};
use crate::mesh::{LineData, MeshData};
use crate::scene::{Blend, DrawItem, LightItem, MeshId, Shading};

const MAX_POINT_LIGHTS: usize = 12;

const MESH_VS: &str = r#"#version 300 es
layout(location=0) in vec3 aPos;
layout(location=1) in vec3 aNormal;
uniform mat4 uViewProj;
uniform mat4 uView;
uniform mat4 uModel;
uniform mat3 uNormalMat;
out vec3 vWorld;
out vec3 vNormal;
out float vFogDepth;
void main(){
  vec4 world = uModel * vec4(aPos, 1.0);
  vWorld = world.xyz;
  vNormal = uNormalMat * aNormal;
  vFogDepth = -(uView * world).z;
  gl_Position = uViewProj * world;
}"#;

const COMMON_FS: &str = r#"
uniform float uExposure;
uniform vec3 uFogColor;
uniform float uFogDensity;
vec3 RRTAndODTFit(vec3 v){
  vec3 a = v * (v + 0.0245786) - 0.000090537;
  vec3 b = v * (0.983729 * v + 0.4329510) + 0.238081;
  return a / b;
}
vec3 acesFilmic(vec3 color){
  const mat3 ACESInputMat = mat3(0.59719, 0.07600, 0.02840, 0.35458, 0.90834, 0.13383, 0.04823, 0.01566, 0.83777);
  const mat3 ACESOutputMat = mat3(1.60475, -0.10208, -0.00327, -0.53108, 1.10813, -0.07276, -0.07367, -0.00605, 1.07602);
  color *= uExposure / 0.6;
  color = ACESInputMat * color;
  color = RRTAndODTFit(color);
  color = ACESOutputMat * color;
  return clamp(color, 0.0, 1.0);
}
vec3 linearToSRGB(vec3 c){
  return mix(pow(c, vec3(0.41666)) * 1.055 - vec3(0.055), c * 12.92, vec3(lessThanEqual(c, vec3(0.0031308))));
}
vec3 finishColor(vec3 linear, float fogDepth){
  vec3 c = linearToSRGB(acesFilmic(linear));
  float fogFactor = 1.0 - exp(-uFogDensity * uFogDensity * fogDepth * fogDepth);
  return mix(c, uFogColor, clamp(fogFactor, 0.0, 1.0));
}
"#;

const MESH_FS: &str = r#"
in vec3 vWorld;
in vec3 vNormal;
in float vFogDepth;
uniform vec3 uCameraPos;
uniform vec3 uColor;
uniform vec3 uEmissive;
uniform float uRoughness;
uniform float uMetalness;
uniform float uOpacity;
uniform int uUnlit;
uniform vec3 uHemiSky;
uniform vec3 uHemiGround;
uniform vec3 uDirDir[2];
uniform vec3 uDirColor[2];
uniform int uPointCount;
uniform vec3 uPointPos[12];
uniform vec3 uPointColor[12];
uniform float uPointDist[12];
out vec4 outColor;
const float PI = 3.141592653589793;
float D_GGX(float a2, float dotNH){
  float d = dotNH * dotNH * (a2 - 1.0) + 1.0;
  return a2 / (PI * d * d);
}
float V_GGX(float a2, float dotNL, float dotNV){
  float gv = dotNL * sqrt(a2 + (1.0 - a2) * dotNV * dotNV);
  float gl = dotNV * sqrt(a2 + (1.0 - a2) * dotNL * dotNL);
  return 0.5 / max(gv + gl, 1e-6);
}
vec3 F_Schlick(vec3 f0, float dotVH){
  float fresnel = exp2((-5.55473 * dotVH - 6.98316) * dotVH);
  return f0 * (1.0 - fresnel) + fresnel;
}
vec3 directLight(vec3 irradianceColor, vec3 L, vec3 N, vec3 V, vec3 diffuseColor, vec3 specColor, float a2){
  float dotNL = clamp(dot(N, L), 0.0, 1.0);
  if (dotNL <= 0.0) return vec3(0.0);
  vec3 H = normalize(L + V);
  float dotNV = clamp(dot(N, V), 1e-4, 1.0);
  float dotNH = clamp(dot(N, H), 0.0, 1.0);
  float dotVH = clamp(dot(V, H), 0.0, 1.0);
  vec3 irradiance = irradianceColor * dotNL;
  vec3 spec = F_Schlick(specColor, dotVH) * V_GGX(a2, dotNL, dotNV) * D_GGX(a2, dotNH);
  return irradiance * (diffuseColor / PI + spec);
}
void main(){
  vec3 color;
  if (uUnlit == 1) {
    color = uColor;
  } else {
    vec3 N = normalize(vNormal);
    if (!gl_FrontFacing) N = -N;
    vec3 V = normalize(uCameraPos - vWorld);
    vec3 diffuseColor = uColor * (1.0 - uMetalness);
    vec3 specColor = mix(vec3(0.04), uColor, uMetalness);
    float rough = clamp(uRoughness, 0.0525, 1.0);
    float a2 = pow(rough, 4.0);
    vec3 hemi = mix(uHemiGround, uHemiSky, 0.5 * N.y + 0.5);
    color = hemi * diffuseColor / PI;
    for (int i = 0; i < 2; i++) {
      color += directLight(uDirColor[i], normalize(uDirDir[i]), N, V, diffuseColor, specColor, a2);
    }
    for (int i = 0; i < 12; i++) {
      if (i >= uPointCount) break;
      vec3 toL = uPointPos[i] - vWorld;
      float d = length(toL);
      float falloff = 1.0 / max(d * d, 0.01);
      float cutoff = uPointDist[i];
      if (cutoff > 0.0) { float r = d / cutoff; float s = clamp(1.0 - r * r * r * r, 0.0, 1.0); falloff *= s * s; }
      color += directLight(uPointColor[i] * falloff, toL / max(d, 1e-4), N, V, diffuseColor, specColor, a2);
    }
    color += uEmissive;
  }
  outColor = vec4(finishColor(color, vFogDepth), uOpacity);
}"#;

const LINE_VS: &str = r#"#version 300 es
layout(location=0) in vec3 aPos;
layout(location=1) in vec4 aColor;
uniform mat4 uViewProj;
uniform mat4 uView;
uniform mat4 uModel;
out vec4 vColor;
out float vFogDepth;
void main(){
  vec4 world = uModel * vec4(aPos, 1.0);
  vColor = aColor;
  vFogDepth = -(uView * world).z;
  gl_Position = uViewProj * world;
}"#;

const LINE_FS: &str = r#"
in vec4 vColor;
in float vFogDepth;
out vec4 outColor;
void main(){
  outColor = vec4(finishColor(vColor.rgb, vFogDepth), vColor.a);
}"#;

struct GpuMesh {
    vao: WebGlVertexArrayObject,
    count: i32,
}

struct GpuLines {
    vao: WebGlVertexArrayObject,
    buffer: WebGlBuffer,
    count: i32,
}

struct MeshUniforms {
    view_proj: Option<WebGlUniformLocation>,
    view: Option<WebGlUniformLocation>,
    model: Option<WebGlUniformLocation>,
    normal_mat: Option<WebGlUniformLocation>,
    camera_pos: Option<WebGlUniformLocation>,
    color: Option<WebGlUniformLocation>,
    emissive: Option<WebGlUniformLocation>,
    roughness: Option<WebGlUniformLocation>,
    metalness: Option<WebGlUniformLocation>,
    opacity: Option<WebGlUniformLocation>,
    unlit: Option<WebGlUniformLocation>,
    hemi_sky: Option<WebGlUniformLocation>,
    hemi_ground: Option<WebGlUniformLocation>,
    dir_dir: Option<WebGlUniformLocation>,
    dir_color: Option<WebGlUniformLocation>,
    point_count: Option<WebGlUniformLocation>,
    point_pos: Option<WebGlUniformLocation>,
    point_color: Option<WebGlUniformLocation>,
    point_dist: Option<WebGlUniformLocation>,
    exposure: Option<WebGlUniformLocation>,
    fog_color: Option<WebGlUniformLocation>,
    fog_density: Option<WebGlUniformLocation>,
}

struct LineUniforms {
    view_proj: Option<WebGlUniformLocation>,
    view: Option<WebGlUniformLocation>,
    model: Option<WebGlUniformLocation>,
    exposure: Option<WebGlUniformLocation>,
    fog_color: Option<WebGlUniformLocation>,
    fog_density: Option<WebGlUniformLocation>,
}

/// Global lighting and atmosphere for a frame.
#[derive(Clone, Copy, Debug)]
pub struct Environment {
    /// Background in sRGB 0..1 (cleared as-is).
    pub background: [f32; 3],
    /// Fog colour in linear space (three.js mixes it after output encoding).
    pub fog_color: Vec3,
    pub fog_density: f32,
    pub exposure: f32,
    pub hemi_sky: Vec3,
    pub hemi_ground: Vec3,
    /// Direction *towards* each directional light, and its colour * intensity.
    pub dir_lights: [(Vec3, Vec3); 2],
}

pub struct Camera {
    pub world: Mat4,
    pub fov: f32,
    pub aspect: f32,
    pub near: f32,
    pub far: f32,
}

/// Static line geometry placed with a model matrix (grid helper).
pub struct StaticLines {
    pub id: usize,
    pub model: Mat4,
    pub opacity: f32,
}

pub struct Renderer {
    pub gl: Gl,
    pub canvas: HtmlCanvasElement,
    mesh_prog: WebGlProgram,
    line_prog: WebGlProgram,
    mu: MeshUniforms,
    lu: LineUniforms,
    meshes: Vec<GpuMesh>,
    cache: HashMap<String, MeshId>,
    static_lines: Vec<GpuLines>,
    dynamic: GpuLines,
    dynamic_data: Vec<f32>,
}

fn compile(gl: &Gl, kind: u32, src: &str) -> Result<WebGlShader, String> {
    let s = gl.create_shader(kind).ok_or("create_shader failed")?;
    gl.shader_source(&s, src);
    gl.compile_shader(&s);
    if gl.get_shader_parameter(&s, Gl::COMPILE_STATUS).as_bool().unwrap_or(false) {
        Ok(s)
    } else {
        Err(gl.get_shader_info_log(&s).unwrap_or_default())
    }
}

fn link(gl: &Gl, vs: &str, fs: &str) -> Result<WebGlProgram, String> {
    let fs_full = format!("#version 300 es\nprecision highp float;\n{COMMON_FS}\n{fs}");
    let v = compile(gl, Gl::VERTEX_SHADER, vs)?;
    let f = compile(gl, Gl::FRAGMENT_SHADER, &fs_full)?;
    let p = gl.create_program().ok_or("create_program failed")?;
    gl.attach_shader(&p, &v);
    gl.attach_shader(&p, &f);
    gl.link_program(&p);
    if gl.get_program_parameter(&p, Gl::LINK_STATUS).as_bool().unwrap_or(false) {
        Ok(p)
    } else {
        Err(gl.get_program_info_log(&p).unwrap_or_default())
    }
}

fn f32_view(data: &[f32]) -> js_sys::Float32Array {
    let arr = js_sys::Float32Array::new_with_length(data.len() as u32);
    arr.copy_from(data);
    arr
}

impl Renderer {
    pub fn new(canvas: HtmlCanvasElement, antialias: bool) -> Result<Renderer, JsValue> {
        let opts = js_sys::Object::new();
        js_sys::Reflect::set(&opts, &"antialias".into(), &antialias.into())?;
        js_sys::Reflect::set(&opts, &"alpha".into(), &false.into())?;
        js_sys::Reflect::set(&opts, &"powerPreference".into(), &"high-performance".into())?;
        let gl: Gl = canvas
            .get_context_with_context_options("webgl2", &opts)?
            .ok_or_else(|| JsValue::from_str("WebGL2 is not available"))?
            .dyn_into()?;
        let mesh_prog = link(&gl, MESH_VS, MESH_FS).map_err(|e| JsValue::from_str(&e))?;
        let line_prog = link(&gl, LINE_VS, LINE_FS).map_err(|e| JsValue::from_str(&e))?;
        let u = |name: &str| gl.get_uniform_location(&mesh_prog, name);
        let mu = MeshUniforms {
            view_proj: u("uViewProj"),
            view: u("uView"),
            model: u("uModel"),
            normal_mat: u("uNormalMat"),
            camera_pos: u("uCameraPos"),
            color: u("uColor"),
            emissive: u("uEmissive"),
            roughness: u("uRoughness"),
            metalness: u("uMetalness"),
            opacity: u("uOpacity"),
            unlit: u("uUnlit"),
            hemi_sky: u("uHemiSky"),
            hemi_ground: u("uHemiGround"),
            dir_dir: u("uDirDir"),
            dir_color: u("uDirColor"),
            point_count: u("uPointCount"),
            point_pos: u("uPointPos"),
            point_color: u("uPointColor"),
            point_dist: u("uPointDist"),
            exposure: u("uExposure"),
            fog_color: u("uFogColor"),
            fog_density: u("uFogDensity"),
        };
        let l = |name: &str| gl.get_uniform_location(&line_prog, name);
        let lu = LineUniforms {
            view_proj: l("uViewProj"),
            view: l("uView"),
            model: l("uModel"),
            exposure: l("uExposure"),
            fog_color: l("uFogColor"),
            fog_density: l("uFogDensity"),
        };
        let dynamic = Renderer::make_lines(&gl, &[], Gl::DYNAMIC_DRAW)?;
        gl.enable(Gl::DEPTH_TEST);
        gl.depth_func(Gl::LEQUAL);
        Ok(Renderer {
            gl,
            canvas,
            mesh_prog,
            line_prog,
            mu,
            lu,
            meshes: Vec::new(),
            cache: HashMap::new(),
            static_lines: Vec::new(),
            dynamic,
            dynamic_data: Vec::new(),
        })
    }

    fn make_lines(gl: &Gl, data: &[f32], usage: u32) -> Result<GpuLines, JsValue> {
        let vao = gl.create_vertex_array().ok_or("vao")?;
        gl.bind_vertex_array(Some(&vao));
        let buffer = gl.create_buffer().ok_or("buffer")?;
        gl.bind_buffer(Gl::ARRAY_BUFFER, Some(&buffer));
        gl.buffer_data_with_array_buffer_view(Gl::ARRAY_BUFFER, &f32_view(data), usage);
        gl.enable_vertex_attrib_array(0);
        gl.vertex_attrib_pointer_with_i32(0, 3, Gl::FLOAT, false, 28, 0);
        gl.enable_vertex_attrib_array(1);
        gl.vertex_attrib_pointer_with_i32(1, 4, Gl::FLOAT, false, 28, 12);
        gl.bind_vertex_array(None);
        Ok(GpuLines { vao, buffer, count: (data.len() / 7) as i32 })
    }

    pub fn upload_mesh(&mut self, data: &MeshData) -> MeshId {
        let gl = &self.gl;
        let vao = gl.create_vertex_array().expect("vao");
        gl.bind_vertex_array(Some(&vao));
        let mut interleaved = Vec::with_capacity(data.positions.len() * 2);
        for i in 0..data.positions.len() / 3 {
            interleaved.extend_from_slice(&data.positions[i * 3..i * 3 + 3]);
            interleaved.extend_from_slice(&data.normals[i * 3..i * 3 + 3]);
        }
        let vbo = gl.create_buffer().expect("vbo");
        gl.bind_buffer(Gl::ARRAY_BUFFER, Some(&vbo));
        gl.buffer_data_with_array_buffer_view(Gl::ARRAY_BUFFER, &f32_view(&interleaved), Gl::STATIC_DRAW);
        gl.enable_vertex_attrib_array(0);
        gl.vertex_attrib_pointer_with_i32(0, 3, Gl::FLOAT, false, 24, 0);
        gl.enable_vertex_attrib_array(1);
        gl.vertex_attrib_pointer_with_i32(1, 3, Gl::FLOAT, false, 24, 12);
        let ibo = gl.create_buffer().expect("ibo");
        gl.bind_buffer(Gl::ELEMENT_ARRAY_BUFFER, Some(&ibo));
        let idx = js_sys::Uint32Array::new_with_length(data.indices.len() as u32);
        idx.copy_from(&data.indices);
        gl.buffer_data_with_array_buffer_view(Gl::ELEMENT_ARRAY_BUFFER, &idx, Gl::STATIC_DRAW);
        gl.bind_vertex_array(None);
        self.meshes.push(GpuMesh { vao, count: data.indices.len() as i32 });
        self.meshes.len() - 1
    }

    /// Returns a cached mesh for `key`, building and uploading it on first use.
    pub fn mesh(&mut self, key: &str, build: impl FnOnce() -> MeshData) -> MeshId {
        if let Some(id) = self.cache.get(key) {
            return *id;
        }
        let id = self.upload_mesh(&build());
        self.cache.insert(key.to_string(), id);
        id
    }

    /// Uploads static line geometry with a uniform alpha and returns its id.
    pub fn upload_lines(&mut self, data: &LineData, opacity: f32) -> usize {
        let mut v = Vec::with_capacity(data.positions.len() / 3 * 7);
        for i in 0..data.positions.len() / 3 {
            v.extend_from_slice(&data.positions[i * 3..i * 3 + 3]);
            v.extend_from_slice(&data.colors[i * 3..i * 3 + 3]);
            v.push(opacity);
        }
        let lines = Renderer::make_lines(&self.gl, &v, Gl::STATIC_DRAW).expect("lines");
        self.static_lines.push(lines);
        self.static_lines.len() - 1
    }

    /// Queues a dynamic line segment (tracers) for this frame. Colour is linear RGB.
    pub fn push_line(&mut self, a: Vec3, b: Vec3, color: Vec3, alpha: f32) {
        for p in [a, b] {
            self.dynamic_data.extend_from_slice(&[p.x, p.y, p.z, color.x, color.y, color.z, alpha]);
        }
    }

    pub fn resize(&mut self, width: u32, height: u32) {
        if self.canvas.width() != width || self.canvas.height() != height {
            self.canvas.set_width(width);
            self.canvas.set_height(height);
        }
    }

    fn set_common(&self, prog: &WebGlProgram, env: &Environment) {
        let gl = &self.gl;
        let (exp, fogc, fogd) = if std::ptr::eq(prog, &self.mesh_prog) {
            (&self.mu.exposure, &self.mu.fog_color, &self.mu.fog_density)
        } else {
            (&self.lu.exposure, &self.lu.fog_color, &self.lu.fog_density)
        };
        gl.uniform1f(exp.as_ref(), env.exposure);
        gl.uniform3f(fogc.as_ref(), env.fog_color.x, env.fog_color.y, env.fog_color.z);
        gl.uniform1f(fogd.as_ref(), env.fog_density);
    }

    pub fn render(
        &mut self,
        draws: &[DrawItem],
        lights: &[LightItem],
        static_lines: &[StaticLines],
        env: &Environment,
        cam: &Camera,
    ) {
        let gl = &self.gl;
        let (w, h) = (self.canvas.width() as i32, self.canvas.height() as i32);
        gl.viewport(0, 0, w, h);
        gl.clear_color(env.background[0], env.background[1], env.background[2], 1.0);
        gl.depth_mask(true);
        gl.clear(Gl::COLOR_BUFFER_BIT | Gl::DEPTH_BUFFER_BIT);

        let view = cam.world.rigid_inverse();
        let proj = Mat4::perspective(cam.fov, cam.aspect, cam.near, cam.far);
        let view_proj = proj * view;
        let cam_pos = cam.world.translation();

        // Pick the point lights closest to the camera.
        let mut chosen: Vec<&LightItem> = lights.iter().collect();
        chosen.sort_by(|a, b| {
            let da = a.pos.distance(cam_pos) - a.light.distance;
            let db = b.pos.distance(cam_pos) - b.light.distance;
            da.partial_cmp(&db).unwrap_or(std::cmp::Ordering::Equal)
        });
        chosen.truncate(MAX_POINT_LIGHTS);
        let mut ppos = [0.0f32; MAX_POINT_LIGHTS * 3];
        let mut pcol = [0.0f32; MAX_POINT_LIGHTS * 3];
        let mut pdist = [0.0f32; MAX_POINT_LIGHTS];
        for (i, l) in chosen.iter().enumerate() {
            ppos[i * 3..i * 3 + 3].copy_from_slice(&l.pos.to_array());
            pcol[i * 3..i * 3 + 3].copy_from_slice(&(l.light.color * l.light.intensity).to_array());
            pdist[i] = l.light.distance;
        }

        gl.use_program(Some(&self.mesh_prog));
        let mu = &self.mu;
        gl.uniform_matrix4fv_with_f32_array(mu.view_proj.as_ref(), false, &view_proj.0);
        gl.uniform_matrix4fv_with_f32_array(mu.view.as_ref(), false, &view.0);
        gl.uniform3f(mu.camera_pos.as_ref(), cam_pos.x, cam_pos.y, cam_pos.z);
        gl.uniform3f(mu.hemi_sky.as_ref(), env.hemi_sky.x, env.hemi_sky.y, env.hemi_sky.z);
        gl.uniform3f(mu.hemi_ground.as_ref(), env.hemi_ground.x, env.hemi_ground.y, env.hemi_ground.z);
        let dd: Vec<f32> = env.dir_lights.iter().flat_map(|(d, _)| d.to_array()).collect();
        let dc: Vec<f32> = env.dir_lights.iter().flat_map(|(_, c)| c.to_array()).collect();
        gl.uniform3fv_with_f32_array(mu.dir_dir.as_ref(), &dd);
        gl.uniform3fv_with_f32_array(mu.dir_color.as_ref(), &dc);
        gl.uniform1i(mu.point_count.as_ref(), chosen.len() as i32);
        gl.uniform3fv_with_f32_array(mu.point_pos.as_ref(), &ppos);
        gl.uniform3fv_with_f32_array(mu.point_color.as_ref(), &pcol);
        gl.uniform1fv_with_f32_array(mu.point_dist.as_ref(), &pdist);
        self.set_common(&self.mesh_prog, env);

        // Opaque first, then transparent back to front.
        let mut opaque: Vec<&DrawItem> = Vec::new();
        let mut transparent: Vec<(f32, &DrawItem)> = Vec::new();
        for d in draws {
            if d.mat.blend == Blend::Opaque {
                opaque.push(d);
            } else if d.mat.opacity > 0.002 {
                let z = d.model.translation().distance(cam_pos);
                transparent.push((z, d));
            }
        }
        transparent.sort_by(|a, b| b.0.partial_cmp(&a.0).unwrap_or(std::cmp::Ordering::Equal));

        gl.disable(Gl::BLEND);
        gl.enable(Gl::CULL_FACE);
        gl.depth_mask(true);
        for d in opaque {
            self.draw_mesh(d);
        }
        gl.enable(Gl::BLEND);
        for (_, d) in transparent {
            match d.mat.blend {
                Blend::Additive => gl.blend_func(Gl::SRC_ALPHA, Gl::ONE),
                _ => gl.blend_func_separate(Gl::SRC_ALPHA, Gl::ONE_MINUS_SRC_ALPHA, Gl::ONE, Gl::ONE_MINUS_SRC_ALPHA),
            }
            gl.depth_mask(d.mat.depth_write);
            self.draw_mesh(d);
        }

        // Lines: static grids, then this frame's tracers.
        gl.use_program(Some(&self.line_prog));
        gl.uniform_matrix4fv_with_f32_array(self.lu.view_proj.as_ref(), false, &view_proj.0);
        gl.uniform_matrix4fv_with_f32_array(self.lu.view.as_ref(), false, &view.0);
        self.set_common(&self.line_prog, env);
        gl.blend_func_separate(Gl::SRC_ALPHA, Gl::ONE_MINUS_SRC_ALPHA, Gl::ONE, Gl::ONE_MINUS_SRC_ALPHA);
        gl.depth_mask(false);
        for s in static_lines {
            if let Some(lines) = self.static_lines.get(s.id) {
                gl.uniform_matrix4fv_with_f32_array(self.lu.model.as_ref(), false, &s.model.0);
                gl.bind_vertex_array(Some(&lines.vao));
                gl.draw_arrays(Gl::LINES, 0, lines.count);
            }
        }
        if !self.dynamic_data.is_empty() {
            gl.uniform_matrix4fv_with_f32_array(self.lu.model.as_ref(), false, &Mat4::IDENTITY.0);
            gl.bind_vertex_array(Some(&self.dynamic.vao));
            gl.bind_buffer(Gl::ARRAY_BUFFER, Some(&self.dynamic.buffer));
            gl.buffer_data_with_array_buffer_view(Gl::ARRAY_BUFFER, &f32_view(&self.dynamic_data), Gl::DYNAMIC_DRAW);
            self.dynamic.count = (self.dynamic_data.len() / 7) as i32;
            gl.draw_arrays(Gl::LINES, 0, self.dynamic.count);
            self.dynamic_data.clear();
        }
        gl.bind_vertex_array(None);
        gl.depth_mask(true);
        gl.disable(Gl::BLEND);
    }

    fn draw_mesh(&self, d: &DrawItem) {
        let gl = &self.gl;
        let Some(mesh) = self.meshes.get(d.mesh) else { return };
        let mu = &self.mu;
        if d.mat.double_sided {
            gl.disable(Gl::CULL_FACE);
        } else {
            gl.enable(Gl::CULL_FACE);
        }
        gl.uniform_matrix4fv_with_f32_array(mu.model.as_ref(), false, &d.model.0);
        gl.uniform_matrix3fv_with_f32_array(mu.normal_mat.as_ref(), false, &d.model.normal_matrix());
        let m = &d.mat;
        gl.uniform3f(mu.color.as_ref(), m.color.x, m.color.y, m.color.z);
        gl.uniform3f(mu.emissive.as_ref(), m.emissive.x, m.emissive.y, m.emissive.z);
        gl.uniform1f(mu.roughness.as_ref(), m.roughness);
        gl.uniform1f(mu.metalness.as_ref(), m.metalness);
        gl.uniform1f(mu.opacity.as_ref(), if m.blend == Blend::Opaque { 1.0 } else { m.opacity });
        gl.uniform1i(mu.unlit.as_ref(), (m.shading == Shading::Basic) as i32);
        gl.bind_vertex_array(Some(&mesh.vao));
        gl.draw_elements_with_i32(Gl::TRIANGLES, mesh.count, Gl::UNSIGNED_INT, 0);
    }
}
