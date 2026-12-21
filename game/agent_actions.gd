class_name AgentActions
extends RefCounted
## The 6 actuators = the 6 neurons of the output layer.
##
## There are as many actuators as the enemy has possible actions, and the agent
## is the enemy with ALL actions available, so these 6 cover what types A, B and C can do
## together: chase and strike (A), shoot and defend (B), flee (C), and
## heal (A and C).

enum {
	CHASE = 0,        ## approach the target along an A* path
	MELEE = 1,        ## strike in melee
	RANGED = 2,       ## fire a projectile
	FLEE = 3,         ## move away from the target
	SEEK_POTION = 4,  ## go for the nearest available potion
	DEFEND = 5,       ## raise the guard (immobilizes, uses shield)
}

const COUNT := 6

const NAMES := ["Perseguir", "Melee", "Distancia", "Huir", "BuscarPocion", "Defender"]


static func name_of(action: int) -> String:
	if action < 0 or action >= COUNT:
		return "Ninguna"
	return NAMES[action]
