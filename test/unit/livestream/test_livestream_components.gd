extends GutTest

const COVERED_SCRIPTS: Array[String] = [
	"res://script/livestream/DanmakuLabel.gd",
	"res://script/livestream/GiftEffect.gd",
	"res://script/livestream/resources/GiftCatalogResource.gd",
	"res://script/livestream/resources/GiftTypeResource.gd",
	"res://script/livestream/ScPanel.gd",
]

const ScPanelScene := preload("res://scene/prefab/ScPanel.tscn")


func test_danmaku_label_setup_applies_text_color_and_start_position() -> void:
	var label: DanmakuLabel = autofree(DanmakuLabel.new())
	add_child_autoqfree(label)

	label.setup("hello", Color.CYAN, Vector2(640, 360))
	assert_eq(label.position.x, 640.0)
	await wait_seconds(0.05)

	assert_eq(label.text, "hello")
	assert_eq(label.modulate, Color.CYAN)
	assert_lt(label.position.x, 640.0)
	assert_between(label.position.y, 20.0, 320.0)


func test_gift_effect_scale_thresholds_and_fallback_texture() -> void:
	var effect: GiftEffect = autofree(GiftEffect.new())

	assert_eq(effect._get_target_scale(50), 1.5)
	assert_eq(effect._get_target_scale(200), 2.0)
	assert_eq(effect._get_target_scale(1000), 3.0)
	effect._load_texture("res://missing_gift_icon.svg")
	assert_not_null(effect.texture)


func test_gift_catalog_resource_indexes_gifts_by_id() -> void:
	var catalog: GiftCatalogResource = load("res://resources/livestream/gifts/default_gift_catalog.tres")
	var gifts := catalog.to_dictionary()

	assert_true(gifts.has("heart"))
	assert_eq(catalog.get_gift("heart").display_name, "小爱心")
	assert_has(catalog.get_gift_ids(), "rocket")


func test_sc_panel_setup_formats_labels_and_amount_color() -> void:
	var panel: ScPanel = ScPanelScene.instantiate()
	add_child_autoqfree(panel)
	await wait_seconds(0.01)

	panel.setup("Alice", "great stream", 500)

	assert_eq(panel._name_label.text, "￥500 | Alice")
	assert_eq(panel._content_label.text, "great stream")
	assert_eq(panel._get_bg_color(99), Color(0.1, 0.5, 0.8, 0.9))
	assert_eq(panel._get_bg_color(100), Color(0.8, 0.7, 0.1, 0.9))
	assert_eq(panel._get_bg_color(500), Color(0.9, 0.5, 0.1, 0.9))
	assert_eq(panel._get_bg_color(1000), Color(0.8, 0.2, 0.2, 0.9))
