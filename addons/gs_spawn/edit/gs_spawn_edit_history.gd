class_name GSSpawnEditHistory
extends RefCounted

## Undo and redo for [GSSpawnWorldDoc]: one step per change, `{list, key, index, before, after}`, where
## `before` null is an add and `after` null a removal. Recording a step clears the redo side.
##
## [member limit] is how many steps are kept (the oldest go first); 0 keeps every one.

var limit := 0

var _undo: Array[Dictionary] = []
var _redo: Array[Dictionary] = []


func record(list: String, key: String, index: int, before: Variant, after: Variant) -> void:
	_undo.append({"list": list, "key": key, "index": index, "before": before, "after": after})
	_redo.clear()
	if limit > 0:
		while _undo.size() > limit:
			_undo.pop_front()


## The step to take back (its `before` is what to restore), or empty.
func undo() -> Dictionary:
	if _undo.is_empty():
		return {}
	var step: Dictionary = _undo.pop_back()
	_redo.append(step)
	return step


## The step to take again (its `after` is what to restore), or empty.
func redo() -> Dictionary:
	if _redo.is_empty():
		return {}
	var step: Dictionary = _redo.pop_back()
	_undo.append(step)
	return step


func can_undo() -> bool:
	return not _undo.is_empty()


func can_redo() -> bool:
	return not _redo.is_empty()


func undo_count() -> int:
	return _undo.size()


func redo_count() -> int:
	return _redo.size()


func clear() -> void:
	_undo.clear()
	_redo.clear()
