extends Node3D

class VirtualJoystick extends Control:
	signal joystick_changed(value: Vector2)
	var knob := Vector2.ZERO
	var active := false
	var touch_index := -1
	const OUTER_RADIUS := 66.0
	const INNER_RADIUS := 27.0
	func _ready() -> void:
		custom_minimum_size = Vector2(150, 150)
		mouse_filter = Control.MOUSE_FILTER_STOP
		queue_redraw()
	func _draw() -> void:
		var center := size * 0.5
		draw_circle(center, OUTER_RADIUS, Color(0.035, 0.055, 0.075, 0.58))
		draw_arc(center, OUTER_RADIUS, 0.0, TAU, 64, Color(0.72, 0.78, 0.82, 0.8), 3.0)
		draw_circle(center + knob * 48.0, INNER_RADIUS, Color(0.12, 0.42, 0.66, 0.92))
		draw_arc(center + knob * 48.0, INNER_RADIUS, 0.0, TAU, 48, Color(0.88, 0.94, 1.0, 0.95), 2.0)
	func _gui_input(event: InputEvent) -> void:
		if event is InputEventScreenTouch:
			if event.pressed and touch_index == -1:
				touch_index = event.index
				active = true
				_update_knob(event.position)
			elif not event.pressed and event.index == touch_index:
				_reset_joystick()
		elif event is InputEventScreenDrag and event.index == touch_index:
			_update_knob(event.position)
		elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			active = event.pressed
			if active:
				_update_knob(event.position)
			else:
				_reset_joystick()
		elif event is InputEventMouseMotion and active:
			_update_knob(event.position)
	func _update_knob(point: Vector2) -> void:
		var delta := (point - size * 0.5) / OUTER_RADIUS
		knob = delta.limit_length(1.0)
		joystick_changed.emit(Vector2(knob.x, knob.y))
		queue_redraw()
		accept_event()
	func _reset_joystick() -> void:
		active = false
		touch_index = -1
		knob = Vector2.ZERO
		joystick_changed.emit(Vector2.ZERO)
		queue_redraw()
		accept_event()


const BRICK_SIZE := Vector3(0.48, 0.22, 0.24)
const ROW_LENGTH := 8
const MAX_BRICKS := 80
const MISSION_TARGET := 20

var placed_bricks := 0
var brick_stock := 40
var mortar_stock := 40
var tool_is_mortar := true
var free_mode := true
var first_person := false
var mission_complete := false
var mortar_positions: Dictionary = {}
var occupied_positions: Dictionary = {}
var preview_mesh: MeshInstance3D
var player: CharacterBody3D
var camera_pivot: Node3D
var camera: Camera3D
var status_label: Label
var inventory_label: Label
var yaw := 0.0
var pitch := -0.18
var game_started := false
var joystick_vector := Vector2.ZERO
var game_hud: Control
var main_menu: Control
var loading_overlay: Control
var pause_menu: Control
var settings_menu: Control
var sun_light: DirectionalLight3D
var worker_arm_pivots: Array[Node3D] = []
var worker_bodies: Array[Node3D] = []
var worker_animation_time := 0.0
var demo_wall_timer := 0.0
var demo_wall_count := 0
var demo_wall_root: Node3D
var camera_sensitivity := 0.0025
var mixer_node: Node3D
var mixer_drum: MeshInstance3D
var mixer_running := false
var mixer_mix_time := 0.0
const MIX_BATCH_SECONDS := 8.0
const MIX_BATCH_OUTPUT := 12

func _ready() -> void:
	_build_world()
	_build_player()
	_build_build_preview()
	_build_ui()
	_update_ui()

func _build_world() -> void:
	sun_light = DirectionalLight3D.new()
	var sun := sun_light
	sun.rotation_degrees = Vector3(-55, -25, 0)
	sun.light_energy = 1.2
	add_child(sun)

	var ground := StaticBody3D.new()
	ground.name = "Ground"
	var ground_mesh := MeshInstance3D.new()
	var plane := BoxMesh.new()
	plane.size = Vector3(30, 0.2, 30)
	ground_mesh.mesh = plane
	var ground_mat := StandardMaterial3D.new()
	ground_mat.albedo_color = Color(0.38, 0.30, 0.20)
	ground_mesh.material_override = ground_mat
	ground.add_child(ground_mesh)
	var ground_shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = plane.size
	ground_shape.shape = box
	ground.add_child(ground_shape)
	ground.position.y = -0.1
	add_child(ground)

	var slab_body := StaticBody3D.new()
	slab_body.name = "Foundation"
	var slab := MeshInstance3D.new()
	var slab_mesh := BoxMesh.new()
	slab_mesh.size = Vector3(5.0, 0.18, 1.5)
	slab.mesh = slab_mesh
	var concrete := StandardMaterial3D.new()
	concrete.albedo_color = Color(0.48, 0.48, 0.45)
	slab.material_override = concrete
	slab_body.add_child(slab)
	var slab_collision := CollisionShape3D.new()
	var slab_shape := BoxShape3D.new()
	slab_shape.size = slab_mesh.size
	slab_collision.shape = slab_shape
	slab_body.add_child(slab_collision)
	slab_body.position = Vector3(0, 0.09, -3)
	add_child(slab_body)
	_build_environment()
	_build_workers()

func _build_player() -> void:
	player = CharacterBody3D.new()
	player.position = Vector3(0, 1.0, 2.5)
	add_child(player)

	var shape_node := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.32
	capsule.height = 1.7
	shape_node.shape = capsule
	player.add_child(shape_node)

	camera_pivot = Node3D.new()
	camera_pivot.position.y = 0.65
	player.add_child(camera_pivot)
	camera = Camera3D.new()
	camera.position = Vector3(0, 0.15, 3.2)
	camera.current = true
	camera_pivot.add_child(camera)

func _build_build_preview() -> void:
	var preview := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = BRICK_SIZE
	preview.mesh = mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.2, 0.9, 0.35, 0.38)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	preview.material_override = material
	preview.visible = false
	preview_mesh = preview
	add_child(preview)

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.name = "Interface"
	add_child(layer)
	game_hud = Control.new()
	game_hud.name = "HUD"
	game_hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	game_hud.mouse_filter = Control.MOUSE_FILTER_PASS
	layer.add_child(game_hud)
	var info_panel := PanelContainer.new()
	info_panel.position = Vector2(18, 18)
	info_panel.custom_minimum_size = Vector2(300, 82)
	game_hud.add_child(info_panel)
	var info_column := VBoxContainer.new()
	info_column.add_theme_constant_override("separation", 3)
	info_panel.add_child(info_column)
	status_label = Label.new()
	status_label.add_theme_font_size_override("font_size", 17)
	info_column.add_child(status_label)
	inventory_label = Label.new()
	inventory_label.add_theme_font_size_override("font_size", 14)
	info_column.add_child(inventory_label)

	var joystick := VirtualJoystick.new()
	joystick.name = "JoystickMovimento"
	joystick.anchor_left = 0.0
	joystick.anchor_top = 1.0
	joystick.anchor_right = 0.0
	joystick.anchor_bottom = 1.0
	joystick.offset_left = 24
	joystick.offset_top = -174
	joystick.offset_right = 174
	joystick.offset_bottom = -24
	joystick.joystick_changed.connect(_on_joystick_changed)
	game_hud.add_child(joystick)

	var actions_panel := PanelContainer.new()
	actions_panel.anchor_left = 1.0
	actions_panel.anchor_top = 1.0
	actions_panel.anchor_right = 1.0
	actions_panel.anchor_bottom = 1.0
	actions_panel.offset_left = -190
	actions_panel.offset_top = -360
	actions_panel.offset_right = -12
	actions_panel.offset_bottom = -12
	game_hud.add_child(actions_panel)
	var actions := VBoxContainer.new()
	actions.add_theme_constant_override("separation", 7)
	actions_panel.add_child(actions)
	_add_action_button(actions, "CONSTRUIR", _try_build)
	_add_action_button(actions, "REABASTECER", _refill_materials)
	_add_action_button(actions, "BETONEIRA", _toggle_mixer)
	_add_action_button(actions, "FERRAMENTA", _toggle_tool)
	_add_action_button(actions, "CÂMERA", _toggle_camera)
	_add_action_button(actions, "MODO", _toggle_mode)
	_add_action_button(actions, "PAUSAR", _toggle_pause)

	var look_hint := Label.new()
	look_hint.text = "ARRASTE O LADO DIREITO PARA OLHAR"
	look_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	look_hint.anchor_left = 0.5
	look_hint.anchor_top = 1.0
	look_hint.anchor_right = 0.5
	look_hint.anchor_bottom = 1.0
	look_hint.offset_left = -150
	look_hint.offset_top = -30
	look_hint.offset_right = 150
	look_hint.offset_bottom = -8
	look_hint.add_theme_font_size_override("font_size", 11)
	game_hud.add_child(look_hint)

	main_menu = Control.new()
	main_menu.name = "TelaInicial"
	main_menu.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(main_menu)
	var menu_bg := ColorRect.new()
	menu_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	menu_bg.color = Color(0.025, 0.045, 0.065, 0.97)
	main_menu.add_child(menu_bg)
	var menu_center := CenterContainer.new()
	menu_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	main_menu.add_child(menu_center)
	var menu_card := PanelContainer.new()
	menu_card.custom_minimum_size = Vector2(340, 390)
	menu_center.add_child(menu_card)
	var menu_column := VBoxContainer.new()
	menu_column.alignment = BoxContainer.ALIGNMENT_CENTER
	menu_column.add_theme_constant_override("separation", 14)
	menu_card.add_child(menu_column)
	var brand := Label.new()
	brand.text = "PEDREIRO"
	brand.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	brand.add_theme_font_size_override("font_size", 38)
	brand.add_theme_color_override("font_color", Color(0.95, 0.66, 0.20))
	menu_column.add_child(brand)
	var subtitle := Label.new()
	subtitle.text = "SIMULATOR"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_size_override("font_size", 24)
	menu_column.add_child(subtitle)
	var tagline := Label.new()
	tagline.text = "CONSTRUA. EVOLUA. DOMINE A OBRA."
	tagline.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tagline.add_theme_font_size_override("font_size", 11)
	tagline.add_theme_color_override("font_color", Color(0.70, 0.77, 0.82))
	menu_column.add_child(tagline)
	menu_column.add_child(HSeparator.new())
	var version_label := Label.new()
	version_label.text = "ACESSO AO CANTEIRO"
	version_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	version_label.add_theme_font_size_override("font_size", 13)
	menu_column.add_child(version_label)
	var start_button := Button.new()
	start_button.text = "INICIAR JOGO"
	start_button.custom_minimum_size = Vector2(260, 54)
	start_button.add_theme_font_size_override("font_size", 18)
	start_button.pressed.connect(_start_game)
	menu_column.add_child(start_button)
	var controls_label := Label.new()
	controls_label.text = "Use o joystick para andar e arraste a tela para olhar."
	controls_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	controls_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	controls_label.add_theme_font_size_override("font_size", 12)
	menu_column.add_child(controls_label)

	loading_overlay = Control.new()
	loading_overlay.name = "Carregamento"
	loading_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	loading_overlay.visible = false
	layer.add_child(loading_overlay)
	var loading_bg := ColorRect.new()
	loading_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	loading_bg.color = Color(0.02, 0.035, 0.05, 0.98)
	loading_overlay.add_child(loading_bg)
	var loading_center := CenterContainer.new()
	loading_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	loading_overlay.add_child(loading_center)
	var loading_column := VBoxContainer.new()
	loading_column.custom_minimum_size = Vector2(280, 100)
	loading_column.add_theme_constant_override("separation", 16)
	loading_center.add_child(loading_column)
	var loading_title := Label.new()
	loading_title.text = "PREPARANDO O CANTEIRO..."
	loading_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	loading_title.add_theme_font_size_override("font_size", 19)
	loading_column.add_child(loading_title)
	var loading_bar := ProgressBar.new()
	loading_bar.name = "LoadingProgress"
	loading_bar.custom_minimum_size = Vector2(280, 18)
	loading_bar.max_value = 100.0
	loading_bar.value = 0.0
	loading_bar.show_percentage = false
	loading_column.add_child(loading_bar)
	var loading_tip := Label.new()
	loading_tip.text = "Organizando ferramentas e materiais"
	loading_tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	loading_tip.add_theme_font_size_override("font_size", 12)
	loading_column.add_child(loading_tip)
	pause_menu = Control.new()
	pause_menu.name = "MenuPausa"
	pause_menu.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_menu.visible = false
	layer.add_child(pause_menu)
	var pause_bg := ColorRect.new()
	pause_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_bg.color = Color(0.015, 0.025, 0.04, 0.88)
	pause_menu.add_child(pause_bg)
	var pause_center := CenterContainer.new()
	pause_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_menu.add_child(pause_center)
	var pause_card := PanelContainer.new()
	pause_card.custom_minimum_size = Vector2(300, 270)
	pause_center.add_child(pause_card)
	var pause_column := VBoxContainer.new()
	pause_column.alignment = BoxContainer.ALIGNMENT_CENTER
	pause_column.add_theme_constant_override("separation", 12)
	pause_card.add_child(pause_column)
	var pause_title := Label.new()
	pause_title.text = "JOGO PAUSADO"
	pause_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pause_title.add_theme_font_size_override("font_size", 24)
	pause_column.add_child(pause_title)
	_add_action_button(pause_column, "CONTINUAR", _toggle_pause)
	_add_action_button(pause_column, "CONFIGURAÇÕES", _open_settings)
	_add_action_button(pause_column, "VOLTAR AO MENU", _return_to_menu)

	settings_menu = Control.new()
	settings_menu.name = "Configuracoes"
	settings_menu.set_anchors_preset(Control.PRESET_FULL_RECT)
	settings_menu.visible = false
	layer.add_child(settings_menu)
	var settings_bg := ColorRect.new()
	settings_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	settings_bg.color = Color(0.015, 0.025, 0.04, 0.94)
	settings_menu.add_child(settings_bg)
	var settings_center := CenterContainer.new()
	settings_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	settings_menu.add_child(settings_center)
	var settings_card := PanelContainer.new()
	settings_card.custom_minimum_size = Vector2(310, 290)
	settings_center.add_child(settings_card)
	var settings_column := VBoxContainer.new()
	settings_column.alignment = BoxContainer.ALIGNMENT_CENTER
	settings_column.add_theme_constant_override("separation", 12)
	settings_card.add_child(settings_column)
	var settings_title := Label.new()
	settings_title.text = "CONFIGURAÇÕES"
	settings_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	settings_title.add_theme_font_size_override("font_size", 22)
	settings_column.add_child(settings_title)
	var sensitivity_label := Label.new()
	sensitivity_label.text = "Sensibilidade da câmera"
	settings_column.add_child(sensitivity_label)
	var sensitivity_slider := HSlider.new()
	sensitivity_slider.name = "SensibilidadeCamera"
	sensitivity_slider.min_value = 0.001
	sensitivity_slider.max_value = 0.006
	sensitivity_slider.step = 0.0005
	sensitivity_slider.value = camera_sensitivity
	settings_column.add_child(sensitivity_slider)
	sensitivity_slider.value_changed.connect(_set_camera_sensitivity)
	var quality_label := Label.new()
	quality_label.text = "Qualidade gráfica"
	settings_column.add_child(quality_label)
	var quality_select := OptionButton.new()
	quality_select.name = "QualidadeGrafica"
	quality_select.add_item("Desempenho")
	quality_select.add_item("Equilibrado")
	quality_select.select(0)
	settings_column.add_child(quality_select)
	quality_select.item_selected.connect(_set_graphics_quality)
	_add_action_button(settings_column, "VOLTAR", _close_settings)
	game_hud.visible = false

func _open_settings() -> void:
	settings_menu.visible = true

func _close_settings() -> void:
	settings_menu.visible = false

func _set_camera_sensitivity(value: float) -> void:
	camera_sensitivity = value

func _set_graphics_quality(index: int) -> void:
	if sun_light != null:
		sun_light.shadow_enabled = index == 1

func _on_joystick_changed(value: Vector2) -> void:
	joystick_vector = value

func _start_game() -> void:
	if game_started:
		return
	main_menu.visible = false
	loading_overlay.visible = true
	var bar := loading_overlay.find_child("LoadingProgress", true, false) as ProgressBar
	if bar != null:
		bar.value = 0.0
		var tween := create_tween()
		tween.tween_property(bar, "value", 100.0, 0.9)
		await tween.finished
	else:
		await get_tree().create_timer(0.9).timeout
	loading_overlay.visible = false
	game_hud.visible = true
	game_started = true
	_update_ui()
	if not OS.has_feature("mobile"):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _toggle_pause() -> void:
	if not game_started and not pause_menu.visible:
		return
	var pausing := game_started
	game_started = not pausing
	pause_menu.visible = pausing
	if not OS.has_feature("mobile"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if pausing else Input.MOUSE_MODE_CAPTURED

func _return_to_menu() -> void:
	game_started = false
	pause_menu.visible = false
	settings_menu.visible = false
	game_hud.visible = false
	main_menu.visible = true
	if not OS.has_feature("mobile"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _add_hold_button(parent: Control, caption: String, action_name: String) -> void:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size = Vector2(48, 48)
	parent.add_child(button)
	if action_name != "":
		button.button_down.connect(_press_action.bind(action_name))
		button.button_up.connect(_release_action.bind(action_name))

func _add_action_button(parent: Control, caption: String, callback: Callable) -> void:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size = Vector2(126, 42)
	parent.add_child(button)
	button.pressed.connect(callback)

func _press_action(action_name: String) -> void:
	Input.action_press(action_name)

func _release_action(action_name: String) -> void:
	Input.action_release(action_name)

func _unhandled_input(event: InputEvent) -> void:
	if not game_started:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_rotate_view(event.relative)
	elif event is InputEventScreenDrag:
		_rotate_view(event.relative)
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_ESCAPE:
				_toggle_pause()
			KEY_R:
				_toggle_tool()
			KEY_C:
				_toggle_camera()
			KEY_TAB:
				_toggle_mode()
			KEY_E:
				_try_build()
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if not OS.has_feature("mobile"):
			_try_build()

func _rotate_view(relative: Vector2) -> void:
	yaw -= relative.x * camera_sensitivity
	pitch = clampf(pitch - relative.y * camera_sensitivity * 0.8, -1.1, 0.65)
	player.rotation.y = yaw
	camera_pivot.rotation.x = pitch

func _toggle_mixer() -> void:
	if mixer_node == null:
		status_label.text = "Betoneira indisponível."
		return
	if player.global_position.distance_to(mixer_node.global_position) > 3.5:
		status_label.text = "Chegue perto da betoneira para operá-la."
		return
	if mixer_running:
		mixer_running = false
		status_label.text = "Mistura interrompida. Nenhuma argamassa foi produzida."
		return
	if mortar_stock >= 40:
		status_label.text = "Estoque de argamassa cheio. Use o material antes de misturar."
		return
	mixer_mix_time = 0.0
	mixer_running = true
	status_label.text = "Betoneira ligada. Misturando argamassa..."

func _refill_materials() -> void:
	if player.global_position.distance_to(Vector3(6.2, 0.0, -2.6)) > 3.2:
		status_label.text = "Vá até o depósito para pegar materiais."
		return
	brick_stock = mini(brick_stock + 20, 40)
	mortar_stock = mini(mortar_stock + 20, 40)
	_update_ui()
	status_label.text = "Materiais reabastecidos no depósito."

func _toggle_tool() -> void:
	tool_is_mortar = not tool_is_mortar
	_update_ui()

func _toggle_camera() -> void:
	first_person = not first_person
	camera.position = Vector3(0, 0.15, 0.0) if first_person else Vector3(0, 0.15, 3.2)

func _toggle_mode() -> void:
	free_mode = not free_mode
	_update_ui()

func _process(delta: float) -> void:
	if game_started:
		_update_build_preview()
	worker_animation_time += delta
	if game_started and mixer_running and is_instance_valid(mixer_drum):
		mixer_drum.rotate_object_local(Vector3.UP, delta * 2.8)
		mixer_mix_time += delta
		if mixer_mix_time >= MIX_BATCH_SECONDS:
			var produced := mini(MIX_BATCH_OUTPUT, 40 - mortar_stock)
			mortar_stock += produced
			mixer_running = false
			mixer_mix_time = 0.0
			_update_ui()
			status_label.text = "Argamassa pronta! +%d unidades." % produced
	if game_started and demo_wall_count < 18:
		demo_wall_timer += delta
		if demo_wall_timer >= 1.25:
			demo_wall_timer = 0.0
			_add_demo_wall_brick()
	for i in range(worker_arm_pivots.size()):
		var arm := worker_arm_pivots[i]
		if is_instance_valid(arm):
			var cycle := worker_animation_time * (2.8 if i < 2 else 1.9) + float(i) * 1.7
			arm.rotation.z = sin(cycle) * (0.62 if i < 2 else 0.38)
			arm.rotation.x = cos(cycle * 0.7) * 0.16
	for i in range(worker_bodies.size()):
		var body := worker_bodies[i]
		if is_instance_valid(body):
			body.position.y = sin(worker_animation_time * 2.2 + float(i) * 1.5) * 0.035
			body.rotation.z = sin(worker_animation_time * 1.1 + float(i)) * 0.025

func _build_workers() -> void:
	# Trabalhadores visíveis no canteiro; braços animados para dar vida à obra.
	_create_worker(Vector3(-3.05, 0.0, -4.05), Color(0.12, 0.30, 0.62), Color(0.95, 0.68, 0.12), 0.0)
	_create_worker(Vector3(3.05, 0.0, -4.05), Color(0.82, 0.30, 0.12), Color(0.95, 0.68, 0.12), 1.7)
	demo_wall_root = Node3D.new()
	demo_wall_root.name = "Parede_Demonstracao_Em_Construcao"
	demo_wall_root.position = Vector3(0, 0.18, -4.85)
	add_child(demo_wall_root)
	_add_box(demo_wall_root, Vector3(5.0, 0.12, 0.42), Vector3(0, 0.06, 0), Color(0.48, 0.48, 0.45), "Base_Parede_Demo")

func _add_demo_wall_brick() -> void:
	if demo_wall_root == null:
		return
	var row := int(demo_wall_count / 6)
	var col := demo_wall_count % 6
	var offset := 0.0 if row % 2 == 0 else 0.34
	var x := -1.70 + float(col) * 0.68 + offset
	if x > 2.05:
		x -= 0.34
	var brick_color := [Color(0.62, 0.24, 0.14), Color(0.66, 0.27, 0.16), Color(0.58, 0.21, 0.12)][demo_wall_count % 3]
	var brick := _add_box(demo_wall_root, Vector3(0.64, 0.28, 0.34), Vector3(x, 0.20 + float(row) * 0.29, 0), brick_color, "Tijolo_Parede_Demo")
	brick.material_override = _make_material(brick_color)
	# Junta vertical de argamassa entre os tijolos, deixando o assentamento legível.
	if col < 5:
		_add_box(demo_wall_root, Vector3(0.035, 0.245, 0.355), Vector3(x + 0.322, 0.20 + float(row) * 0.29, 0), Color(0.57, 0.55, 0.50), "Junta_Vertical_Argamassa")
	# Junta horizontal aparece somente depois que a primeira fiada está completa.
	if col == 5 and row < 2:
		_add_box(demo_wall_root, Vector3(4.35, 0.035, 0.355), Vector3(0.0, 0.345 + float(row) * 0.29, 0), Color(0.57, 0.55, 0.50), "Junta_Horizontal_Argamassa")
	demo_wall_count += 1

func _create_worker(pos: Vector3, shirt_color: Color, helmet_color: Color, phase: float) -> void:
	var worker := Node3D.new()
	worker.name = "Trabalhador_Obra"
	worker.position = pos
	worker.rotation.y = PI if pos.x < 0.0 else 0.0
	add_child(worker)
	worker_bodies.append(worker)

	var shirt := MeshInstance3D.new()
	var torso_mesh := CapsuleMesh.new()
	torso_mesh.radius = 0.27
	torso_mesh.height = 0.92
	shirt.mesh = torso_mesh
	shirt.material_override = _make_material(shirt_color)
	shirt.position = Vector3(0, 1.12, 0)
	worker.add_child(shirt)

	var head := MeshInstance3D.new()
	var head_mesh := SphereMesh.new()
	head_mesh.radius = 0.19
	head_mesh.height = 0.38
	head.mesh = head_mesh
	head.material_override = _make_material(Color(0.68, 0.46, 0.32))
	head.position = Vector3(0, 1.82, 0)
	worker.add_child(head)

	var helmet := MeshInstance3D.new()
	var helmet_mesh := SphereMesh.new()
	helmet_mesh.radius = 0.22
	helmet_mesh.height = 0.16
	helmet.mesh = helmet_mesh
	helmet.material_override = _make_material(helmet_color)
	helmet.scale = Vector3(1.0, 0.55, 1.0)
	helmet.position = Vector3(0, 1.99, 0)
	worker.add_child(helmet)

	for side in [-1.0, 1.0]:
		var leg := MeshInstance3D.new()
		var leg_mesh := CylinderMesh.new()
		leg_mesh.top_radius = 0.085
		leg_mesh.bottom_radius = 0.10
		leg_mesh.height = 0.72
		leg.mesh = leg_mesh
		leg.material_override = _make_material(Color(0.16, 0.18, 0.20))
		leg.position = Vector3(side * 0.13, 0.38, 0)
		worker.add_child(leg)
		var boot := MeshInstance3D.new()
		var boot_mesh := BoxMesh.new()
		boot_mesh.size = Vector3(0.22, 0.14, 0.34)
		boot.mesh = boot_mesh
		boot.material_override = _make_material(Color(0.08, 0.075, 0.065))
		boot.position = Vector3(side * 0.13, 0.08, -0.055)
		worker.add_child(boot)

		var arm_pivot := Node3D.new()
		arm_pivot.position = Vector3(side * 0.29, 1.43, 0)
		worker.add_child(arm_pivot)
		var arm := MeshInstance3D.new()
		var arm_mesh := CylinderMesh.new()
		arm_mesh.top_radius = 0.075
		arm_mesh.bottom_radius = 0.09
		arm_mesh.height = 0.62
		arm.mesh = arm_mesh
		arm.material_override = _make_material(shirt_color.darkened(0.12))
		arm.position = Vector3(0, -0.28, 0)
		arm_pivot.add_child(arm)
		worker_arm_pivots.append(arm_pivot)
		if side > 0.0:
			var tool_handle := MeshInstance3D.new()
			var handle_mesh := CylinderMesh.new()
			handle_mesh.top_radius = 0.025
			handle_mesh.bottom_radius = 0.025
			handle_mesh.height = 0.85
			tool_handle.mesh = handle_mesh
			tool_handle.material_override = _make_material(Color(0.38, 0.23, 0.12))
			tool_handle.position = Vector3(0.10, -0.42, 0.04)
			arm_pivot.add_child(tool_handle)
			var tool_blade := MeshInstance3D.new()
			if pos.x < 0.0:
				var trowel_mesh := BoxMesh.new()
				trowel_mesh.size = Vector3(0.24, 0.045, 0.16)
				tool_blade.mesh = trowel_mesh
				tool_blade.position = Vector3(0.10, -0.70, 0.04)
			else:
				var shovel_mesh := BoxMesh.new()
				shovel_mesh.size = Vector3(0.20, 0.30, 0.055)
				tool_blade.mesh = shovel_mesh
				tool_blade.position = Vector3(0.10, -0.78, 0.04)
			tool_blade.material_override = _make_material(Color(0.48, 0.51, 0.53))
			arm_pivot.add_child(tool_blade)
	worker.rotation.y += phase * 0.05

func _get_build_target() -> Dictionary:
	var screen_center := get_viewport().get_visible_rect().size * 0.5
	var origin := camera.project_ray_origin(screen_center)
	var direction := camera.project_ray_normal(screen_center)
	var query := PhysicsRayQueryParameters3D.create(origin, origin + direction * 12.0)
	query.exclude = [player.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return {}

	var layer := 0
	var support := hit.collider as Node3D
	if support == get_node_or_null("Foundation"):
		layer = 0
	elif support is StaticBody3D and support.name == "Brick":
		if (hit.normal as Vector3).y < 0.65:
			return {}
		layer = int(round((support.position.y - 0.29) / BRICK_SIZE.y)) + 1
	else:
		return {}

	if layer > 12:
		return {}
	var point: Vector3 = hit.position
	var x := snappedf(point.x, BRICK_SIZE.x)
	var z := -3.0 + snappedf(point.z + 3.0, BRICK_SIZE.z)
	if absf(x) > 2.5 - BRICK_SIZE.x * 0.5 or absf(z + 3.0) > 0.75 - BRICK_SIZE.z * 0.5:
		return {}
	var y := 0.18 + BRICK_SIZE.y * 0.5 + BRICK_SIZE.y * layer
	var key := "%.2f:%.2f:%d" % [x, z, layer]
	return {"position": Vector3(x, y, z), "key": key, "layer": layer}

func _update_build_preview() -> void:
	if preview_mesh == null:
		return
	var target := _get_build_target()
	if target.is_empty():
		preview_mesh.visible = false
		return
	var key: String = target.key
	var valid := not occupied_positions.has(key)
	if not tool_is_mortar:
		valid = valid and mortar_positions.has(key)
	preview_mesh.visible = true
	preview_mesh.position = target.position
	var material := preview_mesh.material_override as StandardMaterial3D
	material.albedo_color = Color(0.2, 0.9, 0.35, 0.38) if valid else Color(0.95, 0.15, 0.12, 0.38)

func _physics_process(delta: float) -> void:
	if not game_started:
		return
	var input_dir := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if input_dir.length() < 0.05:
		input_dir = joystick_vector
	var direction := (player.transform.basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()
	if direction:
		player.velocity.x = direction.x * 4.0
		player.velocity.z = direction.z * 4.0
	else:
		player.velocity.x = move_toward(player.velocity.x, 0.0, 16.0 * delta)
		player.velocity.z = move_toward(player.velocity.z, 0.0, 16.0 * delta)
	if not player.is_on_floor():
		player.velocity.y -= 22.0 * delta
	else:
		player.velocity.y = 0.0
	player.move_and_slide()

func _try_build() -> void:
	if placed_bricks >= MAX_BRICKS:
		status_label.text = "Limite de construção desta etapa atingido."
		return
	if tool_is_mortar and mortar_stock <= 0:
		status_label.text = "Sem argamassa. Reabasteça no depósito."
		return
	if not tool_is_mortar and brick_stock <= 0:
		status_label.text = "Sem tijolos. Reabasteça no depósito."
		return
	var target := _get_build_target()
	if target.is_empty():
		status_label.text = "Mire na superfície da fundação para construir."
		return
	var key: String = target.key
	var pos: Vector3 = target.position
	if occupied_positions.has(key):
		status_label.text = "Esse espaço já está ocupado."
		return
	if tool_is_mortar:
		mortar_stock -= 1
		mortar_positions[key] = true
		_spawn_mortar(Vector3(pos.x, pos.y - BRICK_SIZE.y * 0.5 + 0.018, pos.z))
		tool_is_mortar = false
		status_label.text = "Argamassa aplicada no local. Assente o tijolo."
	else:
		if not mortar_positions.has(key):
			status_label.text = "Aplique argamassa neste local primeiro."
			return
		brick_stock -= 1
		_spawn_brick(pos)
		mortar_positions.erase(key)
		occupied_positions[key] = true
		placed_bricks += 1
		tool_is_mortar = true
		if not free_mode and placed_bricks >= MISSION_TARGET:
			mission_complete = true
	_update_ui()

func _spawn_brick(pos: Vector3) -> void:
	var body := StaticBody3D.new()
	body.name = "Brick"
	var mesh_node := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = BRICK_SIZE
	mesh_node.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.62, 0.24, 0.13)
	mesh_node.material_override = mat
	body.add_child(mesh_node)
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = BRICK_SIZE
	collision.shape = shape
	body.add_child(collision)
	body.position = pos
	add_child(body)

func _spawn_mortar(pos: Vector3) -> void:
	var mesh_node := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(BRICK_SIZE.x * 0.92, 0.035, BRICK_SIZE.z * 0.92)
	mesh_node.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.55, 0.53, 0.48)
	mesh_node.material_override = mat
	mesh_node.position = pos
	add_child(mesh_node)

func _update_ui() -> void:
	if status_label == null:
		return
	if mission_complete:
		status_label.text = "MISSÃO CONCLUÍDA: 20 tijolos!"
	elif free_mode:
		status_label.text = "Modo livre | " + ("Argamassa" if tool_is_mortar else "Tijolo")
	else:
		status_label.text = "Missão: %d/%d | %s" % [mini(placed_bricks, MISSION_TARGET), MISSION_TARGET, "Argamassa" if tool_is_mortar else "Tijolo"]
	inventory_label.text = "Assentados: %d | Tijolos: %d | Argamassa: %d" % [placed_bricks, brick_stock, mortar_stock]


func _make_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.9
	return material

func _add_box(parent: Node3D, box_size: Vector3, pos: Vector3, color: Color, object_name: String) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = object_name
	var mesh := BoxMesh.new()
	mesh.size = box_size
	node.mesh = mesh
	node.material_override = _make_material(color)
	node.position = pos
	parent.add_child(node)
	return node

func _add_collision_box(parent: Node3D, box_size: Vector3, pos: Vector3, object_name: String) -> void:
	var body := StaticBody3D.new()
	body.name = object_name
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = box_size
	collision.shape = shape
	body.add_child(collision)
	body.position = pos
	parent.add_child(body)

func _add_cylinder(parent: Node3D, radius: float, height: float, pos: Vector3, color: Color, object_name: String) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = object_name
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	node.mesh = mesh
	node.material_override = _make_material(color)
	node.position = pos
	parent.add_child(node)
	return node

func _build_environment() -> void:
	_add_box(self, Vector3(29.0, 0.12, 5.2), Vector3(0, 0.015, -9.0), Color(0.105, 0.115, 0.13), "Rua_Asfaltada")
	for mark_x in range(-12, 13, 4):
		_add_box(self, Vector3(1.8, 0.025, 0.12), Vector3(float(mark_x), 0.085, -9.0), Color(0.92, 0.88, 0.68), "Faixa_Central")
	for side_z in [-5.95, -12.05]:
		_add_box(self, Vector3(29.0, 0.22, 1.0), Vector3(0, 0.11, side_z), Color(0.58, 0.59, 0.56), "Calcada")
		var curb_z := side_z + (0.58 if side_z < -9.0 else -0.58)
		_add_box(self, Vector3(29.0, 0.24, 0.16), Vector3(0, 0.12, curb_z), Color(0.72, 0.72, 0.68), "Meio_Fio")
		for joint_x in range(-13, 14, 2):
			_add_box(self, Vector3(0.025, 0.012, 0.82), Vector3(float(joint_x), 0.226, side_z), Color(0.40, 0.41, 0.39), "Junta_Calcada")
	for pole_x in [-11.0, 0.0, 11.0]:
		var pole_z := -5.25
		_add_cylinder(self, 0.085, 5.4, Vector3(pole_x, 2.7, pole_z), Color(0.18, 0.20, 0.21), "Poste_Iluminacao")
		_add_box(self, Vector3(1.0, 0.075, 0.075), Vector3(pole_x + 0.42, 5.25, pole_z), Color(0.18, 0.20, 0.21), "Braco_Poste")
		_add_box(self, Vector3(0.42, 0.14, 0.28), Vector3(pole_x + 0.86, 5.16, pole_z), Color(0.95, 0.84, 0.55), "Luminaria")
	for tree_x in [-8.0, -3.5, 4.0, 8.0]:
		for tree_z in [-5.35, -12.65]:
			_add_box(self, Vector3(0.9, 0.12, 0.72), Vector3(tree_x, 0.08, tree_z), Color(0.28, 0.22, 0.15), "Canteiro")
			_add_cylinder(self, 0.16, 1.65, Vector3(tree_x, 0.95, tree_z), Color(0.30, 0.18, 0.10), "Tronco_Arvore")
			var crown := MeshInstance3D.new()
			crown.name = "Copa_Arvore"
			var crown_mesh := SphereMesh.new()
			crown_mesh.radius = 0.82
			crown_mesh.height = 1.55
			crown.mesh = crown_mesh
			crown.material_override = _make_material(Color(0.12, 0.34, 0.16))
			crown.position = Vector3(tree_x, 2.05, tree_z)
			add_child(crown)
	for bush_x in [-6.0, 2.0, 6.0]:
		var bush := MeshInstance3D.new()
		bush.name = "Arbusto"
		var bush_mesh := SphereMesh.new()
		bush_mesh.radius = 0.42
		bush_mesh.height = 0.65
		bush.mesh = bush_mesh
		bush.material_override = _make_material(Color(0.16, 0.38, 0.18))
		bush.position = Vector3(bush_x, 0.35, -5.35)
		add_child(bush)
	_build_parked_car(Vector3(-5.2, 0.0, -9.0))
	_build_delivery_truck(Vector3(5.4, 0.0, -9.0))
	_build_neighborhood()
	_build_worksite()

func _build_parked_car(pos: Vector3) -> void:
	var car := Node3D.new()
	car.name = "Carro_Estacionado"
	car.position = pos
	add_child(car)
	_add_box(car, Vector3(2.65, 0.68, 1.25), Vector3(0, 0.68, 0), Color(0.12, 0.28, 0.62), "Carroceria")
	_add_collision_box(car, Vector3(2.75, 1.45, 1.35), Vector3(0, 0.72, 0), "Colisao_Carro")
	_add_box(car, Vector3(1.48, 0.62, 1.08), Vector3(-0.12, 1.27, 0), Color(0.10, 0.16, 0.22), "Cabine")
	_add_box(car, Vector3(1.28, 0.42, 0.035), Vector3(-0.12, 1.30, -0.555), Color(0.24, 0.42, 0.52), "Para_Brisa")
	_add_box(car, Vector3(1.28, 0.42, 0.035), Vector3(-0.12, 1.30, 0.555), Color(0.24, 0.42, 0.52), "Vidro_Traseiro")
	for wheel_x in [-0.82, 0.88]:
		for wheel_z in [-0.65, 0.65]:
			var wheel := MeshInstance3D.new()
			wheel.name = "Pneu"
			var wheel_mesh := CylinderMesh.new()
			wheel_mesh.top_radius = 0.34
			wheel_mesh.bottom_radius = 0.34
			wheel_mesh.height = 0.18
			wheel.mesh = wheel_mesh
			wheel.rotation_degrees.z = 90
			wheel.material_override = _make_material(Color(0.035, 0.035, 0.04))
			wheel.position = Vector3(wheel_x, 0.36, wheel_z)
			car.add_child(wheel)
	for lamp_x in [-1.18, 1.18]:
		_add_box(car, Vector3(0.16, 0.18, 0.035), Vector3(lamp_x, 0.76, -0.64), Color(0.95, 0.88, 0.62), "Farol")
		_add_box(car, Vector3(0.16, 0.16, 0.035), Vector3(lamp_x, 0.76, 0.64), Color(0.72, 0.08, 0.06), "Lanterna")


func _build_neighborhood() -> void:
	_build_house(Vector3(-8.0, 0.0, -13.9), Color(0.82, 0.72, 0.56), Color(0.55, 0.20, 0.14), "Casa_Amarela")
	_build_house(Vector3(7.2, 0.0, -13.9), Color(0.72, 0.78, 0.78), Color(0.20, 0.30, 0.42), "Casa_Azul")
	# Muros baixos e portoes em frente as casas.
	for wall_x in [-11.2, -4.8, 4.0, 10.4]:
		_add_box(self, Vector3(0.18, 1.05, 0.18), Vector3(wall_x, 0.52, -12.35), Color(0.68, 0.66, 0.60), "Pilar_Muro")
	_add_box(self, Vector3(2.7, 0.85, 0.12), Vector3(-8.0, 0.43, -12.35), Color(0.22, 0.24, 0.25), "Portao_Metalico")
	_add_box(self, Vector3(2.7, 0.85, 0.12), Vector3(7.2, 0.43, -12.35), Color(0.22, 0.24, 0.25), "Portao_Metalico")

func _build_house(pos: Vector3, wall_color: Color, roof_color: Color, house_name: String) -> void:
	var house := Node3D.new()
	house.name = house_name
	house.position = pos
	add_child(house)
	# Corpo, platibanda e cobertura plana, comuns em casas urbanas brasileiras.
	_add_box(house, Vector3(5.8, 2.75, 3.35), Vector3(0, 1.38, 0), wall_color, "Paredes")
	_add_collision_box(house, Vector3(5.8, 2.75, 3.35), Vector3(0, 1.38, 0), "Colisao_Casa")
	_add_box(house, Vector3(6.05, 0.22, 3.58), Vector3(0, 2.86, 0), Color(0.82, 0.81, 0.76), "Laje_Cobertura")
	_add_box(house, Vector3(6.15, 0.18, 3.68), Vector3(0, 3.05, 0), roof_color, "Platibanda")
	# Fachada voltada para a rua.
	_add_box(house, Vector3(1.05, 2.15, 0.10), Vector3(-1.55, 1.08, 1.73), Color(0.28, 0.16, 0.10), "Porta_Entrada")
	_add_box(house, Vector3(0.88, 1.05, 0.08), Vector3(0.25, 1.72, 1.73), Color(0.18, 0.40, 0.52), "Janela_Esquerda")
	_add_box(house, Vector3(0.88, 1.05, 0.08), Vector3(2.0, 1.72, 1.73), Color(0.18, 0.40, 0.52), "Janela_Direita")
	_add_box(house, Vector3(1.08, 0.10, 0.16), Vector3(0.25, 2.30, 1.78), Color(0.90, 0.88, 0.82), "Peitoril_Janela")
	_add_box(house, Vector3(1.08, 0.10, 0.16), Vector3(2.0, 2.30, 1.78), Color(0.90, 0.88, 0.82), "Peitoril_Janela")
	_add_box(house, Vector3(1.22, 0.14, 0.42), Vector3(-1.55, 2.22, 1.86), roof_color, "Marquise")
	# Molduras simples para dar profundidade as aberturas.
	for window_x in [0.25, 2.0]:
		_add_box(house, Vector3(0.08, 1.15, 0.12), Vector3(window_x - 0.48, 1.72, 1.78), Color(0.90, 0.88, 0.82), "Moldura_Janela")
		_add_box(house, Vector3(0.08, 1.15, 0.12), Vector3(window_x + 0.48, 1.72, 1.78), Color(0.90, 0.88, 0.82), "Moldura_Janela")
	_add_box(house, Vector3(0.12, 1.0, 0.08), Vector3(0.25, 1.72, 1.82), Color(0.78, 0.80, 0.78), "Divisoria_Janela")
	_add_box(house, Vector3(0.12, 1.0, 0.08), Vector3(2.0, 1.72, 1.82), Color(0.78, 0.80, 0.78), "Divisoria_Janela")


func _build_worksite() -> void:
	# Área organizada de materiais ao lado da fundação, sem bloquear a área de assentamento.
	var yard := Node3D.new()
	yard.name = "Deposito_Obra"
	yard.position = Vector3(6.2, 0.0, -2.6)
	add_child(yard)
	_add_box(yard, Vector3(4.6, 0.08, 3.8), Vector3(0, 0.04, 0), Color(0.48, 0.40, 0.29), "Base_Deposito")
	# Pilha de areia com volume irregular aproximado.
	var sand := MeshInstance3D.new()
	sand.name = "Pilha_Areia"
	var sand_mesh := SphereMesh.new()
	sand_mesh.radius = 1.0
	sand_mesh.height = 0.9
	sand.mesh = sand_mesh
	sand.scale = Vector3(1.45, 0.48, 0.92)
	sand.position = Vector3(-1.25, 0.34, -0.65)
	sand.material_override = _make_material(Color(0.72, 0.59, 0.36))
	yard.add_child(sand)
	# Sacos de cimento empilhados em duas camadas.
	for row in range(2):
		for bag in range(3):
			var sack := _add_box(yard, Vector3(0.72, 0.25, 0.38), Vector3(0.65 + float(bag) * 0.12, 0.16 + float(row) * 0.27, -1.15 + float(bag) * 0.42), Color(0.76, 0.73, 0.64), "Saco_Cimento")
			sack.rotation.y = deg_to_rad(-8.0 if row == 0 else 8.0)
	# Tijolos organizados sobre um pallet.
	_add_box(yard, Vector3(1.35, 0.12, 0.92), Vector3(0.95, 0.12, 0.72), Color(0.43, 0.27, 0.16), "Pallet_Madeira")
	for layer in range(3):
		for brick in range(4):
			var brick_mesh := _add_box(yard, Vector3(0.43, 0.18, 0.22), Vector3(0.48 + float(brick) * 0.31, 0.27 + float(layer) * 0.19, 0.40 + float(layer % 2) * 0.22), Color(0.60, 0.23, 0.13), "Tijolos_Estoque")
			brick_mesh.rotation.y = deg_to_rad(90.0 if layer % 2 == 1 else 0.0)
	# Tábuas e peças de madeira.
	for plank in range(4):
		var board := _add_box(yard, Vector3(1.45, 0.09, 0.16), Vector3(-0.95, 0.13 + float(plank) * 0.10, 1.15), Color(0.42, 0.25, 0.12), "Tabua_Madeira")
		board.rotation.y = deg_to_rad(-12.0)
	# Betoneira com tambor inclinado, estrutura, rodas e boca.
	var mixer := Node3D.new()
	mixer.name = "Betoneira"
	mixer.position = Vector3(2.45, 0.0, -0.45)
	yard.add_child(mixer)
	mixer_node = mixer
	_add_collision_box(mixer, Vector3(1.35, 1.55, 1.15), Vector3(0, 0.78, 0), "Colisao_Betoneira")
	var drum := _add_cylinder(mixer, 0.48, 0.95, Vector3(0, 0.98, 0), Color(0.82, 0.36, 0.08), "Tambor_Betoneira")
	drum.rotation.z = deg_to_rad(24.0)
	mixer_drum = drum
	_add_cylinder(mixer, 0.12, 0.95, Vector3(0, 0.85, 0), Color(0.20, 0.22, 0.22), "Eixo_Betoneira")
	_add_box(mixer, Vector3(0.12, 0.78, 0.12), Vector3(-0.35, 0.42, 0), Color(0.18, 0.20, 0.20), "Perna_Betoneira")
	_add_box(mixer, Vector3(0.12, 0.78, 0.12), Vector3(0.35, 0.42, 0), Color(0.18, 0.20, 0.20), "Perna_Betoneira")
	_add_cylinder(mixer, 0.28, 0.12, Vector3(-0.58, 0.25, 0), Color(0.08, 0.08, 0.08), "Roda_Betoneira")
	# Carrinho de mão.
	var wheelbarrow := Node3D.new()
	wheelbarrow.name = "Carrinho_Mao"
	wheelbarrow.position = Vector3(-1.65, 0.0, 1.2)
	yard.add_child(wheelbarrow)
	_add_box(wheelbarrow, Vector3(0.72, 0.28, 0.62), Vector3(0, 0.72, 0), Color(0.42, 0.48, 0.50), "Bacia_Carrinho")
	_add_box(wheelbarrow, Vector3(0.10, 0.08, 0.85), Vector3(0, 0.43, 0.48), Color(0.32, 0.22, 0.12), "Bracos_Carrinho")
	_add_cylinder(wheelbarrow, 0.22, 0.14, Vector3(0, 0.23, -0.43), Color(0.07, 0.07, 0.07), "Roda_Carrinho")
	# Pá encostada na lateral do depósito.
	var shovel := Node3D.new()
	shovel.name = "Pa"
	shovel.position = Vector3(-2.05, 0.0, -1.35)
	shovel.rotation.z = deg_to_rad(-18.0)
	yard.add_child(shovel)
	_add_cylinder(shovel, 0.035, 1.25, Vector3(0, 0.72, 0), Color(0.38, 0.24, 0.12), "Cabo_Pa")
	_add_box(shovel, Vector3(0.25, 0.32, 0.06), Vector3(0, 0.08, 0), Color(0.42, 0.45, 0.46), "Lam ina_Pa")

func _build_delivery_truck(pos: Vector3) -> void:
	var truck := Node3D.new()
	truck.name = "Caminhao_Materiais"
	truck.position = pos
	add_child(truck)
	_add_box(truck, Vector3(2.15, 0.82, 1.25), Vector3(0.25, 0.72, 0), Color(0.83, 0.80, 0.68), "Carroceria_Caminhao")
	_add_collision_box(truck, Vector3(3.35, 1.65, 1.45), Vector3(-0.15, 0.82, 0), "Colisao_Caminhao")
	_add_box(truck, Vector3(1.05, 1.15, 1.18), Vector3(-1.05, 0.88, 0), Color(0.82, 0.78, 0.64), "Cabine_Caminhao")
	_add_box(truck, Vector3(0.68, 0.52, 0.035), Vector3(-1.05, 1.08, -0.61), Color(0.22, 0.39, 0.48), "Parabrisa_Caminhao")
	_add_box(truck, Vector3(0.68, 0.52, 0.035), Vector3(-1.05, 1.08, 0.61), Color(0.22, 0.39, 0.48), "Vidro_Caminhao")
	for wheel_x in [-1.0, 0.95]:
		for wheel_z in [-0.67, 0.67]:
			var tire := _add_cylinder(truck, 0.31, 0.18, Vector3(wheel_x, 0.32, wheel_z), Color(0.035, 0.035, 0.04), "Pneu_Caminhao")
			tire.rotation_degrees.z = 90.0
