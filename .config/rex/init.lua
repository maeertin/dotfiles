-- Migrated from zellij/config.kdl (clear-defaults=true).
-- Normal mode is the unqualified keymap. Rex defaults otherwise remain.
-- Provenance: the mode/keybinding sections below retain the original migration's
-- Zellij source-line references. "config.kdl" always means zellij/config.kdl.
-- These references describe the source at migration time, not necessarily today.
-- There is no recorded Alacritty or Ghostty migration in this file, and no
-- font, theme, opacity, or shell settings are configured here.
--
-- Zellij's clear-defaults=true is source context, not a Rex setting: this file
-- does not globally clear Rex's built-in shortcuts.
-- Rex calls tabs "windows" and terminal panes "blocks" in its layout API.
-- Keys below are lowercase unless explicitly prefixed with shift+.

-- Rex migration helper: emulate Zellij actions followed by SwitchToMode "Normal".
-- Queue the client action first, then leave every active key mode.
rex.action({
	name = "then_normal",
	title = "Run an action and return to normal mode",
	args = { action = "string", args = "object?" },
	run = function(ctx, args)
		rex.client.queue(args.action, args.args or {})
		rex.client.queue("client.mode.exit_all")
	end,
})

-- Rex-specific addition, written after migration to mimic Zellij floating panes.
-- Ctrl+P, W creates a floating terminal only if the current tab has none;
-- otherwise it hides/restores that tab's floating panes without closing them.
-- This action exits pane mode itself, so it is bound directly (not then_normal).
rex.action({
	name = "toggle_floating",
	title = "Create or toggle floating panes",
	run = function(ctx)
		local view, err = rex.session.view({})
		assert(view, err)
		local current
		-- Locate the tab containing the invoking pane, not a different tab's floats.
		for _, window in ipairs(view.windows or {}) do
			for _, layer in ipairs(window.layers or {}) do
				for _, block in ipairs(layer.blocks or {}) do
					if block.block_id == ctx.block_id then
						current = window
					end
				end
			end
		end
		assert(current, "Cannot find the current tab")
		local action = "pane.new_floating"
		for _, layer in ipairs(current.layers or {}) do
			-- Minimized panes still exist and should be restored, not recreated.
			if layer.kind == "floating" then
				action = "pane.minimize_all_floating"
				break
			end
		end
		rex.client.queue(action)
		rex.client.queue("client.mode.exit_all")
	end,
})

-- Rex-specific adaptation: split dividers and floating-window bounds use
-- different resize APIs. Stay in resize mode for repeated adjustments.
rex.action({
	name = "resize_current_pane",
	title = "Resize tiled or floating pane",
	args = { direction = "string" },
	repeats = true,
	run = function(ctx, args)
		local direction = args.direction
		assert(
			direction == "left" or direction == "right" or direction == "up" or direction == "down",
			"Invalid resize direction"
		)
		local view, err = rex.session.view({})
		assert(view, err)
		local current
		for _, window in ipairs(view.windows or {}) do
			for _, layer in ipairs(window.layers or {}) do
				for _, block in ipairs(layer.blocks or {}) do
					if block.block_id == ctx.block_id then
						current = layer
					end
				end
			end
		end
		assert(current, "Cannot find the current pane")
		if current.kind ~= "floating" then
			rex.client.queue("pane.resize", { direction = direction })
			return
		end
		-- Change width/height by 5% of the tab around the pane's fixed center.
		-- Left/up shrink, right/down grow. Stop at the nearest tab edge, with
		-- a 10% minimum (or the available centered space if that is smaller).
		local x, y, w, h = unpack(current.bounds)
		local horizontal = direction == "left" or direction == "right"
		local delta = (direction == "left" or direction == "up") and -0.05 or 0.05
		if horizontal then
			local center = x + w / 2
			local maximum = 2 * math.min(center, 1 - center)
			w = math.max(math.min(0.1, maximum), math.min(maximum, w + delta))
			x = math.max(0, math.min(1 - w, center - w / 2))
		else
			local center = y + h / 2
			local maximum = 2 * math.min(center, 1 - center)
			h = math.max(math.min(0.1, maximum), math.min(maximum, h + delta))
			y = math.max(0, math.min(1 - h, center - h / 2))
		end
		local resized, resize_err = rex.session.resize_layer({
			layer_id = current.layer_id,
			bounds = { x, y, w, h },
		})
		assert(resized, resize_err)
	end,
})

-- Retained Zellij modes. Exclusive modes prevent ordinary root shortcuts
-- from taking over while a mode is active; shared bindings are copied in below.
-- Unused locked/move/session/search/rename/tmux modes have been removed.
-- Tab renaming uses Rex's native prompt via Ctrl+T, R, not a separate mode.
local modes = {
	"pane",
	"tab",
	"resize",
}
for _, name in ipairs(modes) do
	rex.mode(name, { exclusive = true })
end

-- Migration helpers: collect bindings before registering them with Rex.
-- Reject duplicate keys rather than silently overriding a migrated shortcut.
local bindings = {}
local function add(key, action, args)
	assert(bindings[key] == nil, "Duplicate migrated key: " .. key)
	bindings[key] = { action = action, args = args }
end
-- A key such as "pane/w" applies only while pane mode is active.
local function inside(mode, key, action, args)
	add(mode .. "/" .. key, action, args)
end
-- Perform one client action, then return to normal typing.
local function then_normal(mode, key, action, args)
	inside(mode, key, "then_normal", { action = action, args = args })
end
-- Leave all modes without running another action.
local function exit(mode, key)
	inside(mode, key, "client.mode.exit_all")
end
-- Translate Zellij's shared_except: bind in normal and every declared mode
-- except the names in excluded. This is explicit copying, not inheritance.
local function shared(excluded, key, action, args)
	local skip = {}
	for _, name in ipairs(excluded) do
		skip[name] = true
	end
	if not skip.normal then
		add(key, action, args)
	end
	for _, name in ipairs(modes) do
		if not skip[name] then
			inside(name, key, action, args)
		end
	end
end

-- pane: config.kdl:10-28; shared close:181
-- Migrated: Ctrl+P enters pane mode. Arrows/hjkl focus panes and stay in mode.
-- d/r split down/right; n auto-splits; f toggles zoom; x closes the pane.
-- Those one-shot operations return to normal; Ctrl+P also leaves pane mode.
for _, item in ipairs({
	{ "left", "left" },
	{ "down", "down" },
	{ "up", "up" },
	{ "right", "right" },
	{ "h", "left" },
	{ "j", "down" },
	{ "k", "up" },
	{ "l", "right" },
}) do
	inside("pane", item[1], "pane.focus", { direction = item[2] })
end
then_normal("pane", "d", "pane.split", { direction = "down" })
then_normal("pane", "f", "pane.zoom")
then_normal("pane", "n", "pane.split", { direction = "auto" })
exit("pane", "ctrl+p")
then_normal("pane", "r", "pane.split", { direction = "right" })
-- Post-migration addition: Ctrl+P, W creates or toggles floating panes.
inside("pane", "w", "toggle_floating")
then_normal("pane", "x", "pane.close")

-- tab: config.kdl:31-56
-- Migrated: Ctrl+T enters tab mode. Arrows/hjkl select adjacent tabs and stay.
-- 1-9 select a tab; b moves the pane to a new tab; n creates; x closes.
-- These one-shot operations return to normal; Ctrl+T also leaves tab mode.
for _, key in ipairs({ "left", "up", "h", "k" }) do
	inside("tab", key, "client.tab.previous")
end
for _, key in ipairs({ "down", "right", "j", "l" }) do
	inside("tab", key, "client.tab.next")
end
for index = 1, 9 do
	then_normal("tab", tostring(index), "client.tab.goto", { index = index })
end
then_normal("tab", "b", "pane.move_to_new_tab")
then_normal("tab", "n", "client.tab.new")
-- Post-migration addition: Ctrl+T, R opens Rex's native tab rename prompt.
then_normal("tab", "r", "client.tab.rename")
exit("tab", "ctrl+t")
then_normal("tab", "x", "client.tab.close")
-- Disabled after a Rex update: this migrated last-used-tab action was no longer
-- offered by the installed client. Previous-by-position is not equivalent.
-- inside("tab", "tab", "client.tab.back.in_session")

-- resize: config.kdl:59-74. No directionless/decrease approximation.
-- Migrated: Ctrl+N enters/exits resize mode; arrows/hjkl resize toward an edge.
-- Stay in mode for repeated resizing. The migration did not approximate
-- Zellij's directionless increase/decrease commands.
-- Post-migration adaptation for floating panes: left/h shrinks width, right/l
-- grows width, up/k shrinks height, down/j grows height, in 5%-of-tab steps.
for _, item in ipairs({
	{ "left", "left" },
	{ "down", "down" },
	{ "up", "up" },
	{ "right", "right" },
	{ "h", "left" },
	{ "j", "down" },
	{ "k", "up" },
	{ "l", "right" },
}) do
	inside("resize", item[1], "resize_current_pane", { direction = item[2] })
end
exit("resize", "ctrl+n")

-- Shared Alt shortcuts, migrated from config.kdl:133-151.
-- MoveFocusOrTab is focus-only in Rex; it cannot cross tab boundaries.
-- Alt+arrows/hjkl focus panes, Alt+N splits, and Alt+I/O reorder the current
-- tab backward/forward. These apply in normal and all retained modes.
for _, item in ipairs({
	{ "alt+left", "left" },
	{ "alt+down", "down" },
	{ "alt+up", "up" },
	{ "alt+right", "right" },
	{ "alt+h", "left" },
	{ "alt+j", "down" },
	{ "alt+k", "up" },
	{ "alt+l", "right" },
}) do
	shared({}, item[1], "pane.focus", { direction = item[2] })
end
shared({}, "alt+i", "client.tab.move", { direction = "backward" })
shared({}, "alt+n", "pane.split", { direction = "auto" })
shared({}, "alt+o", "client.tab.move", { direction = "forward" })

-- shared_except mode-entry controls: config.kdl:154-172
-- Retained migrated mode-entry shortcuts:
-- Ctrl+T tab, Ctrl+P pane, Ctrl+N resize.
-- Excluding the destination mode lets its own exit binding handle the same key.
-- Ctrl+H/O/B/G are no longer overridden by this file.
shared({ "tab" }, "ctrl+t", "client.mode.enter", { name = "tab" })
shared({ "pane" }, "ctrl+p", "client.mode.enter", { name = "pane" })
shared({ "resize" }, "ctrl+n", "client.mode.enter", { name = "resize" })

-- shared exits: config.kdl:175,178,198,210
-- Migrated: Enter/Escape return to normal from each retained mode,
-- without overriding those keys during normal terminal typing.
shared({ "normal" }, "enter", "client.mode.exit_all")
shared({ "normal" }, "esc", "client.mode.exit_all")

-- Register each effective key exactly once, in deterministic order.
-- Sorting makes registration stable; actual behavior is defined above.
local keys = {}
for key in pairs(bindings) do
	keys[#keys + 1] = key
end
table.sort(keys)
for _, key in ipairs(keys) do
	local binding = bindings[key]
	rex.bind(key, binding.action, binding.args)
end
