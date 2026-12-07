@tool
extends RefCounted
## Adds items to the right-click menu of non-res paths (user://, absolute) in FileSystem tabs.
## Extend (with @tool) and override _get_options; instancing registers it once the singleton is ready.
## Held weakly by the singleton: keep a reference, drop it (or call unregister) to remove.
## Duck-typed throughout, so any bundled copy works with whichever singleton copy is live.

const _SELF = preload("res://addons/_lib/editor_filesystem/src/util/fs_context_menu_plugin.gd")
const PathHelper = UtilR.Nodes.PopupMenus.PathHelper
const Params = PathHelper.ParamKeys
const Options = UtilR.Nodes.PopupMenus.Options

const SETTING_DIR = &"plugin/filesystem_instances/context_menu_plugin_dir"
const DEFAULT_DIR = "res://addons/fi_context_plugins/"

const GET_OPTIONS_METHOD = &"_get_options"
const PRESSED_METHOD = &"_on_option_pressed"


func _init() -> void:
	# Bound to the script, not self, so a pending wait neither holds nor outlives the plugin.
	FileSystemSingleton.call_on_ready(Callable(_SELF, &"_register").bind(weakref(self)), false)

func unregister() -> void:
	var ins = FileSystemSingleton.get_instance()
	if is_instance_valid(ins) and ins.has_method(&"remove_context_menu_plugin"):
		ins.remove_context_menu_plugin(self)


## Return UtilR Options, or a Dictionary of menu path -> PathHelper.ParamKeys data. selected_paths
## is empty for a click on a folder's empty space; path is then that folder.
func _get_options(_path:String, _selected_paths:Array) -> Variant:
	return null

## Called for returned items that have no CALLABLE.
func _on_option_pressed(_menu_path:String, _path:String, _selected_paths:Array) -> void:
	pass


static func _register(ref:WeakRef) -> void:
	var plugin = ref.get_ref()
	var ins = FileSystemSingleton.get_instance()
	if plugin == null or not is_instance_valid(ins):
		return
	if ins.has_method(&"add_context_menu_plugin"): # an older singleton copy may be live
		ins.add_context_menu_plugin(plugin)


## Merges each plugin's items into `options` (a menu dict), after one separator. Existing keys win.
static func collect_options(options:Dictionary, plugins:Array, path:String, selected_paths:Array) -> void:
	var added_separator = false
	for plugin in plugins:
		if not is_instance_valid(plugin) or not plugin.has_method(GET_OPTIONS_METHOD):
			continue
		var items = plugin.call(GET_OPTIONS_METHOD, path, selected_paths)
		if items is Object and items.has_method(&"get_options"):
			items = items.get_options() # Options may be another UtilR copy's, so no `is` check
		if not items is Dictionary or items.is_empty():
			continue

		var has_pressed = plugin.has_method(PRESSED_METHOD)
		var merged = {}
		for menu_path in items.keys():
			var data = items[menu_path]
			if has_pressed and data is Dictionary and not data.has(Params.CALLABLE) and not _is_separator(menu_path):
				data = data.duplicate() # plugin's dict may be const or reused
				data[Params.CALLABLE] = Callable(plugin, PRESSED_METHOD).bind(menu_path, path, selected_paths)
			merged[menu_path] = data

		if not added_separator:
			added_separator = true
			if not options.is_empty():
				Params.add_separator(options)
		options.merge(merged)

static func _is_separator(menu_path:String) -> bool:
	return menu_path.get_file().begins_with(Params.SEPARATOR_STRING)


static func ensure_setting() -> void:
	if not ProjectSettings.has_setting(SETTING_DIR):
		ProjectSettings.set_setting(SETTING_DIR, DEFAULT_DIR)
	ProjectSettings.set_initial_value(SETTING_DIR, DEFAULT_DIR) # keeps the default out of project.godot
	ProjectSettings.add_property_info({
		&"name": SETTING_DIR,
		&"type": TYPE_STRING,
		&"hint": PROPERTY_HINT_DIR,
	})

static func get_plugin_dir() -> String:
	return ProjectSettings.get_setting(SETTING_DIR, DEFAULT_DIR)
