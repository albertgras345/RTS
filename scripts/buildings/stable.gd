class_name Stable
extends Building
## Breeds horses: one every BREED_TIME seconds once finished, while fewer
## than MAX_HORSES of its horses are still riderless. The game (server)
## does the spawning.

const BREED_TIME := 8.0
const MAX_HORSES := 5


func label() -> String:
	return "Stable"


func can_rally() -> bool:
	return true
