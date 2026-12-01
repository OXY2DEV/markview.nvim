local lx_str = {};
local symbols = require("markview.symbols")

--[[
	We use cache values as it removes the config lookup step.` 
	This module is designed to be *fast* & *frequently used*.
]]
lx_str.cached_config = nil;

lx_str.update_cache = function ()
	---|fS

	local spec = require("markview.spec");

	lx_str.cached_config = {
		commands = spec.get({ "latex", "commands" }, { fallback = nil }),
		escapes = spec.get({ "latex", "escapes" }, { fallback = nil }),
		fonts   = spec.get({ "latex", "fonts" }, { fallback = nil }),
		parenthesis = spec.get({ "latex", "parenthesis" }, { fallback = nil }),
		subscripts = spec.get({ "latex", "subscripts" }, { fallback = nil }),
		superscripts = spec.get({ "latex", "superscripts" }, { fallback = nil }),
		symbols = spec.get({ "latex", "symbols" }, { fallback = nil }),
		text = spec.get({ "latex", "text" }, { fallback = nil }),
	};

	---|fE
end

lx_str.buffer = -1;

---@param match string
---@return string
lx_str.superscript_singular = function (match)
	---|fS

	if lx_str.cached_config.superscripts == nil or lx_str.cached_config.superscripts.enable ~= true then
		return match;
	end

	local removed = string.gsub(match, "^%^", "");
	return removed;

	---|fE
end

---@param match string
---@return string
lx_str.superscript_braced = function (match)
	---|fS

	if lx_str.cached_config.superscripts == nil or lx_str.cached_config.superscripts.enable ~= true then
		return match;
	end

	local removed = string.gsub(match, "^%^%{", ""):gsub("%}$", "");
	local inner = lx_str.tostring(lx_str.buffer, removed, false);

	if vim.fn.strcharlen(inner) == 1 then
		return inner;
	elseif vim.fn.strcharlen(inner) ~= vim.fn.strcharlen(removed) then
		return table.concat({
			"↑(",
			inner,
			")"
		});
	else
		return removed;
	end

	---|fE
end

---@param match string
---@return string
lx_str.subscript_singular = function (match)
	---|fS

	if lx_str.cached_config.subscripts == nil or lx_str.cached_config.subscripts.enable ~= true then
		return match;
	end

	local removed = string.gsub(match, "^%_", "");
	return removed;

	---|fE
end

---@param match string
---@return string
lx_str.subscript_braced = function (match)
	---|fS

	if lx_str.cached_config.subscripts == nil or lx_str.cached_config.subscripts.enable ~= true then
		return match;
	end

	local removed = string.gsub(match, "^%_%{", ""):gsub("%}$", "");
	local inner = lx_str.tostring(lx_str.buffer, removed, false);

	if vim.fn.strcharlen(inner) == 1 then
		return inner;
	elseif vim.fn.strcharlen(inner) ~= vim.fn.strcharlen(removed) then
		return table.concat({
			"↓(",
			inner,
			")"
		});
	else
		return removed;
	end

	---|fE
end

---@param match string
---@return string
lx_str.font = function (match)
	---|fS

	local font_name = string.match(match, "\\(math[^%{]+)")

	if lx_str.cached_config.fonts == nil or lx_str.cached_config.fonts.enable ~= true then
		return match;
	elseif lx_str.cached_config.fonts[font_name or ""] == nil then
		return match;
	end

	local removed = string.gsub(match, "^%_math[^%{]+%{", ""):gsub("%}$", "");
	local inner = lx_str.tostring(lx_str.buffer, removed, false);

	return inner

	---|fE
end

---@param match string
---@return string
lx_str.symbol = function (match)
	---|fS

	local symbol_name = string.match(match, "\\([^%{]+)")

	if lx_str.cached_config.symbols == nil or lx_str.cached_config.symbols.enable ~= true then
		return match;
	elseif symbols.entries[symbol_name or ""] == nil then
		return match;
	end

	return symbols.entries[symbol_name or ""]

	---|fE
end

---@param match string
---@return string
lx_str.command = function (match)
	---|fS

	local command_name = string.match(match, "\\([^%{]+)") or "";
	local args = {};

	if symbols.entries[command_name] then
		return lx_str.symbol(match)
	end

	for item in match:gmatch("{(.-)}") do
		table.insert(args, {
			text = item,
			range = {
				0, 0, 0, #item + 1
			}
		});
	end

	if lx_str.cached_config.commands == nil or lx_str.cached_config.commands.enable ~= true then
		return match;
	end

	---@type markview.config.latex.commands.opts
	local config = require("markview.utils").match(lx_str.cached_config.commands, command_name, {
		default = false,
		eval_args = {
			lx_str.buffer,
			{
				class = "latex_command",

				command = {
					name = command_name,
					range = { 0, 0, #command_name, 0}
				},
				args = args,

				text = match,
			}
		}
	});

	if config == nil then
		return match
	end

	local spec = require("markview.spec");
	local utils = require("markview.utils");

	local arg_configs = config.on_args or {}

	local on_command = spec.get({ "on_command" }, {
		source = config,
		eval_args = {
			{
				name = command_name,
				range = { 0, 0, #command_name, 0}
			}
		}
	});

	local command_range = { 0, 0, 0, #("\\" .. command_name) + 1 }

	if pcall(config.command_offset, command_range) then
		command_range = config.command_offset(command_range)
	end

	local output = utils.set_extmark_on_text("\\" .. command_name, command_range[2] or 0, vim.tbl_extend("force", {
			undo_restore = false, invalidate = true,
			end_row = command_range[3] or 0,
			end_col = command_range[4] or 0
		}, on_command));

	for index, arg in ipairs(args) do
		local arg_config = arg_configs[index] or {}

		if arg_config.on_before then
			local before_range = { 0, 0, 0, 2 }

			if pcall(arg_config.before_offset, before_range) then
				before_range = arg_config.before_offset(before_range)
			end

			local on_before = spec.get({ "on_before" }, { source = arg_config, fallback = {}, eval_args = { arg } });

			output = output .. utils.set_extmark_on_text("{", before_range[2] or 0, vim.tbl_extend("force", {
				undo_restore = false, invalidate = true,
				end_row = before_range[3] or 0,
				end_col = before_range[4] or 0
			}, on_before));
		else
			output = output .. "{";
		end

		if arg_config.on_content then
			local content_range = { 0, 0, 0, #(arg.text or "") + 1 }

			if pcall(arg_config.content_offset, content_range) then
				content_range = arg_config.content_offset(content_range)
			end

			local on_content = spec.get({ "on_content" }, { source = arg_config, fallback = {}, eval_args = { arg } });
			output = output .. utils.set_extmark_on_text(arg.text or "", content_range[2] or 0, vim.tbl_extend("force", {
				undo_restore = false, invalidate = true,
				end_row = content_range[3] or 0,
				end_col = content_range[4] or 0
			}, on_content));
		else
			output = output .. lx_str.tostring(lx_str.buffer, arg.text or "", false);
		end

		if arg_config.on_after then
			local after_range = { 0, 0, 0, 2 }

			if pcall(arg_config.after_offset, after_range) then
				after_range = arg_config.after_offset(after_range)
			end

			local on_after = spec.get({ "on_after" }, { source = arg_config, fallback = {}, eval_args = { arg } });
			output = output .. utils.set_extmark_on_text("}", after_range[2] or 0, vim.tbl_extend("force", {
				undo_restore = false, invalidate = true,
				end_row = after_range[3] or 0,
				end_col = after_range[4] or 0
			}, on_after));
		else
			output = output .. "}";
		end
	end

	return output

	---|fE
end


---|fS "feat: Pre-compile pattern"

local lpeg = vim.lpeg;

local brace_start = lpeg.P("{")
local brace_end = lpeg.P("}")
local braced_content = lpeg.P("\\}") + ( 1 - lpeg.P("}") );

local superscript_singular = lpeg.C( lpeg.P("^") * lpeg.P(1) ) / lx_str.superscript_singular;
local superscript_braced = lpeg.C( lpeg.P("^") * brace_start * braced_content^0 * brace_end ) / lx_str.superscript_braced;
local superscript = superscript_braced + superscript_singular

local subscript_singular = lpeg.C( lpeg.P("_") * lpeg.P(1) ) / lx_str.subscript_singular;
local subscript_braced = lpeg.C( lpeg.P("_") * brace_start * braced_content^0 * brace_end ) / lx_str.subscript_braced;
local subscript = subscript_braced + subscript_singular

local font_name = lpeg.P("\\math") * lpeg.R("az", "AZ")^1
local font = lpeg.C( font_name * brace_start * braced_content^0 * brace_end ) / lx_str.font;

local command_name = lpeg.P("\\") * lpeg.R("az", "AZ")^1
local command_arg = lpeg.P( brace_start * braced_content^0 * brace_end )
local command = lpeg.C( command_name * command_arg^0 ) / lx_str.command;

local text_name = lpeg.P("\\text")
local text_command = lpeg.C( text_name * brace_start * braced_content^0 * brace_end )

local escaped = lpeg.C( lpeg.P("\\") * lpeg.P(1) )

local braced = lpeg.C( brace_start * braced_content^0 * brace_end )

local any = lpeg.P(1);

local token = text_command
	+ font
	+ superscript
	+ subscript
	+ command
	+ escaped
	+ braced
	+ any;
local inline = lpeg.Cs( token^0 );

---|fE

---@param buffer integer
---@param text string
---@param update_cache? boolean Update config cache?
---@return string
lx_str.tostring = function (buffer, text, update_cache)
	---|fS

	if update_cache == true or not lx_str.cached_config then
		lx_str.update_cache()
	end

	lx_str.buffer = buffer;
	return lpeg.match(inline, text or "");

	---|fE
end

return lx_str;
