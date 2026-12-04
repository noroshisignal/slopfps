//! Deterministic movement, collision, bot steering and hitbox tests.

const EPSILON: f32 = 1.0e-6;

#[derive(Clone, Copy, Debug)]
pub struct Obstacle {
    pub min_x: f32,
    pub max_x: f32,
    pub min_z: f32,
    pub max_z: f32,
    pub min_y: f32,
    pub max_y: f32,
    /// Whether the obstacle stops bullets (box cover does, tree trunks do not).
    pub blocks_shots: bool,
}

#[derive(Clone, Copy, Debug)]
pub struct Platform {
    pub min_x: f32,
    pub max_x: f32,
    pub min_z: f32,
    pub max_z: f32,
    pub top: f32,
}

pub struct PhysicsWorld {
    boundary: f32,
    pub obstacles: Vec<Obstacle>,
    pub platforms: Vec<Platform>,
}

#[derive(Clone, Copy, Debug, Default)]
pub struct MotionState {
    pub x: f32,
    pub y: f32,
    pub z: f32,
    pub vx: f32,
    pub vy: f32,
    pub vz: f32,
    pub grounded: bool,
    pub knockback_timer: f32,
    pub speed: f32,
    pub landed: bool,
    pub fall_speed: f32,
}

impl MotionState {
    pub fn new(x: f32, y: f32, z: f32, vx: f32, vy: f32, vz: f32, grounded: bool) -> MotionState {
        MotionState {
            x,
            y,
            z,
            vx,
            vy,
            vz,
            grounded,
            knockback_timer: 0.0,
            speed: vx.hypot(vz),
            landed: false,
            fall_speed: vy,
        }
    }
}

#[derive(Clone, Copy, Debug)]
pub struct BotSteering {
    pub vx: f32,
    pub vz: f32,
    pub distance: f32,
}

#[derive(Clone, Copy, Debug)]
pub struct HitResult {
    pub distance: f32,
    pub head: bool,
}

/// Inputs for one fixed player movement tick.
#[derive(Clone, Copy, Debug)]
pub struct PlayerStep {
    pub dt: f32,
    pub wish_x: f32,
    pub wish_z: f32,
    pub max_speed: f32,
    pub acceleration: f32,
    pub jetpack_boost_timer: f32,
    pub radius: f32,
    pub height: f32,
    pub gravity: f32,
}

impl PhysicsWorld {
    pub fn new(boundary: f32) -> PhysicsWorld {
        PhysicsWorld { boundary: boundary.max(1.0), obstacles: Vec::new(), platforms: Vec::new() }
    }

    pub fn boundary(&self) -> f32 {
        self.boundary
    }

    pub fn set_boundary(&mut self, boundary: f32) {
        if boundary.is_finite() && boundary > 1.0 {
            self.boundary = boundary;
        }
    }

    pub fn clear_geometry(&mut self) {
        self.obstacles.clear();
        self.platforms.clear();
    }

    pub fn add_obstacle(&mut self, o: Obstacle) {
        let vals = [o.min_x, o.max_x, o.min_z, o.max_z, o.min_y, o.max_y];
        if vals.iter().all(|v| v.is_finite()) && o.min_x <= o.max_x && o.min_z <= o.max_z && o.min_y <= o.max_y {
            self.obstacles.push(o);
        }
    }

    pub fn add_platform(&mut self, p: Platform) {
        let vals = [p.min_x, p.max_x, p.min_z, p.max_z, p.top];
        if vals.iter().all(|v| v.is_finite()) && p.min_x <= p.max_x && p.min_z <= p.max_z {
            self.platforms.push(p);
        }
    }

    pub fn collides(&self, x: f32, z: f32, radius: f32, y: f32, height: f32) -> bool {
        if x.abs() > self.boundary - radius || z.abs() > self.boundary - radius {
            return true;
        }
        for o in &self.obstacles {
            if x + radius <= o.min_x || x - radius >= o.max_x || z + radius <= o.min_z || z - radius >= o.max_z {
                continue;
            }
            // Standing on a roof is not a side collision. The player can walk off its edge.
            if y >= o.max_y - 0.08 {
                continue;
            }
            if y + height > o.min_y + 0.04 && y < o.max_y - 0.04 {
                return true;
            }
        }
        false
    }

    pub fn move_actor(&self, state: &mut MotionState, dt: f32, radius: f32, height: f32) {
        let next_x = state.x + state.vx * dt;
        let next_z = state.z + state.vz * dt;
        if !self.collides(next_x, state.z, radius, state.y, height) {
            state.x = next_x;
        } else {
            state.vx *= -0.15;
        }
        if !self.collides(state.x, next_z, radius, state.y, height) {
            state.z = next_z;
        } else {
            state.vz *= -0.15;
        }
    }

    pub fn landing_height(&self, x: f32, z: f32, previous_y: f32, next_y: f32, radius: f32) -> f32 {
        let mut floor = 0.0_f32;
        for s in &self.platforms {
            if x + radius <= s.min_x || x - radius >= s.max_x || z + radius <= s.min_z || z - radius >= s.max_z {
                continue;
            }
            if previous_y >= s.top - 0.08 && next_y <= s.top + 0.02 {
                floor = floor.max(s.top);
            }
        }
        floor
    }

    /// Advances the local player's movement by one fixed tick.
    pub fn step_player(&self, start: MotionState, knockback_timer: f32, p: PlayerStep) -> MotionState {
        let dt = p.dt.clamp(0.0, 0.1);
        let grounded = start.grounded;
        let mut state = MotionState::new(start.x, start.y, start.z, start.vx, start.vy, start.vz, grounded);
        state.knockback_timer = (knockback_timer - dt).max(0.0);
        let launched = state.knockback_timer > 0.0;

        let wish_len = p.wish_x.hypot(p.wish_z);
        if wish_len > EPSILON {
            let target_speed = if launched { p.max_speed * 0.28 } else { p.max_speed };
            let tx = p.wish_x / wish_len * target_speed;
            let tz = p.wish_z / wish_len * target_speed;
            let response = 1.0 - (-p.acceleration.max(0.0) * dt).exp();
            state.vx += (tx - state.vx) * response;
            state.vz += (tz - state.vz) * response;
        } else {
            let drag = if launched {
                0.72
            } else if !grounded {
                if p.jetpack_boost_timer > 0.0 { 0.22 } else { 1.65 }
            } else {
                5.8
            };
            let friction = (-drag * dt).exp();
            state.vx *= friction;
            state.vz *= friction;
        }

        state.speed = state.vx.hypot(state.vz);
        let speed_limit = p.max_speed.max(0.0)
            + if p.jetpack_boost_timer > 0.0 { 44.0 * (p.jetpack_boost_timer / 1.45).clamp(0.0, 1.0) } else { 0.0 };
        if state.speed > speed_limit && state.speed > EPSILON {
            let ratio = speed_limit / state.speed;
            state.vx *= ratio;
            state.vz *= ratio;
            state.speed = speed_limit;
        }

        let was_airborne = !grounded;
        state.fall_speed = state.vy;
        let previous_y = state.y;
        state.vy -= p.gravity.max(0.0) * dt;
        state.y += state.vy * dt;
        self.move_actor(&mut state, dt, p.radius, p.height);

        let floor_y = self.landing_height(state.x, state.z, previous_y, state.y, p.radius);
        if state.vy <= 0.0 && state.y <= floor_y && previous_y >= floor_y - 0.08 {
            state.y = floor_y;
            state.vy = 0.0;
            state.grounded = true;
            state.landed = was_airborne;
        } else {
            state.grounded = false;
        }
        state
    }

    /// Bot steering decision.
    #[allow(clippy::too_many_arguments)]
    pub fn steer_bot(
        &self,
        bot_x: f32,
        bot_z: f32,
        target_x: f32,
        target_z: f32,
        strafe: f32,
        vx: f32,
        vz: f32,
        dt: f32,
        knocked_back: bool,
    ) -> BotSteering {
        let dx = target_x - bot_x;
        let dz = target_z - bot_z;
        let distance = dx.hypot(dz);
        if knocked_back {
            let drag = (-0.42 * dt.max(0.0)).exp();
            return BotSteering { vx: vx * drag, vz: vz * drag, distance };
        }
        let (nx, nz) = if distance > EPSILON { (dx / distance, dz / distance) } else { (0.0, 0.0) };
        let mut wx = 0.0;
        let mut wz = 0.0;
        if distance > 13.0 {
            wx += nx;
            wz += nz;
        } else if distance < 7.0 {
            wx -= nx * 0.65;
            wz -= nz * 0.65;
        }
        wx += -nz * strafe * 0.55;
        wz += nx * strafe * 0.55;
        let wl = wx.hypot(wz);
        if wl > EPSILON {
            wx = wx / wl * 4.0;
            wz = wz / wl * 4.0;
        }
        let response = (2.8 * dt.max(0.0)).clamp(0.0, 1.0);
        BotSteering { vx: vx + (wx - vx) * response, vz: vz + (wz - vz) * response, distance }
    }

    /// Ray-versus-actor hitbox test. `origin` and `dir` are world-space; `dir` need not be normalized.
    pub fn actor_hit(&self, origin: [f32; 3], dir: [f32; 3], actor: [f32; 3], max_range: f32, crouched: bool) -> Option<HitResult> {
        let length = (dir[0] * dir[0] + dir[1] * dir[1] + dir[2] * dir[2]).sqrt();
        if length <= EPSILON || !length.is_finite() {
            return None;
        }
        let (dx, dy, dz) = (dir[0] / length, dir[1] / length, dir[2] / length);
        let head_y = actor[1] + if crouched { 1.2 } else { 1.78 };
        let ha = (actor[0] - origin[0]) * dx + (head_y - origin[1]) * dy + (actor[2] - origin[2]) * dz;
        if ha >= 0.0 && ha < max_range {
            let hx = origin[0] + dx * ha - actor[0];
            let hy = origin[1] + dy * ha - head_y;
            let hz = origin[2] + dz * ha - actor[2];
            let r = if crouched { 0.235 } else { 0.29 };
            if hx * hx + hy * hy + hz * hz < r * r {
                return Some(HitResult { distance: ha, head: true });
            }
        }
        let center_y = actor[1] + if crouched { 0.69 } else { 1.02 };
        let along = (actor[0] - origin[0]) * dx + (center_y - origin[1]) * dy + (actor[2] - origin[2]) * dz;
        if along < 0.0 || along > max_range {
            return None;
        }
        let cx = origin[0] + dx * along - actor[0];
        let cy = origin[1] + dy * along - center_y;
        let cz = origin[2] + dz * along - actor[2];
        let r = if crouched { 0.54 } else { 0.66 };
        if cx * cx + cy * cy + cz * cz < r * r {
            Some(HitResult { distance: along, head: false })
        } else {
            None
        }
    }

    /// True when shot-blocking cover lies between `origin` and `origin + dir * dist`.
    pub fn line_blocked(&self, origin: [f32; 3], dir: [f32; 3], dist: f32) -> bool {
        self.obstacles.iter().filter(|o| o.blocks_shots).any(|o| {
            ray_aabb(origin, dir, [o.min_x, o.min_y, o.min_z], [o.max_x, o.max_y, o.max_z]).is_some_and(|t| t < dist)
        })
    }
}

/// Slab test. Returns the entry distance along a normalized ray, if any.
pub fn ray_aabb(origin: [f32; 3], dir: [f32; 3], min: [f32; 3], max: [f32; 3]) -> Option<f32> {
    let mut t_min = 0.0_f32;
    let mut t_max = f32::INFINITY;
    for axis in 0..3 {
        if dir[axis].abs() < EPSILON {
            if origin[axis] < min[axis] || origin[axis] > max[axis] {
                return None;
            }
        } else {
            let inv = 1.0 / dir[axis];
            let mut t0 = (min[axis] - origin[axis]) * inv;
            let mut t1 = (max[axis] - origin[axis]) * inv;
            if t0 > t1 {
                std::mem::swap(&mut t0, &mut t1);
            }
            t_min = t_min.max(t0);
            t_max = t_max.min(t1);
            if t_min > t_max {
                return None;
            }
        }
    }
    Some(t_min)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn step(world: &PhysicsWorld, start: MotionState, dt: f32, wish_z: f32) -> MotionState {
        world.step_player(
            start,
            0.0,
            PlayerStep {
                dt,
                wish_x: 0.0,
                wish_z,
                max_speed: 13.5,
                acceleration: 9.0,
                jetpack_boost_timer: 0.0,
                radius: 0.48,
                height: 1.7,
                gravity: 22.0,
            },
        )
    }

    fn obstacle(min_x: f32, max_x: f32, min_z: f32, max_z: f32, min_y: f32, max_y: f32) -> Obstacle {
        Obstacle { min_x, max_x, min_z, max_z, min_y, max_y, blocks_shots: true }
    }

    #[test]
    fn player_accelerates_forward() {
        let world = PhysicsWorld::new(98.0);
        let state = step(&world, MotionState::new(0.0, 0.0, 0.0, 0.0, 0.0, 0.0, true), 1.0 / 120.0, -1.0);
        assert!(state.vz < 0.0);
        assert!(state.z < 0.0);
    }

    #[test]
    fn roof_is_a_walkable_landing_surface() {
        let mut world = PhysicsWorld::new(98.0);
        world.add_platform(Platform { min_x: -2.0, max_x: 2.0, min_z: -2.0, max_z: 2.0, top: 4.0 });
        let state = step(&world, MotionState::new(0.0, 4.2, 0.0, 0.0, -6.0, 0.0, false), 0.05, 0.0);
        assert!(state.grounded);
        assert!(state.landed);
        assert!((state.y - 4.0).abs() < 0.001);
    }

    #[test]
    fn boundary_blocks_actor_motion() {
        let world = PhysicsWorld::new(5.0);
        let mut state = MotionState::new(4.7, 0.0, 0.0, 10.0, 0.0, 0.0, false);
        world.move_actor(&mut state, 0.1, 0.48, 1.7);
        assert!((state.x - 4.7).abs() < 0.001);
        assert!(state.vx < 0.0);
    }

    #[test]
    fn obstacle_blocks_side_motion_but_allows_roof_clearance() {
        let mut world = PhysicsWorld::new(98.0);
        world.add_obstacle(obstacle(-1.0, 1.0, -1.0, 1.0, 0.0, 3.0));
        assert!(world.collides(0.0, 0.0, 0.48, 0.0, 1.7));
        assert!(!world.collides(0.0, 0.0, 0.48, 3.0, 1.7));
    }

    #[test]
    fn actor_hit_separates_head_and_body() {
        let world = PhysicsWorld::new(98.0);
        let head = world.actor_hit([0.0, 1.78, 5.0], [0.0, 0.0, -1.0], [0.0, 0.0, 0.0], 20.0, false).unwrap();
        assert!(head.head);
        let body = world.actor_hit([0.0, 1.02, 5.0], [0.0, 0.0, -1.0], [0.0, 0.0, 0.0], 20.0, false).unwrap();
        assert!(!body.head);
    }

    #[test]
    fn bot_steers_toward_distant_target() {
        let world = PhysicsWorld::new(98.0);
        let steer = world.steer_bot(0.0, 0.0, 20.0, 0.0, 1.0, 0.0, 0.0, 1.0 / 60.0, false);
        assert!(steer.vx > 0.0);
        assert!(steer.distance > 13.0);
    }

    #[test]
    fn cover_blocks_line_of_fire() {
        let mut world = PhysicsWorld::new(98.0);
        world.add_obstacle(obstacle(-1.0, 1.0, 2.0, 3.0, 0.0, 3.0));
        assert!(world.line_blocked([0.0, 1.5, 0.0], [0.0, 0.0, 1.0], 10.0));
        assert!(!world.line_blocked([0.0, 1.5, 0.0], [0.0, 0.0, 1.0], 1.5));
        assert!(!world.line_blocked([0.0, 4.0, 0.0], [0.0, 0.0, 1.0], 10.0));
    }
}
