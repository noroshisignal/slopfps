//! Minimal transform hierarchy: nodes with optional mesh, material and point light.

use crate::math::{hex_linear, EulerOrder, Mat4, Quat, Vec3};

pub type MeshId = usize;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub struct NodeId(pub usize);

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Shading {
    /// Physically based lit surface (three.js `MeshStandardMaterial`).
    Standard,
    /// Unlit flat colour (three.js `MeshBasicMaterial`).
    Basic,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Blend {
    Opaque,
    Normal,
    Additive,
}

#[derive(Clone, Copy, Debug)]
pub struct Material {
    /// Linear RGB base colour.
    pub color: Vec3,
    /// Linear RGB emissive radiance (already multiplied by intensity).
    pub emissive: Vec3,
    pub roughness: f32,
    pub metalness: f32,
    pub opacity: f32,
    pub shading: Shading,
    pub blend: Blend,
    pub double_sided: bool,
    pub depth_write: bool,
}

impl Material {
    /// three.js `MeshStandardMaterial({color, emissive, emissiveIntensity: emissive ? 1.6 : 0, roughness, metalness})`.
    pub fn standard(color: u32, emissive: u32, roughness: f32, metalness: f32) -> Material {
        let ei = if emissive != 0 { 1.6 } else { 0.0 };
        Material::standard_ei(color, emissive, ei, roughness, metalness)
    }

    pub fn standard_ei(color: u32, emissive: u32, intensity: f32, roughness: f32, metalness: f32) -> Material {
        Material {
            color: hex_linear(color),
            emissive: hex_linear(emissive) * intensity,
            roughness,
            metalness,
            opacity: 1.0,
            shading: Shading::Standard,
            blend: Blend::Opaque,
            double_sided: false,
            depth_write: true,
        }
    }

    pub fn basic(color: u32) -> Material {
        Material {
            color: hex_linear(color),
            emissive: Vec3::ZERO,
            roughness: 1.0,
            metalness: 0.0,
            opacity: 1.0,
            shading: Shading::Basic,
            blend: Blend::Opaque,
            double_sided: false,
            depth_write: true,
        }
    }

    pub fn transparent(mut self, opacity: f32) -> Material {
        self.opacity = opacity;
        self.blend = Blend::Normal;
        self
    }

    pub fn additive(mut self, opacity: f32) -> Material {
        self.opacity = opacity;
        self.blend = Blend::Additive;
        self.depth_write = false;
        self
    }

    pub fn double_sided(mut self) -> Material {
        self.double_sided = true;
        self
    }

    pub fn no_depth_write(mut self) -> Material {
        self.depth_write = false;
        self
    }

    pub fn set_color(&mut self, hex: u32) {
        self.color = hex_linear(hex);
    }
}

#[derive(Clone, Copy, Debug)]
pub struct PointLight {
    pub color: Vec3,
    pub intensity: f32,
    pub distance: f32,
}

impl PointLight {
    pub fn new(color: u32, intensity: f32, distance: f32) -> PointLight {
        PointLight { color: hex_linear(color), intensity, distance }
    }
}

#[derive(Clone, Debug)]
pub struct Node {
    pub parent: Option<NodeId>,
    pub children: Vec<NodeId>,
    pub pos: Vec3,
    pub rot: Quat,
    pub scale: Vec3,
    pub visible: bool,
    pub mesh: Option<MeshId>,
    pub mat: Material,
    pub light: Option<PointLight>,
    pub world: Mat4,
}

pub struct DrawItem {
    pub mesh: MeshId,
    pub model: Mat4,
    pub mat: Material,
}

pub struct LightItem {
    pub pos: Vec3,
    pub light: PointLight,
}

#[derive(Default)]
pub struct Scene {
    nodes: Vec<Option<Node>>,
    free: Vec<usize>,
    roots: Vec<NodeId>,
}

impl Scene {
    pub fn new() -> Scene {
        Scene::default()
    }

    fn insert(&mut self, parent: Option<NodeId>, node: Node) -> NodeId {
        let id = if let Some(i) = self.free.pop() {
            self.nodes[i] = Some(node);
            NodeId(i)
        } else {
            self.nodes.push(Some(node));
            NodeId(self.nodes.len() - 1)
        };
        match parent {
            Some(p) => {
                if let Some(pn) = self.get_mut(p) {
                    pn.children.push(id);
                } else {
                    self.roots.push(id);
                }
            }
            None => self.roots.push(id),
        }
        id
    }

    fn blank(parent: Option<NodeId>) -> Node {
        Node {
            parent,
            children: Vec::new(),
            pos: Vec3::ZERO,
            rot: Quat::IDENTITY,
            scale: Vec3::ONE,
            visible: true,
            mesh: None,
            mat: Material::basic(0xffffff),
            light: None,
            world: Mat4::IDENTITY,
        }
    }

    pub fn group(&mut self, parent: Option<NodeId>) -> NodeId {
        self.insert(parent, Scene::blank(parent))
    }

    pub fn mesh(&mut self, parent: Option<NodeId>, mesh: MeshId, mat: Material) -> NodeId {
        let mut n = Scene::blank(parent);
        n.mesh = Some(mesh);
        n.mat = mat;
        self.insert(parent, n)
    }

    pub fn light(&mut self, parent: Option<NodeId>, light: PointLight) -> NodeId {
        let mut n = Scene::blank(parent);
        n.light = Some(light);
        self.insert(parent, n)
    }

    pub fn get(&self, id: NodeId) -> Option<&Node> {
        self.nodes.get(id.0).and_then(|n| n.as_ref())
    }

    pub fn get_mut(&mut self, id: NodeId) -> Option<&mut Node> {
        self.nodes.get_mut(id.0).and_then(|n| n.as_mut())
    }

    pub fn n(&mut self, id: NodeId) -> &mut Node {
        self.get_mut(id).expect("live scene node")
    }

    pub fn set_pos(&mut self, id: NodeId, p: Vec3) -> &mut Scene {
        self.n(id).pos = p;
        self
    }

    pub fn set_rot(&mut self, id: NodeId, x: f32, y: f32, z: f32) -> &mut Scene {
        self.n(id).rot = Quat::from_euler(x, y, z, EulerOrder::Xyz);
        self
    }

    pub fn set_scale(&mut self, id: NodeId, s: Vec3) -> &mut Scene {
        self.n(id).scale = s;
        self
    }

    pub fn set_visible(&mut self, id: NodeId, v: bool) {
        if let Some(n) = self.get_mut(id) {
            n.visible = v;
        }
    }

    pub fn visible(&self, id: NodeId) -> bool {
        self.get(id).is_some_and(|n| n.visible)
    }

    /// Removes a node and its whole subtree.
    pub fn remove(&mut self, id: NodeId) {
        let Some(node) = self.nodes.get_mut(id.0).and_then(|n| n.take()) else { return };
        match node.parent.and_then(|p| self.get_mut(p)) {
            Some(parent) => parent.children.retain(|c| *c != id),
            None => self.roots.retain(|c| *c != id),
        }
        self.free.push(id.0);
        let mut stack = node.children;
        while let Some(c) = stack.pop() {
            if let Some(n) = self.nodes.get_mut(c.0).and_then(|n| n.take()) {
                stack.extend(n.children);
                self.free.push(c.0);
            }
        }
    }

    pub fn world(&self, id: NodeId) -> Mat4 {
        self.get(id).map(|n| n.world).unwrap_or_default()
    }

    /// Converts a point in `id`'s local space to world space using the last computed matrices.
    pub fn local_to_world(&self, id: NodeId, p: Vec3) -> Vec3 {
        self.world(id).transform_point(p)
    }

    /// Recomputes world matrices and returns visible draw items and point lights.
    pub fn update(&mut self, draws: &mut Vec<DrawItem>, lights: &mut Vec<LightItem>) {
        draws.clear();
        lights.clear();
        let mut stack: Vec<(NodeId, Mat4, bool)> = self.roots.iter().rev().map(|r| (*r, Mat4::IDENTITY, true)).collect();
        while let Some((id, parent_world, parent_visible)) = stack.pop() {
            let Some(node) = self.nodes.get_mut(id.0).and_then(|n| n.as_mut()) else { continue };
            node.world = parent_world * Mat4::compose(node.pos, node.rot, node.scale);
            let visible = parent_visible && node.visible;
            if visible {
                if let Some(mesh) = node.mesh {
                    draws.push(DrawItem { mesh, model: node.world, mat: node.mat });
                }
                if let Some(light) = node.light {
                    if light.intensity > 0.0 {
                        lights.push(LightItem { pos: node.world.translation(), light });
                    }
                }
            }
            let world = node.world;
            for c in node.children.iter().rev() {
                stack.push((*c, world, visible));
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::math::v3;

    #[test]
    fn child_inherits_parent_transform_and_visibility() {
        let mut s = Scene::new();
        let g = s.group(None);
        s.set_pos(g, v3(1.0, 0.0, 0.0));
        let m = s.mesh(Some(g), 0, Material::basic(0xffffff));
        s.set_pos(m, v3(0.0, 2.0, 0.0));
        let (mut d, mut l) = (Vec::new(), Vec::new());
        s.update(&mut d, &mut l);
        assert_eq!(d.len(), 1);
        assert!(s.local_to_world(m, Vec3::ZERO).distance(v3(1.0, 2.0, 0.0)) < 1e-6);
        s.set_visible(g, false);
        s.update(&mut d, &mut l);
        assert!(d.is_empty());
    }

    #[test]
    fn removing_a_group_frees_its_subtree() {
        let mut s = Scene::new();
        let g = s.group(None);
        let a = s.mesh(Some(g), 0, Material::basic(0));
        s.remove(g);
        assert!(s.get(a).is_none());
        let (mut d, mut l) = (Vec::new(), Vec::new());
        s.update(&mut d, &mut l);
        assert!(d.is_empty());
    }
}
