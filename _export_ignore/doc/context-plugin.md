
Example context plugin. Either register with a plugin, or place them in "res://addons/fi_context_plugins/" to have them register automatically.

```gdscript
@tool
extends FileSystemSingleton.ContextMenuPlugin


func _get_options(_path: String, _selected_paths: Array) -> Variant:
	if _path == "res://some_path/":
		return null # can return null to add nothing
	
	# local class simply formats into the expected dictionary
	var opts = Options.new()
	# second arg is callable overide. null sends to _on_option_pressed
	# third arg takes either an EditorIcons name or a Texture
	opts.add_option("TopLevelItem", null, "MakeFloating")
	
	# '/' gives you submenus, icons take an array in that case
	var icon = EditorInterface.get_editor_theme().get_icon(&"Add", &"EditorIcons")
	opts.add_option("SubMenu/Item", _my_callable, [null, icon])
	
	# return the options object or a dictionary
	return opts

func _on_option_pressed(_menu_path: String, _path: String, _selected_paths: Array) -> void:
	# menu path is "TopLevelItem"
	# _path is the active item
	# _selected_paths is all selected
	pass

func _my_callable():
	print("SubMenu/Item pressed")

```