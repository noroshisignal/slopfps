//! Small linear-algebra kit: vectors, quaternions and column-major 4x4 matrices.

use std::ops::{Add, AddAssign, Mul, MulAssign, Neg, Sub};

pub const PI: f32 = std::f32::consts::PI;

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Vec3 {
    pub x: f32,
    pub y: f32,
    pub z: f32,
}

pub const fn v3(x: f32, y: f32, z: f32) -> Vec3 {
    Vec3 { x, y, z }
}

impl Vec3 {
    pub const ZERO: Vec3 = v3(0.0, 0.0, 0.0);
    pub const ONE: Vec3 = v3(1.0, 1.0, 1.0);

    pub fn splat(v: f32) -> Vec3 {
        v3(v, v, v)
    }
    pub fn dot(self, o: Vec3) -> f32 {
        self.x * o.x + self.y * o.y + self.z * o.z
    }
    pub fn cross(self, o: Vec3) -> Vec3 {
        v3(self.y * o.z - self.z * o.y, self.z * o.x - self.x * o.z, self.x * o.y - self.y * o.x)
    }
    pub fn length(self) -> f32 {
        self.dot(self).sqrt()
    }
    pub fn length_sq(self) -> f32 {
        self.dot(self)
    }
    pub fn normalize(self) -> Vec3 {
        let l = self.length();
        if l > 1e-8 { self * (1.0 / l) } else { Vec3::ZERO }
    }
    pub fn distance(self, o: Vec3) -> f32 {
        (self - o).length()
    }
    pub fn lerp(self, o: Vec3, t: f32) -> Vec3 {
        self + (o - self) * t
    }
    pub fn to_array(self) -> [f32; 3] {
        [self.x, self.y, self.z]
    }
    pub fn mul_elem(self, o: Vec3) -> Vec3 {
        v3(self.x * o.x, self.y * o.y, self.z * o.z)
    }
}

impl Add for Vec3 {
    type Output = Vec3;
    fn add(self, o: Vec3) -> Vec3 {
        v3(self.x + o.x, self.y + o.y, self.z + o.z)
    }
}
impl AddAssign for Vec3 {
    fn add_assign(&mut self, o: Vec3) {
        *self = *self + o;
    }
}
impl Sub for Vec3 {
    type Output = Vec3;
    fn sub(self, o: Vec3) -> Vec3 {
        v3(self.x - o.x, self.y - o.y, self.z - o.z)
    }
}
impl Mul<f32> for Vec3 {
    type Output = Vec3;
    fn mul(self, s: f32) -> Vec3 {
        v3(self.x * s, self.y * s, self.z * s)
    }
}
impl MulAssign<f32> for Vec3 {
    fn mul_assign(&mut self, s: f32) {
        *self = *self * s;
    }
}
impl Neg for Vec3 {
    type Output = Vec3;
    fn neg(self) -> Vec3 {
        v3(-self.x, -self.y, -self.z)
    }
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Quat {
    pub x: f32,
    pub y: f32,
    pub z: f32,
    pub w: f32,
}

impl Default for Quat {
    fn default() -> Self {
        Quat::IDENTITY
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum EulerOrder {
    Xyz,
    Yxz,
}

impl Quat {
    pub const IDENTITY: Quat = Quat { x: 0.0, y: 0.0, z: 0.0, w: 1.0 };

    /// Matches three.js `Quaternion.setFromEuler` for the supported orders.
    pub fn from_euler(x: f32, y: f32, z: f32, order: EulerOrder) -> Quat {
        let (c1, s1) = ((x / 2.0).cos(), (x / 2.0).sin());
        let (c2, s2) = ((y / 2.0).cos(), (y / 2.0).sin());
        let (c3, s3) = ((z / 2.0).cos(), (z / 2.0).sin());
        match order {
            EulerOrder::Xyz => Quat {
                x: s1 * c2 * c3 + c1 * s2 * s3,
                y: c1 * s2 * c3 - s1 * c2 * s3,
                z: c1 * c2 * s3 + s1 * s2 * c3,
                w: c1 * c2 * c3 - s1 * s2 * s3,
            },
            EulerOrder::Yxz => Quat {
                x: s1 * c2 * c3 + c1 * s2 * s3,
                y: c1 * s2 * c3 - s1 * c2 * s3,
                z: c1 * c2 * s3 - s1 * s2 * c3,
                w: c1 * c2 * c3 + s1 * s2 * s3,
            },
        }
    }

    pub fn euler(x: f32, y: f32, z: f32) -> Quat {
        Quat::from_euler(x, y, z, EulerOrder::Xyz)
    }

    /// Rotation that maps unit vector `from` onto unit vector `to`.
    pub fn from_unit_vectors(from: Vec3, to: Vec3) -> Quat {
        let mut r = from.dot(to) + 1.0;
        let (x, y, z);
        if r < 1e-6 {
            r = 0.0;
            if from.x.abs() > from.z.abs() {
                x = -from.y;
                y = from.x;
                z = 0.0;
            } else {
                x = 0.0;
                y = -from.z;
                z = from.y;
            }
        } else {
            let c = from.cross(to);
            x = c.x;
            y = c.y;
            z = c.z;
        }
        Quat { x, y, z, w: r }.normalize()
    }

    pub fn normalize(self) -> Quat {
        let l = (self.x * self.x + self.y * self.y + self.z * self.z + self.w * self.w).sqrt();
        if l < 1e-8 {
            return Quat::IDENTITY;
        }
        Quat { x: self.x / l, y: self.y / l, z: self.z / l, w: self.w / l }
    }

    pub fn rotate(self, v: Vec3) -> Vec3 {
        let q = v3(self.x, self.y, self.z);
        let t = q.cross(v) * 2.0;
        v + t * self.w + q.cross(t)
    }
}

impl Mul for Quat {
    type Output = Quat;
    fn mul(self, b: Quat) -> Quat {
        let a = self;
        Quat {
            x: a.x * b.w + a.w * b.x + a.y * b.z - a.z * b.y,
            y: a.y * b.w + a.w * b.y + a.z * b.x - a.x * b.z,
            z: a.z * b.w + a.w * b.z + a.x * b.y - a.y * b.x,
            w: a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z,
        }
    }
}

/// Column-major 4x4 matrix (WebGL layout).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Mat4(pub [f32; 16]);

impl Default for Mat4 {
    fn default() -> Self {
        Mat4::IDENTITY
    }
}

impl Mat4 {
    pub const IDENTITY: Mat4 = Mat4([1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0]);

    pub fn compose(pos: Vec3, q: Quat, s: Vec3) -> Mat4 {
        let (x2, y2, z2) = (q.x + q.x, q.y + q.y, q.z + q.z);
        let (xx, xy, xz) = (q.x * x2, q.x * y2, q.x * z2);
        let (yy, yz, zz) = (q.y * y2, q.y * z2, q.z * z2);
        let (wx, wy, wz) = (q.w * x2, q.w * y2, q.w * z2);
        Mat4([
            (1.0 - (yy + zz)) * s.x,
            (xy + wz) * s.x,
            (xz - wy) * s.x,
            0.0,
            (xy - wz) * s.y,
            (1.0 - (xx + zz)) * s.y,
            (yz + wx) * s.y,
            0.0,
            (xz + wy) * s.z,
            (yz - wx) * s.z,
            (1.0 - (xx + yy)) * s.z,
            0.0,
            pos.x,
            pos.y,
            pos.z,
            1.0,
        ])
    }

    pub fn perspective(fov_y_deg: f32, aspect: f32, near: f32, far: f32) -> Mat4 {
        let f = 1.0 / (fov_y_deg.to_radians() / 2.0).tan();
        let nf = 1.0 / (near - far);
        Mat4([
            f / aspect,
            0.0,
            0.0,
            0.0,
            0.0,
            f,
            0.0,
            0.0,
            0.0,
            0.0,
            (far + near) * nf,
            -1.0,
            0.0,
            0.0,
            2.0 * far * near * nf,
            0.0,
        ])
    }

    pub fn transform_point(&self, p: Vec3) -> Vec3 {
        let m = &self.0;
        v3(
            m[0] * p.x + m[4] * p.y + m[8] * p.z + m[12],
            m[1] * p.x + m[5] * p.y + m[9] * p.z + m[13],
            m[2] * p.x + m[6] * p.y + m[10] * p.z + m[14],
        )
    }

    pub fn translation(&self) -> Vec3 {
        v3(self.0[12], self.0[13], self.0[14])
    }

    /// Inverse of a rigid (rotation + translation) transform.
    pub fn rigid_inverse(&self) -> Mat4 {
        let m = &self.0;
        let t = self.translation();
        let r = [m[0], m[1], m[2], m[4], m[5], m[6], m[8], m[9], m[10]];
        Mat4([
            r[0],
            r[3],
            r[6],
            0.0,
            r[1],
            r[4],
            r[7],
            0.0,
            r[2],
            r[5],
            r[8],
            0.0,
            -(r[0] * t.x + r[1] * t.y + r[2] * t.z),
            -(r[3] * t.x + r[4] * t.y + r[5] * t.z),
            -(r[6] * t.x + r[7] * t.y + r[8] * t.z),
            1.0,
        ])
    }

    /// Normal matrix (inverse transpose of the upper 3x3), returned as 3x3 column-major.
    pub fn normal_matrix(&self) -> [f32; 9] {
        let m = &self.0;
        let (a00, a01, a02) = (m[0], m[1], m[2]);
        let (a10, a11, a12) = (m[4], m[5], m[6]);
        let (a20, a21, a22) = (m[8], m[9], m[10]);
        let b01 = a22 * a11 - a12 * a21;
        let b11 = -a22 * a10 + a12 * a20;
        let b21 = a21 * a10 - a11 * a20;
        let det = a00 * b01 + a01 * b11 + a02 * b21;
        if det.abs() < 1e-12 {
            return [1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0];
        }
        let id = 1.0 / det;
        let inv = [
            b01 * id,
            (-a22 * a01 + a02 * a21) * id,
            (a12 * a01 - a02 * a11) * id,
            b11 * id,
            (a22 * a00 - a02 * a20) * id,
            (-a12 * a00 + a02 * a10) * id,
            b21 * id,
            (-a21 * a00 + a01 * a20) * id,
            (a11 * a00 - a01 * a10) * id,
        ];
        // transpose
        [inv[0], inv[3], inv[6], inv[1], inv[4], inv[7], inv[2], inv[5], inv[8]]
    }
}

impl Mul for Mat4 {
    type Output = Mat4;
    fn mul(self, b: Mat4) -> Mat4 {
        let a = &self.0;
        let b = &b.0;
        let mut out = [0.0; 16];
        for c in 0..4 {
            for r in 0..4 {
                out[c * 4 + r] =
                    a[r] * b[c * 4] + a[4 + r] * b[c * 4 + 1] + a[8 + r] * b[c * 4 + 2] + a[12 + r] * b[c * 4 + 3];
            }
        }
        Mat4(out)
    }
}

pub fn clamp(v: f32, a: f32, b: f32) -> f32 {
    v.max(a).min(b)
}

pub fn lerp_angle(a: f32, b: f32, t: f32) -> f32 {
    let d = (b - a + PI * 3.0).rem_euclid(PI * 2.0) - PI;
    a + d * t
}

/// sRGB hex colour converted to linear RGB, as three.js does with colour management enabled.
pub fn hex_linear(hex: u32) -> Vec3 {
    let f = |c: u32| {
        let c = c as f32 / 255.0;
        if c < 0.04045 { c * 0.077_399_38 } else { ((c * 0.947_867_3) + 0.052_132_7).powf(2.4) }
    };
    v3(f((hex >> 16) & 255), f((hex >> 8) & 255), f(hex & 255))
}

pub fn parse_hex_color(s: &str) -> Option<u32> {
    let s = s.strip_prefix('#')?;
    if s.len() != 6 {
        return None;
    }
    u32::from_str_radix(s, 16).ok()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn yxz_camera_looks_down_negative_z_by_default() {
        let q = Quat::from_euler(0.0, 0.0, 0.0, EulerOrder::Yxz);
        let f = q.rotate(v3(0.0, 0.0, -1.0));
        assert!((f.z + 1.0).abs() < 1e-6);
    }

    #[test]
    fn yaw_rotates_forward_like_get_forward() {
        let yaw = 0.7_f32;
        let f = Quat::from_euler(0.0, yaw, 0.0, EulerOrder::Yxz).rotate(v3(0.0, 0.0, -1.0));
        assert!((f.x + yaw.sin()).abs() < 1e-5);
        assert!((f.z + yaw.cos()).abs() < 1e-5);
    }

    #[test]
    fn compose_then_rigid_inverse_is_identity() {
        let m = Mat4::compose(v3(1.0, 2.0, 3.0), Quat::euler(0.3, 0.5, -0.2), Vec3::ONE);
        let p = v3(4.0, -1.0, 2.5);
        let back = m.rigid_inverse().transform_point(m.transform_point(p));
        assert!(back.distance(p) < 1e-4);
    }

    #[test]
    fn unit_vector_rotation_maps_axes() {
        let q = Quat::from_unit_vectors(v3(0.0, 0.0, 1.0), v3(1.0, 0.0, 0.0));
        assert!(q.rotate(v3(0.0, 0.0, 1.0)).distance(v3(1.0, 0.0, 0.0)) < 1e-5);
    }
}
