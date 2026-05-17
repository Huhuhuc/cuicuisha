@tool
class_name FanProfileManager
extends Node

## FanProfile 生命周期管理器。
## 管理所有 FanProfileCharacter 实例，包括静态加载和动态生成。

const AudienceModelSelectorScript := preload("res://script/audience/AudienceModelSelector.gd")
const FAN_PROFILE_DIRECTORY: String = "res://resources/audience/fans"
const DEFAULT_GROUP_ID: String = "dialogue_fans"

signal audience_result_ready(result: AudienceEventResult)

@export var fan_profiles: Array[FanProfileResource] = []
@export var auto_load_on_ready: bool = true
@export_tool_button("Create Fan Profile", "Add") var _create_fan_action: Callable = _on_create_fan_profile

var characters: Dictionary = {}
var group_online_counts: Dictionary = {}
var group_active_counts: Dictionary = {}
var _archived_dynamic_profiles: Array[FanProfileResource] = []
var _core_fan_scorer: CoreFanScorer = CoreFanScorer.new()
var _dynamic_id_counter: int = 0


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	if auto_load_on_ready and characters.is_empty():
		load_profiles()


func load_profiles() -> void:
	for child: Node in get_children():
		remove_child(child)
		child.queue_free()
	characters.clear()
	group_online_counts.clear()
	group_active_counts.clear()
	for profile: FanProfileResource in fan_profiles:
		if profile == null or profile.fan_id.strip_edges().is_empty():
			continue
		_register_profile(profile)
	recalculate_group_counts()


func get_character(fan_id: String) -> FanProfileCharacter:
	return characters.get(fan_id, null)


func get_online_fans(group_id: String = "") -> Array[FanProfileCharacter]:
	var result: Array[FanProfileCharacter] = []
	for character: FanProfileCharacter in characters.values():
		if character.online_status == FanProfileCharacter.OnlineStatus.OFFLINE:
			continue
		if group_id != "" and character.primary_group_id != group_id:
			continue
		result.append(character)
	return result


func get_active_fans(group_id: String = "") -> Array[FanProfileCharacter]:
	var result: Array[FanProfileCharacter] = []
	for character: FanProfileCharacter in characters.values():
		if character.online_status != FanProfileCharacter.OnlineStatus.ACTIVE:
			continue
		if group_id != "" and character.primary_group_id != group_id:
			continue
		result.append(character)
	return result


func get_groups_with_online_fans() -> Array[String]:
	var groups: Array[String] = []
	for group_id: String in group_online_counts.keys():
		if int(group_online_counts[group_id]) > 0:
			groups.append(group_id)
	return groups


func select_candidates(max_count: int, group_id: String = "") -> Array[FanProfileCharacter]:
	var active_fans := get_active_fans(group_id)
	active_fans.sort_custom(func(a: FanProfileCharacter, b: FanProfileCharacter) -> bool:
		return a.core_fan_score > b.core_fan_score
	)
	if max_count < active_fans.size():
		return active_fans.slice(0, max_count)
	return active_fans


func submit_to_fan(fan_id: String, event: AudienceEvent, budget_labels: Dictionary, priority: int = -1) -> void:
	var character := get_character(fan_id)
	if character == null:
		push_warning("未找到粉丝档案: %s" % fan_id)
		return
	character.submit_audience_event(event, budget_labels, priority)


func add_dynamic_fan(profile: FanProfileResource) -> FanProfileCharacter:
	if profile.fan_id.strip_edges().is_empty():
		_dynamic_id_counter += 1
		profile.fan_id = "dynamic_%03d" % _dynamic_id_counter
	profile.profile_persistence = FanProfileResource.Persistence.SESSION_ONLY
	profile.online_status = "active"
	var character := _register_profile(profile)
	character.enter_stream(Time.get_ticks_msec() / 1000.0, true)
	recalculate_group_counts()
	return character


func load_archived_fans(path: String) -> void:
	if path.strip_edges().is_empty() or not FileAccess.file_exists(path):
		return
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_warning("无法读取粉丝档案存档: %s" % path)
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if not (parsed is Array):
		push_warning("粉丝档案存档格式不是数组: %s" % path)
		return
	for item: Variant in parsed:
		if not (item is Dictionary):
			continue
		var profile := _profile_from_archive(item)
		if profile.fan_id.strip_edges().is_empty() or characters.has(profile.fan_id):
			continue
		_archived_dynamic_profiles.append(profile)
		_register_profile(profile)
	recalculate_group_counts()


func archive_persistent_fans(path: String) -> void:
	var archive: Array[Dictionary] = []
	for character: FanProfileCharacter in characters.values():
		if character.profile_persistence != FanProfileResource.Persistence.PERSISTENT:
			continue
		if not character.fan_id.begins_with("dynamic_"):
			continue
		archive.append({
			"fan_id": character.fan_id,
			"display_name": character.display_name,
			"primary_group_id": character.primary_group_id,
			"persona_prompt": character.persona_prompt,
			"speech_style": character.speech_style,
			"relationship_to_anchor": character.relationship_to_anchor,
			"memory_summary": character.memory_summary,
			"group_affinities": character.group_affinities,
			"anchor_loyalty": character.anchor_loyalty,
			"anchor_affinity": character.anchor_affinity,
			"chat_influence": character.chat_influence,
			"recognition_need": character.recognition_need,
			"recent_activity": character.recent_activity,
			"online_status": "offline",
		})
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_warning("无法写入粉丝档案存档: %s" % path)
		return
	file.store_string(JSON.stringify(archive, "\t"))


func update_core_fan_statuses(now_seconds: float) -> void:
	for character: FanProfileCharacter in characters.values():
		character.update_core_fan_status(_core_fan_scorer, now_seconds)


## 清理本场临时粉丝，保留静态和已升级为 persistent 的动态粉丝。
func clear_session_only_fans() -> void:
	var ids_to_remove: Array[String] = []
	for character: FanProfileCharacter in characters.values():
		if character.profile_persistence == FanProfileResource.Persistence.SESSION_ONLY:
			ids_to_remove.append(character.fan_id)
	for fan_id: String in ids_to_remove:
		var character := characters.get(fan_id) as FanProfileCharacter
		characters.erase(fan_id)
		if character != null:
			remove_child(character)
			character.queue_free()
	recalculate_group_counts()


func recalculate_group_counts() -> void:
	group_online_counts.clear()
	group_active_counts.clear()
	for character: FanProfileCharacter in characters.values():
		if character.online_status == FanProfileCharacter.OnlineStatus.OFFLINE:
			continue
		var group_id := character.primary_group_id
		if group_id.is_empty():
			continue
		group_online_counts[group_id] = int(group_online_counts.get(group_id, 0)) + 1
		if character.online_status == FanProfileCharacter.OnlineStatus.ACTIVE:
			group_active_counts[group_id] = int(group_active_counts.get(group_id, 0)) + 1


func _on_character_result_ready(result: AudienceEventResult) -> void:
	recalculate_group_counts()
	audience_result_ready.emit(result)


## 编辑器按钮回调：创建模板 FanProfileResource，保存为 .tres，并追加到 fan_profiles。
func _on_create_fan_profile() -> void:
	if not Engine.is_editor_hint():
		return
	var index := _find_next_fan_index()
	var profile := _build_template_fan_profile(index)
	var save_path := "%s/%s.tres" % [FAN_PROFILE_DIRECTORY, profile.fan_id]
	var err := _ensure_profile_directory()
	if err != OK:
		push_error("FanProfileManager: 无法创建目录 %s (error %d)" % [FAN_PROFILE_DIRECTORY, err])
		return
	err = ResourceSaver.save(profile, save_path, ResourceSaver.FLAG_CHANGE_PATH)
	if err != OK:
		push_error("FanProfileManager: 保存失败 %s (error %d)" % [save_path, err])
		return
	var updated_profiles: Array[FanProfileResource] = fan_profiles.duplicate()
	updated_profiles.append(profile)
	fan_profiles = updated_profiles
	_notify_editor_profile_created()
	print("FanProfileManager: 已创建 %s" % save_path)


## 构建新粉丝模板资源，填入可直接编辑的默认值。
func _build_template_fan_profile(index: int) -> FanProfileResource:
	var profile := FanProfileResource.new()
	profile.fan_id = "fan_%03d" % index
	profile.display_name = "新粉丝%03d" % index
	profile.profile_persistence = FanProfileResource.Persistence.PERSISTENT
	profile.primary_group_id = DEFAULT_GROUP_ID
	profile.persona_prompt = "一个刚开始熟悉主播的新观众。"
	profile.speech_style = "短句、自然、偶尔接梗。"
	profile.relationship_to_anchor = "新关注的路人粉，正在建立对主播的印象。"
	profile.memory_summary = ""
	profile.group_affinities = {DEFAULT_GROUP_ID: 0.8, "meme_fans": 0.2}
	profile.online_status = "offline"
	return profile


## 查找下一个可用 fan_XXX 编号，同时检查 Inspector 数组和资源目录，避免覆盖现有资源。
func _find_next_fan_index() -> int:
	var used_indices: Dictionary = {}
	for profile: FanProfileResource in fan_profiles:
		if profile == null:
			continue
		var parsed := _parse_fan_index(profile.fan_id)
		if parsed > 0:
			used_indices[parsed] = true
	var dir := DirAccess.open(FAN_PROFILE_DIRECTORY)
	if dir != null:
		for file_name: String in dir.get_files():
			if not file_name.ends_with(".tres"):
				continue
			var parsed := _parse_fan_index(file_name.get_basename())
			if parsed > 0:
				used_indices[parsed] = true
	var index := 1
	while used_indices.has(index):
		index += 1
	return index


## 从 fan_XXX 字符串中解析编号，失败时返回 0。
func _parse_fan_index(value: String) -> int:
	if not value.begins_with("fan_"):
		return 0
	var digits := value.trim_prefix("fan_")
	if not digits.is_valid_int():
		return 0
	return int(digits)


## 确保粉丝资源目录存在。
func _ensure_profile_directory() -> Error:
	if DirAccess.dir_exists_absolute(FAN_PROFILE_DIRECTORY):
		return OK
	var parent := DirAccess.open("res://resources/audience")
	if parent == null:
		return ERR_CANT_OPEN
	return parent.make_dir_recursive("fans")


## 刷新 Inspector 和文件系统面板，并标记当前场景需要保存。
func _notify_editor_profile_created() -> void:
	notify_property_list_changed()
	if not Engine.is_editor_hint() or not Engine.has_singleton("EditorInterface"):
		return
	var editor_interface: Object = Engine.get_singleton("EditorInterface")
	if editor_interface == null:
		return
	editor_interface.call_deferred("mark_scene_as_unsaved")
	var editor_filesystem: Object = editor_interface.call("get_resource_filesystem")
	if editor_filesystem != null:
		editor_filesystem.call_deferred("scan")


func _register_profile(profile: FanProfileResource) -> FanProfileCharacter:
	var character := FanProfileCharacter.new()
	character.load_from_resource(profile)
	character.name = profile.display_name.strip_edges() if not profile.display_name.strip_edges().is_empty() else profile.fan_id
	AudienceModelSelectorScript.apply_to_character(character, profile.min_performance_level)
	add_child(character)
	character.audience_result_ready.connect(_on_character_result_ready)
	characters[profile.fan_id] = character
	return character


func _profile_from_archive(data: Dictionary) -> FanProfileResource:
	var profile := FanProfileResource.new()
	profile.fan_id = str(data.get("fan_id", ""))
	profile.display_name = str(data.get("display_name", ""))
	profile.profile_persistence = FanProfileResource.Persistence.PERSISTENT
	profile.primary_group_id = str(data.get("primary_group_id", ""))
	profile.persona_prompt = str(data.get("persona_prompt", ""))
	profile.speech_style = str(data.get("speech_style", ""))
	profile.relationship_to_anchor = str(data.get("relationship_to_anchor", ""))
	profile.memory_summary = str(data.get("memory_summary", ""))
	profile.group_affinities = data.get("group_affinities", {})
	profile.anchor_loyalty = float(data.get("anchor_loyalty", 0.3))
	profile.anchor_affinity = float(data.get("anchor_affinity", 0.2))
	profile.chat_influence = float(data.get("chat_influence", 0.3))
	profile.recognition_need = float(data.get("recognition_need", 0.3))
	profile.recent_activity = float(data.get("recent_activity", 0.3))
	profile.online_status = str(data.get("online_status", "offline"))
	return profile
