class_name SurfaceType extends RefCounted

# Phase 10: ground surfaces and their grip / rolling-resistance multipliers.
# Tag a StaticBody with metadata "surface" = one of these Type values; wheel.gd reads it
# off the raycast collider and scales tire force + rolling resistance accordingly.
# Untagged ground defaults to ASPHALT, so existing scenes keep full grip.

enum Type { ASPHALT, DIRT, GRASS, ICE }

# Trackmania lateral-grip multipliers (reverse-engineered, TM-AlgoCrack): road=1.0, dirt=0.25,
# grass=0.15, ice near-zero. These scale the speed-dependent lateral-grip cap per wheel in car.gd.
const GRIP_MULT := {
	Type.ASPHALT: 1.0,
	Type.DIRT: 0.45,
	Type.GRASS: 0.35,
	Type.ICE: 0.12,
}

const ROLL_RESIST_MULT := {
	Type.ASPHALT: 1.0,
	Type.DIRT: 1.8,
	Type.GRASS: 2.5,
	Type.ICE: 0.8,
}

# Longitudinal drive traction per surface — how much engine force actually reaches the ground.
# Grass/dirt give weak acceleration (and a lower top speed) than road.
const DRIVE_MULT := {
	Type.ASPHALT: 1.0,
	Type.DIRT: 0.7,
	Type.GRASS: 0.5,
	Type.ICE: 0.75,
}

# Extra LINEAR drag per surface (1/s) opposing ground velocity — the off-road "bog-down" that
# bleeds speed hard on grass/dirt. decel = SURFACE_DRAG · speed, so it scales with how fast you're
# going (slaps you hard at speed, still lets you crawl). Road and ice don't slow you (ice glides).
const SURFACE_DRAG := {
	Type.ASPHALT: 0.0,
	Type.DIRT: 0.12,
	Type.GRASS: 0.3,
	Type.ICE: 0.0,
}

# 0..1 surface roughness — feeds camera shake (Phase 11) and surface audio (Phase 12).
const ROUGHNESS := {
	Type.ASPHALT: 0.0,
	Type.DIRT: 0.6,
	Type.GRASS: 0.5,
	Type.ICE: 0.1,
}

const META_KEY := "surface"

static func grip(t: int) -> float:
	return GRIP_MULT.get(t, 1.0)

static func roll_resist(t: int) -> float:
	return ROLL_RESIST_MULT.get(t, 1.0)

static func drive(t: int) -> float:
	return DRIVE_MULT.get(t, 1.0)

static func drag(t: int) -> float:
	return SURFACE_DRAG.get(t, 0.0)

static func roughness(t: int) -> float:
	return ROUGHNESS.get(t, 0.0)

# Read the surface tag off a raycast collider (the StaticBody). Untagged → ASPHALT.
static func from_collider(collider: Object) -> int:
	if collider != null and collider.has_meta(META_KEY):
		return int(collider.get_meta(META_KEY))
	return Type.ASPHALT
