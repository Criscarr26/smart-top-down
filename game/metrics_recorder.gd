class_name MetricsRecorder
extends RefCounted
## Accumulates result rows and writes them to CSV and JSON.
##
## Harness rule: NOTHING is recorded
## only to the console. Every run ends in a structured file with its
## scenario, its full configuration and its 4 metrics, ready for pandas or
## Excel without manual post-processing.

var rows: Array = []
## Column order: first appearance. It keeps the CSV readable instead of
## alphabetical, which would separate the metrics from their context.
var _columns: Array = []


func add(row: Dictionary) -> void:
	for key in row.keys():
		if not _columns.has(key):
			_columns.append(key)
	rows.append(row)


func size() -> int:
	return rows.size()


func clear() -> void:
	rows.clear()
	_columns.clear()


## Replaces the rows with already transformed ones, recomputing the columns.
## The runner uses it to split the action mix into separate columns
## before writing, so CSV, JSON and Excel come out with the same shape.
func replace_rows(new_rows: Array) -> void:
	clear()
	for r in new_rows:
		add(r)


func save_csv(path: String) -> bool:
	_ensure_dir(path)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("MetricsRecorder: could not write %s (%s)"
				% [path, error_string(FileAccess.get_open_error())])
		return false
	f.store_line(",".join(_columns.map(func(c: String) -> String: return _escape(c))))
	for r in rows:
		var cells: Array = []
		for col in _columns:
			cells.append(_escape(_stringify((r as Dictionary).get(col, ""))))
		f.store_line(",".join(cells))
	f.close()
	return true


func save_json(path: String) -> bool:
	_ensure_dir(path)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("MetricsRecorder: could not write %s" % path)
		return false
	f.store_string(JSON.stringify(rows, "  "))
	f.close()
	return true


## Saves an arbitrary array of dictionaries (convergence curves, summary
## per stage, genome...).
static func save_rows(path: String, data: Variant) -> bool:
	_ensure_dir_static(path)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("MetricsRecorder: could not write %s" % path)
		return false
	f.store_string(JSON.stringify(data, "  "))
	f.close()
	return true


static func save_text(path: String, text: String) -> bool:
	_ensure_dir_static(path)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("MetricsRecorder: could not write %s" % path)
		return false
	f.store_string(text)
	f.close()
	return true


func _ensure_dir(path: String) -> void:
	_ensure_dir_static(path)


static func _ensure_dir_static(path: String) -> void:
	var dir := path.get_base_dir()
	if dir != "" and not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)


static func _stringify(value: Variant) -> String:
	match typeof(value):
		TYPE_FLOAT:
			# 4 decimals: enough for the metrics and it keeps the CSV from
			# filling with floating-point noise.
			return "%.4f" % (value as float)
		TYPE_DICTIONARY, TYPE_ARRAY:
			return JSON.stringify(value)
		TYPE_BOOL:
			return "true" if value else "false"
		_:
			return str(value)


static func _escape(text: String) -> String:
	if text.contains(",") or text.contains("\"") or text.contains("\n"):
		return "\"%s\"" % text.replace("\"", "\"\"")
	return text
