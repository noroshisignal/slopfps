//! CPU-side geometry generators mirroring the three.js primitives the game uses.

use crate::math::{v3, Vec3, PI};

/// Indexed triangle mesh with per-vertex normals.
#[derive(Clone, Debug, Default)]
pub struct MeshData {
    pub positions: Vec<f32>,
    pub normals: Vec<f32>,
    pub indices: Vec<u32>,
}

impl MeshData {
    fn push(&mut self, p: Vec3, n: Vec3) -> u32 {
        let i = (self.positions.len() / 3) as u32;
        self.positions.extend_from_slice(&[p.x, p.y, p.z]);
        self.normals.extend_from_slice(&[n.x, n.y, n.z]);
        i
    }
    fn tri(&mut self, a: u32, b: u32, c: u32) {
        self.indices.extend_from_slice(&[a, b, c]);
    }
}

/// Line-list geometry with per-vertex colours.
#[derive(Clone, Debug, Default)]
pub struct LineData {
    pub positions: Vec<f32>,
    pub colors: Vec<f32>,
}

pub fn box_mesh(w: f32, h: f32, d: f32) -> MeshData {
    let mut m = MeshData::default();
    let (hx, hy, hz) = (w / 2.0, h / 2.0, d / 2.0);
    // (normal, u axis, v axis)
    let faces = [
        (v3(1.0, 0.0, 0.0), v3(0.0, 0.0, -1.0), v3(0.0, 1.0, 0.0)),
        (v3(-1.0, 0.0, 0.0), v3(0.0, 0.0, 1.0), v3(0.0, 1.0, 0.0)),
        (v3(0.0, 1.0, 0.0), v3(1.0, 0.0, 0.0), v3(0.0, 0.0, -1.0)),
        (v3(0.0, -1.0, 0.0), v3(1.0, 0.0, 0.0), v3(0.0, 0.0, 1.0)),
        (v3(0.0, 0.0, 1.0), v3(1.0, 0.0, 0.0), v3(0.0, 1.0, 0.0)),
        (v3(0.0, 0.0, -1.0), v3(-1.0, 0.0, 0.0), v3(0.0, 1.0, 0.0)),
    ];
    let half = v3(hx, hy, hz);
    for (n, u, v) in faces {
        let c = n.mul_elem(half);
        let ue = u.mul_elem(half);
        let ve = v.mul_elem(half);
        let a = m.push(c - ue - ve, n);
        let b = m.push(c + ue - ve, n);
        let cc = m.push(c + ue + ve, n);
        let d = m.push(c - ue + ve, n);
        m.tri(a, b, cc);
        m.tri(a, cc, d);
    }
    m
}

/// XY plane facing +Z (three.js `PlaneGeometry`).
pub fn plane_mesh(w: f32, h: f32) -> MeshData {
    let mut m = MeshData::default();
    let n = v3(0.0, 0.0, 1.0);
    let a = m.push(v3(-w / 2.0, -h / 2.0, 0.0), n);
    let b = m.push(v3(w / 2.0, -h / 2.0, 0.0), n);
    let c = m.push(v3(w / 2.0, h / 2.0, 0.0), n);
    let d = m.push(v3(-w / 2.0, h / 2.0, 0.0), n);
    m.tri(a, b, c);
    m.tri(a, c, d);
    m
}

/// Y-axis cylinder centred on the origin (three.js `CylinderGeometry`).
pub fn cylinder_mesh(radius_top: f32, radius_bottom: f32, height: f32, radial: u32, open_ended: bool) -> MeshData {
    let mut m = MeshData::default();
    let radial = radial.max(3);
    let half = height / 2.0;
    let slope = (radius_bottom - radius_top) / height;
    let mut rows: [Vec<u32>; 2] = [Vec::new(), Vec::new()];
    for (row, (y, r)) in [(half, radius_top), (-half, radius_bottom)].into_iter().enumerate() {
        for x in 0..=radial {
            let theta = x as f32 / radial as f32 * PI * 2.0;
            let (s, c) = theta.sin_cos();
            let n = v3(s, slope, c).normalize();
            rows[row].push(m.push(v3(r * s, y, r * c), n));
        }
    }
    for x in 0..radial as usize {
        let a = rows[0][x];
        let b = rows[1][x];
        let c = rows[1][x + 1];
        let d = rows[0][x + 1];
        m.tri(a, b, d);
        m.tri(b, c, d);
    }
    if !open_ended {
        for (top, r) in [(true, radius_top), (false, radius_bottom)] {
            if r <= 0.0 {
                continue;
            }
            let sign = if top { 1.0 } else { -1.0 };
            let n = v3(0.0, sign, 0.0);
            let center = m.push(v3(0.0, half * sign, 0.0), n);
            let start = (m.positions.len() / 3) as u32;
            for x in 0..=radial {
                let theta = x as f32 / radial as f32 * PI * 2.0;
                m.push(v3(r * theta.sin(), half * sign, r * theta.cos()), n);
            }
            for x in 0..radial {
                if top {
                    m.tri(start + x, start + x + 1, center);
                } else {
                    m.tri(start + x + 1, start + x, center);
                }
            }
        }
    }
    m
}

pub fn cone_mesh(radius: f32, height: f32, radial: u32) -> MeshData {
    cylinder_mesh(0.0, radius, height, radial, false)
}

pub fn sphere_mesh(radius: f32, width_seg: u32, height_seg: u32) -> MeshData {
    let mut m = MeshData::default();
    let (ws, hs) = (width_seg.max(3), height_seg.max(2));
    let mut grid = Vec::new();
    for iy in 0..=hs {
        let v = iy as f32 / hs as f32;
        let mut row = Vec::new();
        for ix in 0..=ws {
            let u = ix as f32 / ws as f32;
            let p = v3(
                -radius * (u * PI * 2.0).cos() * (v * PI).sin(),
                radius * (v * PI).cos(),
                radius * (u * PI * 2.0).sin() * (v * PI).sin(),
            );
            row.push(m.push(p, p.normalize()));
        }
        grid.push(row);
    }
    for iy in 0..hs as usize {
        for ix in 0..ws as usize {
            let a = grid[iy][ix + 1];
            let b = grid[iy][ix];
            let c = grid[iy + 1][ix];
            let d = grid[iy + 1][ix + 1];
            if iy != 0 {
                m.tri(a, b, d);
            }
            if iy != hs as usize - 1 {
                m.tri(b, c, d);
            }
        }
    }
    m
}

/// Capsule along Y: a cylinder of `length` with hemispherical caps of `radius`.
pub fn capsule_mesh(radius: f32, length: f32, cap_seg: u32, radial: u32) -> MeshData {
    let mut m = MeshData::default();
    let cap_seg = cap_seg.max(1);
    let radial = radial.max(3);
    // Profile from the top pole to the bottom pole: (radial distance, y, normal xz-scale, normal y)
    let mut profile: Vec<(f32, f32, f32, f32)> = Vec::new();
    for i in 0..=cap_seg {
        let a = PI / 2.0 * i as f32 / cap_seg as f32;
        profile.push((radius * a.sin(), length / 2.0 + radius * a.cos(), a.sin(), a.cos()));
    }
    for i in 0..=cap_seg {
        let a = PI / 2.0 + PI / 2.0 * i as f32 / cap_seg as f32;
        profile.push((radius * a.sin(), -length / 2.0 + radius * a.cos(), a.sin(), a.cos()));
    }
    let mut rings = Vec::new();
    for &(r, y, nr, ny) in &profile {
        let mut ring = Vec::new();
        for j in 0..=radial {
            let t = j as f32 / radial as f32 * PI * 2.0;
            let (s, c) = t.sin_cos();
            ring.push(m.push(v3(r * s, y, r * c), v3(nr * s, ny, nr * c).normalize()));
        }
        rings.push(ring);
    }
    for i in 0..rings.len() - 1 {
        for j in 0..radial as usize {
            let a = rings[i][j];
            let b = rings[i + 1][j];
            let c = rings[i + 1][j + 1];
            let d = rings[i][j + 1];
            m.tri(a, b, d);
            m.tri(b, c, d);
        }
    }
    m
}

/// Torus in the XY plane around the Z axis (three.js `TorusGeometry`).
pub fn torus_mesh(radius: f32, tube: f32, radial_seg: u32, tubular_seg: u32) -> MeshData {
    let mut m = MeshData::default();
    let (rs, ts) = (radial_seg.max(3), tubular_seg.max(3));
    let mut grid = Vec::new();
    for j in 0..=rs {
        let mut row = Vec::new();
        for i in 0..=ts {
            let u = i as f32 / ts as f32 * PI * 2.0;
            let v = j as f32 / rs as f32 * PI * 2.0;
            let p = v3((radius + tube * v.cos()) * u.cos(), (radius + tube * v.cos()) * u.sin(), tube * v.sin());
            let center = v3(radius * u.cos(), radius * u.sin(), 0.0);
            row.push(m.push(p, (p - center).normalize()));
        }
        grid.push(row);
    }
    for j in 1..=rs as usize {
        for i in 1..=ts as usize {
            let a = grid[j][i - 1];
            let b = grid[j - 1][i - 1];
            let c = grid[j - 1][i];
            let d = grid[j][i];
            m.tri(a, b, d);
            m.tri(b, c, d);
        }
    }
    m
}

fn polyhedron(verts: &[Vec3], faces: &[[usize; 3]], radius: f32, detail: u32) -> MeshData {
    let mut tris: Vec<[Vec3; 3]> = Vec::new();
    let cols = detail + 1;
    for f in faces {
        let (a, b, c) = (verts[f[0]], verts[f[1]], verts[f[2]]);
        // Subdivide like three.js PolyhedronGeometry.
        let mut grid: Vec<Vec<Vec3>> = Vec::new();
        for i in 0..=cols {
            let aj = a.lerp(c, i as f32 / cols as f32);
            let bj = b.lerp(c, i as f32 / cols as f32);
            let rows = cols - i;
            let mut row = Vec::new();
            for j in 0..=rows {
                if j == 0 && i == cols {
                    row.push(aj);
                } else {
                    row.push(aj.lerp(bj, j as f32 / rows.max(1) as f32));
                }
            }
            grid.push(row);
        }
        for i in 0..cols as usize {
            for j in 0..(2 * (cols as usize - i) - 1) {
                let k = j / 2;
                if j % 2 == 0 {
                    tris.push([grid[i][k + 1], grid[i + 1][k], grid[i][k]]);
                } else {
                    tris.push([grid[i][k + 1], grid[i + 1][k + 1], grid[i + 1][k]]);
                }
            }
        }
    }
    let mut m = MeshData::default();
    for t in tris {
        let p: Vec<Vec3> = t.iter().map(|v| v.normalize() * radius).collect();
        let flat = (p[1] - p[0]).cross(p[2] - p[0]).normalize();
        let idx: Vec<u32> = p.iter().map(|&q| m.push(q, if detail == 0 { flat } else { q.normalize() })).collect();
        m.tri(idx[0], idx[1], idx[2]);
    }
    m
}

pub fn octahedron_mesh(radius: f32, detail: u32) -> MeshData {
    let v = [
        v3(1.0, 0.0, 0.0),
        v3(-1.0, 0.0, 0.0),
        v3(0.0, 1.0, 0.0),
        v3(0.0, -1.0, 0.0),
        v3(0.0, 0.0, 1.0),
        v3(0.0, 0.0, -1.0),
    ];
    let f = [[0, 2, 4], [0, 4, 3], [0, 3, 5], [0, 5, 2], [1, 2, 5], [1, 5, 3], [1, 3, 4], [1, 4, 2]];
    polyhedron(&v, &f, radius, detail)
}

pub fn icosahedron_mesh(radius: f32, detail: u32) -> MeshData {
    let t = (1.0 + 5.0_f32.sqrt()) / 2.0;
    let v = [
        v3(-1.0, t, 0.0),
        v3(1.0, t, 0.0),
        v3(-1.0, -t, 0.0),
        v3(1.0, -t, 0.0),
        v3(0.0, -1.0, t),
        v3(0.0, 1.0, t),
        v3(0.0, -1.0, -t),
        v3(0.0, 1.0, -t),
        v3(t, 0.0, -1.0),
        v3(t, 0.0, 1.0),
        v3(-t, 0.0, -1.0),
        v3(-t, 0.0, 1.0),
    ];
    let f = [
        [0, 11, 5],
        [0, 5, 1],
        [0, 1, 7],
        [0, 7, 10],
        [0, 10, 11],
        [1, 5, 9],
        [5, 11, 4],
        [11, 10, 2],
        [10, 7, 6],
        [7, 1, 8],
        [3, 9, 4],
        [3, 4, 2],
        [3, 2, 6],
        [3, 6, 8],
        [3, 8, 9],
        [4, 9, 5],
        [2, 4, 11],
        [6, 2, 10],
        [8, 6, 7],
        [9, 8, 1],
    ];
    polyhedron(&v, &f, radius, detail)
}

/// three.js `GridHelper`: an XZ grid whose centre lines use `center` and the rest `other`.
pub fn grid_lines(size: f32, divisions: u32, center: Vec3, other: Vec3) -> LineData {
    let mut l = LineData::default();
    let step = size / divisions as f32;
    let half = size / 2.0;
    let center_index = divisions / 2;
    for i in 0..=divisions {
        let k = -half + i as f32 * step;
        let c = if i == center_index { center } else { other };
        for p in [v3(-half, 0.0, k), v3(half, 0.0, k), v3(k, 0.0, -half), v3(k, 0.0, half)] {
            l.positions.extend_from_slice(&[p.x, p.y, p.z]);
            l.colors.extend_from_slice(&[c.x, c.y, c.z]);
        }
    }
    l
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn primitives_are_well_formed() {
        for m in [
            box_mesh(1.0, 2.0, 3.0),
            plane_mesh(2.0, 2.0),
            cylinder_mesh(0.2, 0.4, 2.0, 8, false),
            cone_mesh(0.5, 1.0, 6),
            sphere_mesh(1.0, 12, 10),
            capsule_mesh(0.3, 0.6, 4, 8),
            torus_mesh(1.0, 0.1, 6, 24),
            octahedron_mesh(0.5, 1),
            icosahedron_mesh(1.0, 1),
        ] {
            let count = (m.positions.len() / 3) as u32;
            assert!(count > 0);
            assert_eq!(m.positions.len(), m.normals.len());
            assert_eq!(m.indices.len() % 3, 0);
            assert!(m.indices.iter().all(|&i| i < count));
        }
    }

    #[test]
    fn box_normals_point_outward() {
        let m = box_mesh(2.0, 2.0, 2.0);
        for i in 0..m.positions.len() / 3 {
            let p = v3(m.positions[i * 3], m.positions[i * 3 + 1], m.positions[i * 3 + 2]);
            let n = v3(m.normals[i * 3], m.normals[i * 3 + 1], m.normals[i * 3 + 2]);
            assert!(p.dot(n) > 0.0);
        }
    }
}
