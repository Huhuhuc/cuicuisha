extends SceneTree

const SOURCE_ROOT := "res://script"
const TEST_ROOT := "res://test"
const MIN_COVERAGE_PERCENT := 90.0


func _init() -> void:
	var source_files := _collect_files(SOURCE_ROOT, ".gd")
	var test_files := _collect_files(TEST_ROOT, ".gd")
	var covered := _collect_covered_sources(test_files, source_files)
	var coverage := 100.0 if source_files.is_empty() else float(covered.size()) / float(source_files.size()) * 100.0

	source_files.sort()
	covered.sort()

	print("Test source-file coverage: %.2f%% (%d/%d)" % [coverage, covered.size(), source_files.size()])
	var uncovered := source_files.filter(func(path: String) -> bool:
		return not covered.has(path)
	)
	if not uncovered.is_empty():
		print("Uncovered scripts:")
		for path: String in uncovered:
			print("  - %s" % path)

	if coverage < MIN_COVERAGE_PERCENT:
		printerr("Coverage below threshold: %.2f%% < %.2f%%" % [coverage, MIN_COVERAGE_PERCENT])
		quit(1)
	else:
		print("Coverage threshold satisfied: %.2f%% >= %.2f%%" % [coverage, MIN_COVERAGE_PERCENT])
		quit(0)


func _collect_files(root: String, suffix: String) -> Array[String]:
	var result: Array[String] = []
	_collect_files_recursive(root, suffix, result)
	return result


func _collect_files_recursive(path: String, suffix: String, result: Array[String]) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return

	for file_name: String in dir.get_files():
		if file_name.ends_with(suffix):
			result.append(path.path_join(file_name))

	for child_dir: String in dir.get_directories():
		_collect_files_recursive(path.path_join(child_dir), suffix, result)


func _collect_covered_sources(test_files: Array[String], source_files: Array[String]) -> Array[String]:
	var source_set := {}
	for path: String in source_files:
		source_set[path] = true

	var covered_set := {}
	var regex := RegEx.new()
	regex.compile("res://script/[A-Za-z0-9_./-]+\\.gd")

	for test_path: String in test_files:
		var text := FileAccess.get_file_as_string(test_path)
		for match_result: RegExMatch in regex.search_all(text):
			var source_path := match_result.get_string()
			if source_set.has(source_path):
				covered_set[source_path] = true

	var result: Array[String] = []
	for path: String in covered_set.keys():
		result.append(path)
	return result
