class_name GameEnums
## Shared enums and small constants used across the simulation and UI.

enum Role { CREWMATE, IMPOSTOR }
enum Phase { LOBBY, FREEROAM, MEETING, ENDED }
enum Activity { IDLE, MOVING, TASKING, WAITING, DEAD }
enum Winner { NONE, CREW, IMPOSTORS, TIMEOUT }

# Canonical Among-Us style colors -> RGB, used by the renderer.
const COLORS := {
	"red":    Color("c51111"),
	"orange": Color("ef7d0d"),
	"yellow": Color("f6f658"),
	"lime":   Color("5cf52a"),
	"green":  Color("13802d"),
	"cyan":   Color("39fedb"),
	"blue":   Color("132ed2"),
	"purple": Color("6b2fbc"),
	"pink":   Color("ee54bb"),
	"brown":  Color("71491e"),
	"black":  Color("3f484e"),
	"white":  Color("d6e0f0"),
}

static func role_name(r: int) -> String:
	return "Impostor" if r == Role.IMPOSTOR else "Crewmate"

static func color_of(name: String) -> Color:
	return COLORS.get(name, Color.WHITE)
