class_name Church
extends Building
## Researches better gear (see Research), one topic at a time. The game
## starts a topic (Game.request_research, which charges it); the church
## counts it down while it works (a broken church pauses) and then tells the
## game. A church lost mid-way loses the topic.

## Server: the topic is done (Game unlocks its tier).
signal researched(topic: int)

## Topic being researched, or Research.NONE, and seconds left. Replicated.
@export var researching := Research.NONE
@export var research_left := 0.0


func _process(delta: float) -> void:
	if researching == Research.NONE or not multiplayer.has_multiplayer_peer() \
			or not multiplayer.is_server() or not is_working():
		return
	research_left = maxf(research_left - delta, 0.0)
	if research_left <= 0.0:
		var topic := researching
		researching = Research.NONE
		researched.emit(topic)


## Server only.
func start(topic: int) -> void:
	researching = topic
	research_left = Research.time(topic) * DebugSettings.timer_scale


func label() -> String:
	if researching != Research.NONE:
		return "Church\n%s %.0f s" % [Research.name_of(researching), research_left]
	return "Church"
