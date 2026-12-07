extends Control

#! import_p UControl

const UControl = preload("uid://cdo8rcof3ilt1") #! resolve UtilR.Nodes.UControl
const PluginButton = preload("uid://redtm8tuamgm") #! resolve UIPlugin.PluginButton
const TextViewer = preload("uid://pkyepa1hmp4") #! resolve ResourceView.TextViewer
const MaterialViewer = preload("uid://bmf1icbgkjsjx") #! resolve ResourceView.MaterialViewer
const SceneViewer = preload("uid://crni663ngyj7x") #! resolve ResourceView.SceneViewer
const AudioViewer = preload("uid://nr6x1hml6b41") #! resolve ResourceView.AudioViewer


const TEXT_FILE_TYPES = [
	"txt", "md", "cfg", "ini", "log", "json", "yml", "yaml", "toml", "xml", # std text types
	"gdsh", # editor console
	"gd", "cs", # script types too
	]

# Scenes and models wait for the Instance button unless their auto-instance option is on.
const SCENE_TYPES = ["tscn", "scn"]
const MODEL_TYPES = ["glb", "gltf", "fbx", "obj"]
const MODELS_OPTION = "Models"
## Offered as "Preview/Instance <option>". Root types match scenes of or inheriting them.
const AUTO_INSTANCE_OPTIONS = ["Node3D", "Control", MODELS_OPTION]

const TEXTURE_FILE_TYPES = [
	"CompressedTexture2D"
]

const MATERIAL_FILE_TYPES = [
	"StandardMaterial3D",
	"ORMMaterial3D",
	"ShaderMaterial",
]

# Untracked files (outside res, or .gdignore'd) have no editor type or import, so go by extension.
const IMAGE_EXTS = ["png", "jpg", "jpeg", "webp", "svg", "bmp", "tga", "exr", "hdr", "ktx", "dds"]

# Past these, selecting a file only offers a Load button. CodeEdit bogs down long before media does.
const MAX_AUTO_LOAD_BYTES = 64 * 1024 * 1024
const MAX_TEXT_BYTES = 4 * 1024 * 1024

enum Preview {NONE, TEXT, SCENE, MESH, TEXTURE, MATERIAL, AUDIO}

var _main_vbox:VBoxContainer
var _preview_vbox:VBoxContainer
var _details_vbox:DetailsPanel


var active_preview_path:String
var _file_size:int = -1

# content specific
var _text_preview:TextViewer
var _scene_preview:SceneViewer
var _pending_root_type:String
var _pending_kind:SceneViewer.Kind = SceneViewer.Kind.NONE
var _pending_is_model:bool
var _material_preview:MaterialViewer
var _texture_preview:TextureRect
var _audio_preview:AudioViewer

# Icon + note + one action: the Instance and Load prompts, and unpreviewable notes.
var _prompt:VBoxContainer
var _prompt_icon:TextureRect
var _prompt_note:Label
var _prompt_button:Button
var _prompt_action:Callable

# Session-only, per tab: never written to dock data.
var _auto_instance:Dictionary = {MODELS_OPTION: true}


func _ready() -> void:
	# for header

	clip_contents = true

	_main_vbox = VBoxContainer.new()
	add_child(_main_vbox)
	_main_vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_preview_vbox = VBoxContainer.new()
	_main_vbox.add_child(_preview_vbox)
	UControl.expand(_preview_vbox)

	_details_vbox = DetailsPanel.new()
	_main_vbox.add_child(_details_vbox)
	_details_vbox.close_button_pressed.connect(clear)

	_text_preview = TextViewer.new()
	_init_viewer(_text_preview)

	_material_preview = MaterialViewer.new()
	_init_viewer(_material_preview)

	_texture_preview = TextureRect.new()
	_init_viewer(_texture_preview)
	_texture_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED

	_audio_preview = AudioViewer.new()
	_init_viewer(_audio_preview)

	_scene_preview = SceneViewer.new()
	_init_viewer(_scene_preview)
	_scene_preview.activate_path_callable = FileSystemSingleton.activate_path
	_scene_preview.navigate_path_callable = FileSystemSingleton.navigate_to_path
	_scene_preview.tooltip_callable = FileSystemSingleton.get_custom_tooltip

	_prompt = VBoxContainer.new()
	_init_viewer(_prompt)
	_prompt_icon = TextureRect.new()
	_prompt.add_child(_prompt_icon)
	UControl.expand(_prompt_icon)
	_prompt_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_prompt_note = Label.new()
	_prompt.add_child(_prompt_note)
	_prompt_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var button_builder = PluginButton.new(&"", func(): _prompt_action.call())
	button_builder.theme_type_variation = &"" # not flat; it's the primary action here
	_prompt_button = button_builder.get_button()
	_prompt_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_prompt.add_child(_prompt_button)


func clear():
	hide()
	active_preview_path = ""
	_remove_current_viewer()

func _remove_current_viewer():
	if _preview_vbox.get_child_count() > 0:
		for c in _preview_vbox.get_children():
			_preview_vbox.remove_child(c)
	# Free the instanced scene and stop audio rather than keep them alive while detached.
	_scene_preview.clear()
	_audio_preview.clear()

func preview_file(path:String):
	if path == active_preview_path:
		return
	active_preview_path = path
	var is_dir = path.ends_with("/")
	_file_size = -1 if is_dir else _get_file_size(path)
	var file_type = "Folder" if is_dir else FileSystemSingleton.get_file_type_static(path)
	_details_vbox.set_file(path, file_type, _file_size)
	_remove_current_viewer()
	_get_viewer(path, file_type)


func is_auto_instance(option:String) -> bool:
	return _auto_instance.get(option, false)

func toggle_auto_instance(option:String) -> void:
	_auto_instance[option] = not is_auto_instance(option)
	# Enabling an option while its prompt is showing instances that file right away.
	if _prompt.is_inside_tree() and _prompt_action == _instance_pending_scene and _should_auto_instance():
		_instance_pending_scene()


func _get_viewer(path:String, file_type:String, force_load:=false):
	_texture_preview.modulate = Color.WHITE # reset if folder changed it
	var kind = _get_preview_kind(path, file_type)
	if kind == Preview.SCENE:
		_preview_scene(path)
		return
	if kind == Preview.NONE:
		var outside_scene = not path.begins_with("res://") and path.get_extension().to_lower() in SCENE_TYPES
		# Its ext_resources would resolve against this project, not the one it came from.
		_show_file_icon(path, "Outside project: not instanced." if outside_scene else "")
		return
	var limit = MAX_TEXT_BYTES if kind == Preview.TEXT else MAX_AUTO_LOAD_BYTES
	if not force_load and _file_size > limit:
		_show_prompt("Load (%s)" % String.humanize_size(_file_size), &"Load", _get_viewer.bind(path, file_type, true))
		return
	_remove_current_viewer() # the Load prompt, when called from it
	match kind:
		Preview.TEXT:
			_add_viewer(_text_preview)
			_text_preview.set_path(path)
		Preview.MESH:
			_add_viewer(_scene_preview)
			if not _scene_preview.show_3d([path]):
				_show_load_failed(path)
		Preview.TEXTURE:
			var texture = _load_texture(path)
			if texture == null:
				_show_load_failed(path)
				return
			_add_viewer(_texture_preview)
			_texture_preview.texture = texture
		Preview.MATERIAL:
			_add_viewer(_material_preview)
			_material_preview.set_material_path(path)
		Preview.AUDIO:
			_add_viewer(_audio_preview)
			_audio_preview.set_path(path)

func _get_preview_kind(path:String, file_type:String) -> Preview:
	var ext = path.get_extension().to_lower()
	if ext in TEXT_FILE_TYPES:
		return Preview.TEXT
	if ext in MODEL_TYPES or (path.begins_with("res://") and ext in SCENE_TYPES):
		return Preview.SCENE
	if not _is_tracked(path):
		if ext in IMAGE_EXTS:
			return Preview.TEXTURE
		if ext in AudioViewer.EXTERNAL_EXTENSIONS:
			return Preview.AUDIO
		return Preview.NONE
	if ClassDB.is_parent_class(file_type, "Mesh"):
		return Preview.MESH
	if file_type in TEXTURE_FILE_TYPES:
		return Preview.TEXTURE
	if file_type in MATERIAL_FILE_TYPES:
		return Preview.MATERIAL
	if ClassDB.is_parent_class(file_type, "AudioStream"):
		return Preview.AUDIO
	return Preview.NONE

func _preview_scene(path:String):
	_pending_is_model = path.get_extension().to_lower() in MODEL_TYPES
	if _pending_is_model:
		_pending_root_type = ""
		_pending_kind = SceneViewer.Kind.SCENE_3D
	else:
		_pending_root_type = SceneViewer.get_root_type(path)
		_pending_kind = SceneViewer.get_kind(_pending_root_type)
	if _should_auto_instance():
		_instance_pending_scene()
	else:
		_show_instance_prompt()

func _load_texture(path:String) -> Texture2D:
	if _is_tracked(path):
		return load(path) as Texture2D
	var image = Image.load_from_file(path)
	return ImageTexture.create_from_image(image) if image else null

func _show_file_icon(path:String, note:=""):
	if not note.is_empty():
		_show_prompt("", &"", Callable(), false, "", note)
		return
	_add_viewer(_texture_preview)
	if path.ends_with("/"):
		_texture_preview.texture = EditorInterface.get_editor_theme().get_icon(&"FolderBigThumb", &"EditorIcons")
		_texture_preview.modulate = FileSystemSingleton.get_instance().get_folder_color(path)
	else:
		_texture_preview.texture = EditorInterface.get_editor_theme().get_icon(&"FileBigThumb", &"EditorIcons")

func _show_load_failed(path:String):
	_remove_current_viewer()
	_show_file_icon(path, "Couldn't load .%s file." % path.get_extension())

func _add_viewer(control:Control):
	_preview_vbox.add_child(control)

func _instance_pending_scene():
	_remove_current_viewer()
	# Added first: the 2D view only instances while inside the tree.
	_add_viewer(_scene_preview)
	if not _scene_preview.show_scene(active_preview_path, _pending_kind):
		_show_load_failed(active_preview_path)

# Unpreviewable roots still get the button, disabled, so the root type explains why.
func _show_instance_prompt():
	var label = "Model" if _pending_is_model else _pending_root_type
	if label.is_empty():
		label = "Unknown" # binary .scn, or no root node found
	if _is_oversized():
		label += ", " + String.humanize_size(_file_size)
	var can_instance = _pending_kind != SceneViewer.Kind.NONE
	var tooltip = "" if can_instance else "%s roots can't be previewed." % label
	_show_prompt("Instance (%s)" % label, &"PackedScene", _instance_pending_scene, not can_instance, tooltip)

## No action hides the button, leaving the icon and note.
func _show_prompt(text:String, icon:StringName, action:Callable, disabled:=false, tooltip:="", note:=""):
	var editor_theme = EditorInterface.get_editor_theme()
	_prompt_icon.texture = editor_theme.get_icon(&"FileBigThumb", &"EditorIcons")
	_prompt_note.text = note
	_prompt_note.visible = not note.is_empty()
	_prompt_action = action
	_prompt_button.visible = action.is_valid()
	_prompt_button.text = text
	_prompt_button.icon = editor_theme.get_icon(icon, &"EditorIcons") if icon != &"" else null
	_prompt_button.disabled = disabled
	_prompt_button.tooltip_text = tooltip
	_add_viewer(_prompt)

# Oversized scenes and models always wait for the Instance button.
func _should_auto_instance() -> bool:
	if _pending_kind == SceneViewer.Kind.NONE or _is_oversized():
		return false
	if _pending_is_model:
		return is_auto_instance(MODELS_OPTION)
	for option in _auto_instance:
		if option != MODELS_OPTION and _auto_instance[option] and ClassDB.is_parent_class(_pending_root_type, option):
			return true
	return false

func _is_oversized() -> bool:
	return _file_size > MAX_AUTO_LOAD_BYTES

static func _is_tracked(path:String) -> bool:
	return path.begins_with("res://") and FileSystemSingleton.is_path_tracked(path)

static func _get_file_size(path:String) -> int:
	var file = FileAccess.open(path, FileAccess.READ)
	return file.get_length() if file else -1

class DetailsPanel extends VBoxContainer:

	var title_label:= Label.new()
	var file_type_label:= Label.new()
	var size_label:= Label.new()
	var modified_label:= Label.new()
	var close_button:Button
	signal close_button_pressed

	func _ready() -> void:
		add_child(HSeparator.new())
		var title_hbox = HBoxContainer.new()
		add_child(title_hbox)
		title_hbox.add_child(title_label)
		title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

		close_button = PluginButton.new("Close", func(): close_button_pressed.emit()).get_button()
		close_button.flat = true
		title_hbox.add_child(close_button)

		add_child(file_type_label)
		add_child(size_label)
		add_child(modified_label)

	## file_size < 0 (folders) hides the size row.
	func set_file(path:String, file_type:String, file_size:int):
		title_label.text = path.trim_suffix("/").get_file()

		# Untracked files (outside res, or ignored) have no editor type.
		if file_type.is_empty():
			file_type = "%s file" % path.get_extension()
		if not path.begins_with("res://"):
			file_type += " (outside project)"
		file_type_label.text = file_type

		size_label.visible = file_size >= 0
		if file_size >= 0:
			size_label.text = "Size: %s" % String.humanize_size(file_size)

		var mtime = Time.get_datetime_string_from_unix_time(FileAccess.get_modified_time(path), true)
		modified_label.text = "Modified: %s" % mtime
		modified_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

func _init_viewer(control:Control):
	UControl.expand(control)
	_preview_vbox.add_child(control)
	_preview_vbox.remove_child(control)
