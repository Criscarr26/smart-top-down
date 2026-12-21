extends Node
## Simulation and balance constants. Autoload: GameConfig.
##
## THE PROJECT'S CENTRAL DESIGN DECISION:
## All game logic advances with a fixed SIM_DT and with integer tick
## counters; never with the `delta` the engine provides nor with Timer nodes.
##
## Reason: the benchmark needs to run with a high `Engine.time_scale` so
## the thousands of matches finish in reasonable time, and `time_scale` scales the
## delta `_physics_process` receives. If the logic depended on that delta,
## a match at x1 and the same match at x50 would give different results and the
## quantitative benchmark would be worthless. With a fixed SIM_DT, the speed-up only
## changes how much real time it takes, not the result.
##
## Corollary: actors move with move_and_collide(v * SIM_DT) and NOT with
## move_and_slide(), because move_and_slide() internally uses the engine's scaled
## delta.

# --- Simulation clock --------------------------------------------------------
const TICKS_PER_SECOND: int = 60
const SIM_DT: float = 1.0 / 60.0

## Converts seconds to simulation ticks (rounding up, minimum 1).
static func secs_to_ticks(seconds: float) -> int:
	return maxi(1, int(ceil(seconds * float(TICKS_PER_SECOND))))

# --- Physics layers (mask values, not indexes) -------------------------------
const LAYER_WORLD: int = 1 << 0    # 1  - walls
const LAYER_PLAYER: int = 1 << 1   # 2  - player (and stand-in bot)
const LAYER_ENEMY: int = 1 << 2    # 4  - enemies and agent
const LAYER_HAZARD: int = 1 << 3   # 8  - spikes
const LAYER_PICKUP: int = 1 << 4   # 16 - potions

# --- World -------------------------------------------------------------------
const CELL_SIZE: float = 32.0
const ACTOR_RADIUS: float = 11.0

# --- Inertia -----------------------------------------------------------------
## Default acceleration and braking, in px/s^2.
##
## Calibrated on PLAYER_SPEED (165 px/s): at 1400 px/s^2 the player reaches top
## speed in 0.12 s and at 2200 stops in 0.075 s. It is the window in which
## movement has weight but still responds; above ~2500 the
## inertia stops being noticeable and below ~900 the character skates.
const ACCEL_DEFAULT: float = 1400.0
const FRICTION_DEFAULT: float = 2200.0

# --- Player ------------------------------------------------------------------
const PLAYER_MAX_HEALTH: float = 100.0
const PLAYER_SPEED: float = 165.0
const PLAYER_MELEE_DAMAGE: float = 26.0
const PLAYER_RANGED_DAMAGE: float = 16.0

# --- Shield (player and enemies that can defend) -----------------------------
const MAX_SHIELD: float = 100.0
## Fraction of damage that GETS THROUGH the shield while defending.
const SHIELD_DAMAGE_PASSTHROUGH: float = 0.2
## Shield used up per point of damage blocked.
const SHIELD_COST_PER_DAMAGE: float = 1.4
## Shield used up per tick just for keeping the guard up.
const SHIELD_DRAIN_PER_TICK: float = 0.25
## When the shield breaks the actor is vulnerable for this long and cannot defend.
const SHIELD_BREAK_TICKS: int = 90          # 1.5 s
## Shield regeneration per tick when NOT defending.
const SHIELD_REGEN_PER_TICK: float = 0.35
## Ticks without defending before it starts to regenerate.
const SHIELD_REGEN_DELAY_TICKS: int = 60    # 1.0 s

# --- Combat ------------------------------------------------------------------
const MELEE_RANGE: float = 34.0
## Half-angle of the melee arc, in radians (120-degree total arc).
const MELEE_ARC: float = deg_to_rad(60.0)
const MELEE_COOLDOWN_TICKS: int = 30        # 0.5 s
const RANGED_COOLDOWN_TICKS: int = 42       # 0.7 s
const PROJECTILE_SPEED: float = 420.0
const PROJECTILE_LIFETIME_TICKS: int = 90   # 1.5 s

# --- Potions -----------------------------------------------------------------
const POTION_HEAL: float = 40.0
const POTION_PICKUP_RADIUS: float = 16.0
## An actor looks for a potion below this fraction of its maximum health.
const LOW_HEALTH_FRACTION: float = 0.35

# --- Vision ------------------------------------------------------------------
const VISION_RANGE: float = 320.0
## Half-angle of the vision cone, in radians (110-degree total cone).
const VISION_HALF_ANGLE: float = deg_to_rad(55.0)
## After losing the target, the enemy "remembers" it for these ticks.
const VISION_MEMORY_TICKS: int = 90         # 1.5 s

# --- Episode limits (benchmark) ----------------------------------------------
## Hard cutoff for an EVALUATION episode; it keeps two passive agents from
## hanging the sweep.
const MAX_EPISODE_TICKS: int = 60 * 60      # 60 s of game time

## Cutoff for TRAINING episodes, shorter on purpose.
##
## A fight not resolved in 30 s is a draw, and the fitness signal
## the second half minute adds is practically nil. Since
## training is tens of thousands of episodes and evaluation only hundreds,
## cutting here is what decides whether the sweep fits in one night.
const TRAINING_EPISODE_TICKS: int = 30 * 60  # 30 s of game time
