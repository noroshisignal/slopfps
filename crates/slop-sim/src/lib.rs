use wasm_bindgen::prelude::*;

const EPSILON: f32 = 1.0e-6;

#[derive(Clone, Copy, Debug)]
struct Obstacle {
    min_x: f32,
    max_x: f32,
    min_z: f32,
    max_z: f32,
    min_y: f32,
    max_y: f32,
}

#[derive(Clone, Copy, Debug)]
struct Platform {
    min_x: f32,
    max_x: f32,
    min_z: f32,
    max_z: f32,
    top: f32,
}

#[wasm_bindgen]
pub struct PhysicsWorld {
    boundary: f32,
    obstacles: Vec<Obstacle>,
    platforms: Vec<Platform>,
}

#[wasm_bindgen]
impl PhysicsWorld {
    #[wasm_bindgen(constructor)]
    pub fn new(boundary: f32) -> PhysicsWorld {
        PhysicsWorld {
            boundary: boundary.max(1.0),
            obstacles: Vec::new(),
            platforms: Vec::new(),
        }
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

    pub fn add_obstacle(
        &mut self,
        min_x: f32,
        max_x: f32,
        min_z: f32,
        max_z: f32,
        min_y: f32,
        max_y: f32,
    ) {
        if [min_x, max_x, min_z, max_z, min_y, max_y]
            .iter()
            .all(|v| v.is_finite())
            && min_x <= max_x
            && min_z <= max_z
            && min_y <= max_y
        {
            self.obstacles.push(Obstacle {
                min_x,
                max_x,
                min_z,
                max_z,
                min_y,
                max_y,
            });
        }
    }

    pub fn add_platform(
        &mut self,
        min_x: f32,
        max_x: f32,
        min_z: f32,
        max_z: f32,
        top: f32,
    ) {
        if [min_x, max_x, min_z, max_z, top]
            .iter()
            .all(|v| v.is_finite())
            && min_x <= max_x
            && min_z <= max_z
        {
            self.platforms.push(Platform {
                min_x,
                max_x,
                min_z,
                max_z,
                top,
            });
        }
    }

    pub fn collides(&self, x: f32, z: f32, radius: f32, y: f32, height: f32) -> bool {
        self.collides_inner(x, z, radius, y, height)
    }

    pub fn move_actor(
        &self,
        x: f32,
        y: f32,
        z: f32,
        vx: f32,
        vy: f32,
        vz: f32,
        dt: f32,
        radius: f32,
        height: f32,
    ) -> MotionState {
        let mut state = MotionState::new(x, y, z, vx, vy, vz, false);
        self.move_actor_inner(&mut state, dt.max(0.0), radius, height);
        state
    }

    pub fn landing_height(
        &self,
        x: f32,
        z: f32,
        previous_y: f32,
        next_y: f32,
        radius: f32,
    ) -> f32 {
        self.landing_height_inner(x, z, previous_y, next_y, radius)
    }

    /// Advances the local player's deterministic movement by one fixed tick.
    /// Input vectors are already transformed into world-space by the JS camera layer.
    #[allow(clippy::too_many_arguments)]
    pub fn step_player(
        &self,
        x: f32,
        y: f32,
        z: f32,
        vx: f32,
        vy: f32,
        vz: f32,
        dt: f32,
        wish_x: f32,
        wish_z: f32,
        max_speed: f32,
        acceleration: f32,
        crouching: bool,
        grounded: bool,
        jetpack_boost_timer: f32,
        knockback_timer: f32,
        radius: f32,
        height: f32,
        gravity: f32,
    ) -> MotionState {
        let dt = dt.clamp(0.0, 0.1);
        let mut state = MotionState::new(x, y, z, vx, vy, vz, grounded);
        state.knockback_timer = (knockback_timer - dt).max(0.0);
        let launched = state.knockback_timer > 0.0;

        let wish_len = wish_x.hypot(wish_z);
        if wish_len > EPSILON {
            let target_speed = if launched { max_speed * 0.28 } else { max_speed };
            let target_x = wish_x / wish_len * target_speed;
            let target_z = wish_z / wish_len * target_speed;
            let response = 1.0 - (-acceleration.max(0.0) * dt).exp();
            state.vx += (target_x - state.vx) * response;
            state.vz += (target_z - state.vz) * response;
        } else {
            let drag = if launched {
                0.72
            } else if !grounded {
                if jetpack_boost_timer > 0.0 { 0.22 } else { 1.65 }
            } else {
                5.8
            };
            let friction = (-drag * dt).exp();
            state.vx *= friction;
            state.vz *= friction;
        }

        state.speed = state.vx.hypot(state.vz);
        let speed_limit = max_speed.max(0.0)
            + if jetpack_boost_timer > 0.0 {
                44.0 * (jetpack_boost_timer / 1.45).clamp(0.0, 1.0)
            } else {
                0.0
            };
        if state.speed > speed_limit && state.speed > EPSILON {
            let ratio = speed_limit / state.speed;
            state.vx *= ratio;
            state.vz *= ratio;
            state.speed = speed_limit;
        }

        let was_airborne = !grounded;
        state.fall_speed = state.vy;
        let previous_y = state.y;
        state.vy -= gravity.max(0.0) * dt;
        state.y += state.vy * dt;
        self.move_actor_inner(&mut state, dt, radius, height);

        let floor_y = self.landing_height_inner(state.x, state.z, previous_y, state.y, radius);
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

    /// Bot steering decision. Position/orientation rendering and attack timing stay in JS.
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

        let (nx, nz) = if distance > EPSILON {
            (dx / distance, dz / distance)
        } else {
            (0.0, 0.0)
        };
        let mut wish_x = 0.0;
        let mut wish_z = 0.0;
        if distance > 13.0 {
            wish_x += nx;
            wish_z += nz;
        } else if distance < 7.0 {
            wish_x -= nx * 0.65;
            wish_z -= nz * 0.65;
        }
        wish_x += -nz * strafe * 0.55;
        wish_z += nx * strafe * 0.55;
        let wish_len = wish_x.hypot(wish_z);
        if wish_len > EPSILON {
            wish_x = wish_x / wish_len * 4.0;
            wish_z = wish_z / wish_len * 4.0;
        }
        let response = (2.8 * dt.max(0.0)).clamp(0.0, 1.0);
        BotSteering {
            vx: vx + (wish_x - vx) * response,
            vz: vz + (wish_z - vz) * response,
            distance,
        }
    }

    /// Ray-versus-player hitbox test used by local and authoritative online combat.
    #[allow(clippy::too_many_arguments)]
    pub fn actor_hit(
        &self,
        origin_x: f32,
        origin_y: f32,
        origin_z: f32,
        dir_x: f32,
        dir_y: f32,
        dir_z: f32,
        actor_x: f32,
        actor_y: f32,
        actor_z: f32,
        max_range: f32,
        crouched: bool,
    ) -> HitResult {
        let length = dir_x.hypot(dir_y).hypot(dir_z);
        if length <= EPSILON || !length.is_finite() {
            return HitResult::miss();
        }
        let dx = dir_x / length;
        let dy = dir_y / length;
        let dz = dir_z / length;
        let head_y = actor_y + if crouched { 1.2 } else { 1.78 };
        let head_to_origin = (actor_x - origin_x, head_y - origin_y, actor_z - origin_z);
        let head_along = head_to_origin.0 * dx + head_to_origin.1 * dy + head_to_origin.2 * dz;
        if head_along >= 0.0 && head_along < max_range {
            let hx = origin_x + dx * head_along - actor_x;
            let hy = origin_y + dy * head_along - head_y;
            let hz = origin_z + dz * head_along - actor_z;
            let head_radius = if crouched { 0.235 } else { 0.29 };
            if hx * hx + hy * hy + hz * hz < head_radius * head_radius {
                return HitResult::from_hit(head_along, 68.0, true);
            }
        }

        let center_y = actor_y + if crouched { 0.69 } else { 1.02 };
        let to_center = (actor_x - origin_x, center_y - origin_y, actor_z - origin_z);
        let along = to_center.0 * dx + to_center.1 * dy + to_center.2 * dz;
        if along < 0.0 || along > max_range {
            return HitResult::miss();
        }
        let cx = origin_x + dx * along - actor_x;
        let cy = origin_y + dy * along - center_y;
        let cz = origin_z + dz * along - actor_z;
        let radius = if crouched { 0.54 } else { 0.66 };
        if cx * cx + cy * cy + cz * cz < radius * radius {
            HitResult::from_hit(along, 34.0, false)
        } else {
            HitResult::miss()
        }
    }

    fn collides_inner(&self, x: f32, z: f32, radius: f32, y: f32, height: f32) -> bool {
        if x.abs() > self.boundary - radius || z.abs() > self.boundary - radius {
            return true;
        }
        for obstacle in &self.obstacles {
            if x + radius <= obstacle.min_x
                || x - radius >= obstacle.max_x
                || z + radius <= obstacle.min_z
                || z - radius >= obstacle.max_z
            {
                continue;
            }
            if y >= obstacle.max_y - 0.08 {
                continue;
            }
            if y + height > obstacle.min_y + 0.04 && y < obstacle.max_y - 0.04 {
                return true;
            }
        }
        false
    }

    fn move_actor_inner(&self, state: &mut MotionState, dt: f32, radius: f32, height: f32) {
        let next_x = state.x + state.vx * dt;
        let next_z = state.z + state.vz * dt;
        if !self.collides_inner(next_x, state.z, radius, state.y, height) {
            state.x = next_x;
        } else {
            state.vx *= -0.15;
        }
        if !self.collides_inner(state.x, next_z, radius, state.y, height) {
            state.z = next_z;
        } else {
            state.vz *= -0.15;
        }
    }

    fn landing_height_inner(&self, x: f32, z: f32, previous_y: f32, next_y: f32, radius: f32) -> f32 {
        let mut floor = 0.0_f32;
        for surface in &self.platforms {
            if x + radius <= surface.min_x
                || x - radius >= surface.max_x
                || z + radius <= surface.min_z
                || z - radius >= surface.max_z
            {
                continue;
            }
            if previous_y >= surface.top - 0.08 && next_y <= surface.top + 0.02 {
                floor = floor.max(surface.top);
            }
        }
        floor
    }
}

#[wasm_bindgen]
pub struct MotionState {
    x: f32,
    y: f32,
    z: f32,
    vx: f32,
    vy: f32,
    vz: f32,
    grounded: bool,
    knockback_timer: f32,
    speed: f32,
    landed: bool,
    fall_speed: f32,
}

impl MotionState {
    fn new(x: f32, y: f32, z: f32, vx: f32, vy: f32, vz: f32, grounded: bool) -> MotionState {
        MotionState {
            x, y, z, vx, vy, vz, grounded,
            knockback_timer: 0.0,
            speed: vx.hypot(vz),
            landed: false,
            fall_speed: vy,
        }
    }
}

#[wasm_bindgen]
impl MotionState {
    #[wasm_bindgen(getter)] pub fn x(&self) -> f32 { self.x }
    #[wasm_bindgen(getter)] pub fn y(&self) -> f32 { self.y }
    #[wasm_bindgen(getter)] pub fn z(&self) -> f32 { self.z }
    #[wasm_bindgen(getter)] pub fn vx(&self) -> f32 { self.vx }
    #[wasm_bindgen(getter)] pub fn vy(&self) -> f32 { self.vy }
    #[wasm_bindgen(getter)] pub fn vz(&self) -> f32 { self.vz }
    #[wasm_bindgen(getter)] pub fn grounded(&self) -> bool { self.grounded }
    #[wasm_bindgen(getter)] pub fn knockback_timer(&self) -> f32 { self.knockback_timer }
    #[wasm_bindgen(getter)] pub fn speed(&self) -> f32 { self.speed }
    #[wasm_bindgen(getter)] pub fn landed(&self) -> bool { self.landed }
    #[wasm_bindgen(getter)] pub fn fall_speed(&self) -> f32 { self.fall_speed }
}

#[wasm_bindgen]
pub struct BotSteering {
    vx: f32,
    vz: f32,
    distance: f32,
}

#[wasm_bindgen]
impl BotSteering {
    #[wasm_bindgen(getter)] pub fn vx(&self) -> f32 { self.vx }
    #[wasm_bindgen(getter)] pub fn vz(&self) -> f32 { self.vz }
    #[wasm_bindgen(getter)] pub fn distance(&self) -> f32 { self.distance }
}

#[wasm_bindgen]
pub struct HitResult {
    hit: bool,
    distance: f32,
    damage: f32,
    head: bool,
}

impl HitResult {
    fn miss() -> HitResult {
        HitResult { hit: false, distance: 0.0, damage: 0.0, head: false }
    }
    fn from_hit(distance: f32, damage: f32, head: bool) -> HitResult {
        HitResult { hit: true, distance, damage, head }
    }
}

#[wasm_bindgen]
impl HitResult {
    #[wasm_bindgen(getter)] pub fn hit(&self) -> bool { self.hit }
    #[wasm_bindgen(getter)] pub fn distance(&self) -> f32 { self.distance }
    #[wasm_bindgen(getter)] pub fn damage(&self) -> f32 { self.damage }
    #[wasm_bindgen(getter)] pub fn head(&self) -> bool { self.head }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn player_accelerates_forward() {
        let world = PhysicsWorld::new(98.0);
        let state = world.step_player(
            0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
            1.0 / 120.0, 0.0, -1.0, 13.5, 9.0,
            false, true, 0.0, 0.0, 0.48, 1.7, 22.0,
        );
        assert!(state.vz < 0.0);
        assert!(state.z < 0.0);
    }

    #[test]
    fn roof_is_a_walkable_landing_surface() {
        let mut world = PhysicsWorld::new(98.0);
        world.add_platform(-2.0, 2.0, -2.0, 2.0, 4.0);
        let state = world.step_player(
            0.0, 4.2, 0.0, 0.0, -6.0, 0.0,
            0.05, 0.0, 0.0, 13.5, 9.0,
            false, false, 0.0, 0.0, 0.48, 1.7, 22.0,
        );
        assert!(state.grounded);
        assert!(state.landed);
        assert!((state.y - 4.0).abs() < 0.001);
    }

    #[test]
    fn boundary_blocks_actor_motion() {
        let world = PhysicsWorld::new(5.0);
        let state = world.move_actor(4.7, 0.0, 0.0, 10.0, 0.0, 0.0, 0.1, 0.48, 1.7);
        assert!((state.x - 4.7).abs() < 0.001);
        assert!(state.vx < 0.0);
    }

    #[test]
    fn obstacle_blocks_side_motion_but_allows_roof_clearance() {
        let mut world = PhysicsWorld::new(98.0);
        world.add_obstacle(-1.0, 1.0, -1.0, 1.0, 0.0, 3.0);
        assert!(world.collides(0.0, 0.0, 0.48, 0.0, 1.7));
        assert!(!world.collides(0.0, 0.0, 0.48, 3.0, 1.7));
    }

    #[test]
    fn actor_hit_separates_head_and_body() {
        let world = PhysicsWorld::new(98.0);
        let head = world.actor_hit(0.0, 1.78, 5.0, 0.0, 0.0, -1.0, 0.0, 0.0, 0.0, 20.0, false);
        assert!(head.hit);
        assert!(head.head);
        let body = world.actor_hit(0.0, 1.02, 5.0, 0.0, 0.0, -1.0, 0.0, 0.0, 0.0, 20.0, false);
        assert!(body.hit);
        assert!(!body.head);
    }

    #[test]
    fn bot_steers_toward_distant_target() {
        let world = PhysicsWorld::new(98.0);
        let steer = world.steer_bot(0.0, 0.0, 20.0, 0.0, 1.0, 0.0, 0.0, 1.0 / 60.0, false);
        assert!(steer.vx > 0.0);
        assert!(steer.distance > 13.0);
    }
}