local utils = {};

--- Checks if a parser is available or not
---@param parser_name string
---@return boolean
utils.parser_installed = function (parser_name)
	local has_ts, parsers = pcall(require, "nvim-treesitter.parsers");

	if pcall(vim.treesitter.query.get, parser_name, "highlights") ~= nil then
		--- Parser installed manually.
		return true;
	elseif has_ts == false then
		--- `nvim-treesitter` not available.
		return false;
	elseif parsers then
		--- Parser installed via `nvim-treesitter`.
		if parsers[parser_name] then
			-- main branch.
			return true;
		elseif parsers.has_parser(parser_name) == true then
			-- master branch.
			return true;
		end
	end

	return false;
end

utils.within_range = function (range, pos)
	if pos.row_start < range.row_start then
		return false;
	elseif pos.row_end > range.row_end then
		return false;
	elseif
		(pos.row_start == range.row_start and pos.row_end == range.row_end) and
		(pos.col_start < range.col_start or pos.col_end > range.col_end)
	then
		return false;
	end

	return true;
end

--- Clamps a value between a range
---@param val number
---@param min number
---@param max number
---@return number
utils.clamp = function (val, min, max)
	return math.min(math.max(val, min), max);
end

--- Linear interpolation between 2 values
---@param x number
---@param y number
---@param t number
---@return number
utils.lerp = function (x, y, t)
	return x + ((y - x) * t);
end

--- Checks if a highlight group exists or not
---@param hl string
---@return boolean
utils.hl_exists = function (hl)
	if not vim.tbl_isempty(vim.api.nvim_get_hl(0, { name = hl })) then
		return true;
	elseif not vim.tbl_isempty(vim.api.nvim_get_hl(0, { name = "Markview" .. hl })) then
		return true;
	end

	return false;
end

--- Checks if a highlight group exists or not
---@param hl string?
---@return string?
utils.set_hl = function (hl)
	if type(hl) ~= "string" then
		return;
	end

	if vim.fn.hlexists("Markview" .. hl) == 1 then
		return "Markview" .. hl;
	elseif vim.fn.hlexists("Markview_" .. hl) == 1 then
		return "Markview_" .. hl;
	else
		return hl;
	end
end

--- Gets attached windows from a buffer ID
---@param buf integer
---@return integer[]
utils.find_attached_wins = function (buf)
	local attached_wins = {};

	for _, win in ipairs(vim.api.nvim_list_wins()) do
		if vim.api.nvim_win_get_buf(win) == buf then
			table.insert(attached_wins, win);
		end
	end

	return attached_wins;
end

utils.buf_getwin = function (buffer)
	-- `win_findbuf()` doesn't support 0;
	local wins = vim.fn.win_findbuf(buffer == 0 and vim.api.nvim_get_current_buf() or buffer);

	if vim.list_contains(wins, vim.api.nvim_get_current_win()) then
		return vim.api.nvim_get_current_win();
	end

	return wins[1];
end

--- Gets the start & stop line for a range from the cursor
---@param buffer integer
---@param window integer
---@return integer
---@return integer
utils.get_cursor_range = function (buffer, window)
	local cursor = vim.api.nvim_win_get_cursor(window or 0);
	local lines = vim.api.nvim_buf_line_count(buffer);

	return math.max(0, cursor[1] - 1), math.min(lines, cursor[1]);
end

--- Gets display width of virtual texts.
---@param virt_texts [ string, string? ][]
---@return integer
utils.virt_len = function (virt_texts)
	if not virt_texts then
		return 0;
	end

	local _l = 0;

	for _, text in ipairs(virt_texts) do
		_l = _l + vim.fn.strdisplaywidth(text[1]);
	end

	return _l;
end

utils.tostatic = function (tbl, opts)
	if not opts then opts = {}; end
	local _o = {};

	for k, v in pairs(tbl or {}) do
		---@diagnostic disable
		if
			pcall(v, unpack(opts.args or {}))
		then
			_o[k] = v(unpack(opts.args or {}));
		---@diagnostic enable
		elseif type(v) ~= "function" then
			_o[k] = v;
		end
	end

	return _o;
end

utils.pattern = function (main_config, txt, opts)
	--- Checks if we can do pattern matching
	---@return boolean
	local has_pattern = function ()
		if type(main_config) ~= "table" then
			return false;
		elseif vim.islist(main_config.patterns) == false then
			return false;
		elseif type(txt) ~= "string" then
			return false;
		end

		return true;
	end

	local spec = require("markview.spec");

	local default  = spec.get({ "default" }, { source = main_config, fallback = {}, eval_args = opts.eval_args });
	--- NOTE, Pattern items can also be dynamic.
	local patterns = spec.get({ "patterns" }, { source = main_config, fallback = {}, eval_args = opts.eval_args });
	local custom = {};

	if has_pattern() == false then
		return default;
	end

	--- Iterate over the items
	for _, entry in ipairs(patterns) do
		if entry.match_string and txt:match(entry.match_string) then
			--- FIXME, Do we remove the `match_string` entry?
			custom = entry;
			break;
		end
	end

	--- Oh yeah, the entry can also be dynamic.
	custom = spec.get({}, { source = custom, eval_args = opts.eval_args });
	return vim.tbl_deep_extend("force", default, custom);
end

utils.create_user_command_class = function (config)
	local class = {};

	class.config = config;

	function class.exec (self, params)
		local sub = params.fargs[1];

		local function exec_subcommand ()
			if config.sub_commands == nil then
				return false;
			elseif config.sub_commands[sub] == nil then
				return false;
			elseif config.sub_commands[sub].action == nil then
				return false;
			end

			return true;
		end

		if sub == nil and self.config.default and self.config.default.action then
			self.config.default.action(params);
		elseif exec_subcommand() == true then
			self.config.sub_commands[sub].action(params);
		end
	end

	function class.comp (self, arg_lead, cmdline, cursor_pos)
		---+${lua}

		local is_subcommand = function (text)
			local cmds = vim.tbl_keys(self.config.sub_commands or {});
			return vim.list_contains(cmds, text);
		end

		local matches_subcommand = function (text)
			if is_subcommand(text) then
				return false;
			end

			for key, _ in pairs(self.config.sub_commands or {}) do
				if key:match(text) then
					return true;
				end
			end

			return false;
		end

		local nargs = 0;
		local args  = {};

		local text = cmdline:sub(0, cursor_pos);

		for arg in text:gmatch("(%S+)") do
			nargs = nargs + 1;
			table.insert(args, arg);
		end

		table.remove(args, 1);
		nargs = nargs - 1;

		local item;

		if nargs == 0 or (nargs == 1 and matches_subcommand(args[1])) then
			item = self.config.default;
		elseif is_subcommand(args[1]) and self.config.sub_commands and self.config.sub_commands[args[1]] then
			item = self.config.sub_commands[args[1]];
		else
			return {};
		end

		if vim.islist(item.completion) then
			return item.completion --[[ @as string[] ]];
		elseif pcall(item.completion, arg_lead, cmdline, cursor_pos) then
			---@type string[]
			return item.completion(arg_lead, cmdline, cursor_pos);
		end
		---_
	end

	return class;
end

---@class markview.utils.match.opts
---
---@field case_insensitive? boolean
---@field def_fallback? any
---@field default? boolean
---@field eval_args any[]
---@field ignore_keys? any[]
---@field key_mod? string

--- Gets a config from a list of config tables.
--- NOTE, {name} will be used to index the config.
---@param config table
---@param name string
---@param opts markview.utils.match.opts
---@return any
utils.match = function (config, name, opts)
	config = config or {};
	name = name or "";
	opts = opts or {};

	local spec = require("markview.spec");

	--- Default configuration
	local default = {};

	if opts.default ~= false then
		default = spec.get({ "default" }, vim.tbl_extend("keep", {
			ignore_enable = true,

			source = config,
			fallback = opts.def_fallback
		}, opts));
	end

	local match = {};

	---@return { key: string, priority: integer }[]
	local sort_keys = function (tbl)
		local keys = {};

		for key, value in pairs(tbl) do
			if type(value) == "table" and type(value.priority) == "number" then
				table.insert(keys, {
					priority = value.priority,
					key = key
				});
			else
				table.insert(keys, {
					priority = 0,
					key = key
				});
			end
		end

		--- Return higher priority or longer pattern
		--- first.
		table.sort(keys, function (a, b)
			if a.priority == b.priority then
				return a.key > b.key;
			end

			return a.priority > b.priority;
		end);

		return keys;
	end

	local function is_valid (value, pattern)
		local ignore = opts.ignore_keys or { "enable" };

		local _value = value;
		local _pattern = pattern;

		if opts.key_mod then
			_pattern = string.format(opts.key_mod, _pattern);
		end

		if opts.case_insensitive and type(_value) == "string" then
			_value = string.lower(_value);
			_pattern = string.lower(_pattern);
		end

		if vim.list_contains(ignore, pattern) then
			return false;
		elseif string.match(_value, _pattern) then
			return true;
		else
			return false;
		end
	end

	--- NOTE, We should sort the keys so that we
	--- don't get different results every time
	--- when multiple patterns can be matched.
	local sorted = sort_keys(config or {});

	for _, entry in ipairs(sorted) do
		if is_valid(name, entry.key) == true then
			match = spec.get(
				{ entry.key },
				vim.tbl_extend("force", opts, {
					ignore_enable = true,
					source = config
				})
			);
			break
		end
	end

	return vim.tbl_deep_extend("force", default or {}, match or {});
end

--- Checks if a string only contains {chars}
---@param str string
---@param chars string[]
---@return boolean
utils.str_contains = function (str, chars)
	if type(str) ~= "string" or str == "" then
		return false;
	end

	local tmp = str;

	for _, char in ipairs(chars or {}) do
		tmp = string.gsub(tmp, vim.pesc(char), "");
	end

	return string.match(tmp, "^%s*$") ~= nil;
end

--- Soft wrapper for `nvim_buf_set_extmark()`.
---@param buffer integer
---@param ns integer
---@param row_start integer
---@param col_start integer
---@param opts vim.api.keyset.set_extmark
utils.set_extmark = function (buffer, ns, row_start, col_start, opts)
	vim.api.nvim_buf_set_extmark(buffer, ns, row_start, col_start, vim.tbl_extend("force", {
		undo_restore = false, invalidate = true,

		virt_text_pos = "inline",
		hl_mode = "combine"
	}, opts));
end

--- A simplified version of `nvim_buf_set_extmark()` but for use inside `tostring()`.
---@param text string
---@param col_start number
---@param extmark vim.api.keyset.set_extmark
---@return string
utils.set_extmark_on_text = function (text, col_start, extmark)
	local output = text;

	local start_col = math.max(0, col_start);
	local end_col = extmark.end_col or start_col;

	if extmark.end_row and extmark.end_row > 0 then
		end_col = #text;
	end

	end_col = end_col + 1;

	if extmark.conceal then
		output = string.sub(text, 0, start_col) .. string.sub(text, end_col)
	end

	if extmark.virt_text then
		local as_text = "";

		for _, item in ipairs(extmark.virt_text) do
			as_text = as_text .. (item[1] or "")
		end

		-- NOTE: These may not be accurate 100% of the time
		if extmark.virt_text_pos == "overlay" then
			output = string.sub(output, 0, start_col) .. as_text .. string.sub(output, (start_col + #as_text + 1));
		elseif extmark.virt_text_pos == "inline" then
			output = string.sub(output, 0, start_col) .. as_text .. string.sub(output, start_col);
		elseif extmark.virt_text_pos == nil or extmark.virt_text_pos == "eol" then
			output = output .. " " .. as_text;
		end
	end

	return output
end

return utils;
