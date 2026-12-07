
const FileSystem = preload("uid://ckkcgqmrbp57n") #! resolve EditorNodeRef.Refs.FileSystem
const UVersion = preload("uid://dn156lc18d1vt") #! resolve UtilR.UVersion
const UEditorTheme = preload("uid://skhivjtt6r3b") #! resolve UtilE.UEditorTheme


## Renaming drives the engine dock, which isn't stable before 4.6 or outside the Modern theme.
static func is_rename_supported() -> bool:
	if UVersion.get_major_version() == 4 and UVersion.get_minor_version() < 6:
		return false
	return UEditorTheme.Settings.get_current_theme_style() == "Modern"

static func is_new_name_valid(original_file_name:String, new_file_name:String) -> bool:
	if new_file_name == "":
		return false
	if new_file_name == original_file_name:
		return false
	if not new_file_name.is_valid_filename():
		return false
	return true

static func show_item_in_dock(path, _activate_rename:=false):
	var edfs_dock = EditorInterface.get_file_system_dock()
	edfs_dock.show()
	edfs_dock.navigate_to_path(path)
	if _activate_rename:
		if not _can_rename_path(path):
			return
		var selected = FileSystemSingleton.ensure_items_selected([path])
		if not selected:
			return
		await edfs_dock.get_tree().process_frame
		activate_rename(path)

## Starts the dock's inline rename on its selection. Checked before and after: the dock commits whatever
## row it ends up editing to the selected path, so a stray Favorites row renames the file to its text.
static func activate_rename(expected_path:String) -> bool:
	if not is_rename_supported():
		push_error("FSRename: rename needs Godot 4.6+ and the Modern editor theme.")
		return false
	var tree = FileSystem.get_tree() as Tree
	if not _is_rename_target(tree.get_selected(), expected_path):
		printerr("FSRename: dock selection is not '%s', rename cancelled." % expected_path)
		return false
	var minor_version = UVersion.get_minor_version()
	var popup = FileSystem.get_popup() as PopupMenu
	popup.id_pressed.emit(10)
	if minor_version >= 6:
		tree.edit_selected(true)
		#^ get_edited() stays null until commit; the line edit holds the edited row's text
		var line = FileSystem.get_tree_line_edit() as LineEdit
		var expected_name = expected_path.trim_suffix("/").get_file()
		if line == null or line.text != expected_name:
			_cancel_dock_edit()
			printerr("FSRename: dock is editing the wrong item for '%s', rename cancelled." % expected_path)
			return false
	return true

## Must be the res:// item for this path, never the Favorites header or one of its rows.
static func _is_rename_target(item:TreeItem, path:String) -> bool:
	if item == null or item.get_metadata(0) != path:
		return false
	if FileSystemSingleton.is_dock_favorites_item(item):
		return false
	var parent = item.get_parent()
	return parent == null or not FileSystemSingleton.is_dock_favorites_item(parent)

#^ Tree treats a popup closed from code as cancelled, so nothing is committed
static func _cancel_dock_edit():
	var node = FileSystem.get_tree_line_edit() as Node
	while node != null and not node is Popup:
		node = node.get_parent()
	if node != null:
		node.hide()

static func rename_path(old_path:String, new_file_name:String):
	if not is_rename_supported():
		push_error("FSRename: rename needs Godot 4.6+ and the Modern editor theme.")
		return
	if not _can_rename_path(old_path):
		return
	#_rename_path_current(old_path, new_file_name)
	await _rename_path_minimal(old_path, new_file_name)



## The dock still lists deleted and .gdignore'd paths under Favorites; renaming one edits that stale row.
static func _can_rename_path(path:String) -> bool:
	if FileSystemSingleton.is_path_tracked(path):
		return true
	printerr("FSRename: path is not in the editor filesystem, rename cancelled: ", path)
	return false

static func _rename_path_minimal(old_path:String, new_file_name:String):
	if not new_file_name.is_valid_filename():
		return
	var selected = FileSystemSingleton.ensure_items_selected([old_path])
	if not selected:
		return
	
	if not activate_rename(old_path):
		return
	var line = FileSystem.get_tree_line_edit() as LineEdit
	line.text = new_file_name
	await line.get_tree().process_frame
	line.text_submitted.emit(new_file_name)


static func _rename_path_current(old_path:String, new_file_name:String):
	if not new_file_name.is_valid_filename():
		return
	
	var selected = FileSystemSingleton.ensure_items_selected([old_path])
	if not selected:
		return
	
	var root = Engine.get_main_loop().root
	var line = FileSystem.get_tree_line_edit() as LineEdit
	
	var edfs_dock = EditorInterface.get_file_system_dock()
	edfs_dock.top_level = true
	edfs_dock.show()
	
	await root.get_tree().process_frame
	if not activate_rename(old_path):
		edfs_dock.top_level = false
		return
	
	line.text = new_file_name
	line.text_submitted.emit(new_file_name)
	
	edfs_dock.top_level = false
	edfs_dock.hide()
