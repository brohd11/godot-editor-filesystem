extends RefCounted
## Non-res context menu plugins: singleton registry and option merging.
## Fakes are plain RefCounted (duck-typed), so they don't self-register with the live singleton.

const SingletonScript = preload("res://addons/_lib/editor_filesystem/src/filesystem_singleton.gd")
const ContextMenuPlugin = preload("res://addons/_lib/editor_filesystem/src/util/fs_context_menu_plugin.gd")
const Options = preload("uid://dxdxq2n3imf4q") #! resolve UtilR.Nodes.PopupMenus.Options
const Params = ContextMenuPlugin.Params


static func run_tests() -> Dictionary:
	var out:Array = []
	var fails = 0
	fails += _test_registry(out)
	fails += _test_collect(out)
	return {"result": fails, "output": out}


static func _check(out:Array, ok:bool, label:String) -> int:
	out.append(("PASS " if ok else "FAIL ") + label)
	return 0 if ok else 1


static func _test_registry(out:Array) -> int:
	var fails = 0
	var ins = SingletonScript.new(null) # off-tree: no scan, just the registry
	if not ins.has_method(&"add_context_menu_plugin"): # editor still holds a stale singleton script
		ins.free()
		return _check(out, false, "registry: singleton script has no registry (reload the editor)")
	var a = DictPlugin.new()
	var b = DictPlugin.new()
	ins.add_context_menu_plugin(a)
	ins.add_context_menu_plugin(a)
	ins.add_context_menu_plugin(b)
	fails += _check(out, ins.get_context_menu_plugins() == [a, b], "registry: add dedups, keeps order")

	ins.remove_context_menu_plugin(a)
	fails += _check(out, ins.get_context_menu_plugins() == [b], "registry: remove")

	b = null # last strong ref
	fails += _check(out, ins.get_context_menu_plugins().is_empty(), "registry: dropped plugin pruned")
	fails += _check(out, ins._context_menu_plugins.is_empty(), "registry: dead weakref removed")
	ins.free()
	return fails


static func _test_collect(out:Array) -> int:
	var fails = 0
	var base = {"Open File": {Params.CALLABLE: func(): pass}}
	var dict_plugin = DictPlugin.new()
	var options_plugin = OptionsPlugin.new()
	var plugins = [dict_plugin, options_plugin, NoMethod.new(), EmptyPlugin.new()]
	ContextMenuPlugin.collect_options(base, plugins, "user://a.txt", ["user://a.txt"])

	var keys = base.keys()
	var sep_count = keys.filter(func(k): return ContextMenuPlugin._is_separator(k)).size()
	fails += _check(out, sep_count == 1 and ContextMenuPlugin._is_separator(keys[1]), "collect: one separator after built-ins")
	fails += _check(out, base.has("Dict/Bound") and base.has("Dict/Own") and base.has("Opts/Item"), "collect: dict and Options merged")
	fails += _check(out, not base.has("Empty"), "collect: empty/missing method skipped")

	base["Dict/Bound"][Params.CALLABLE].call()
	fails += _check(out, dict_plugin.pressed == ["Dict/Bound", "user://a.txt", ["user://a.txt"]], "collect: _on_option_pressed bound")
	fails += _check(out, not DictPlugin.ITEMS["Dict/Bound"].has(Params.CALLABLE), "collect: plugin's dict not mutated")

	base["Dict/Own"][Params.CALLABLE].call()
	fails += _check(out, dict_plugin.own_called, "collect: own CALLABLE kept")

	var empty = {}
	ContextMenuPlugin.collect_options(empty, [dict_plugin], "user://", [])
	fails += _check(out, not ContextMenuPlugin._is_separator(empty.keys()[0]), "collect: no leading separator")
	return fails


class DictPlugin extends RefCounted:
	const ITEMS = {"Dict/Bound": {Params.ICON: ["Load"]}}
	var pressed:Array = []
	var own_called = false

	func _get_options(_path:String, _selected:Array) -> Variant:
		var items = ITEMS.duplicate()
		items["Dict/Own"] = {Params.CALLABLE: func(): own_called = true}
		return items

	func _on_option_pressed(menu_path:String, path:String, selected:Array) -> void:
		pressed = [menu_path, path, selected]

class OptionsPlugin extends RefCounted:
	func _get_options(_path:String, _selected:Array) -> Variant:
		var options = Options.new()
		options.add_separator()
		options.add_option("Opts/Item", func(): pass)
		return options

class EmptyPlugin extends RefCounted:
	func _get_options(_path:String, _selected:Array) -> Variant:
		return {}

class NoMethod extends RefCounted:
	pass
