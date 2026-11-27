-- Centre the buffer with empty side margins in text files and prose
-- markdown (`display: prose`);
-- :NoNeckPain toggles it.
return {
  "shortcuts/no-neck-pain.nvim",
  opts = {
    width = 80,
    autocmds = {
      -- Turned on/off per filetype below instead
      enableOnVimEnter = false,
      -- Its own reload doesn't recolour open margins; handled in config below
      reloadOnColorSchemeChange = false,
    },
    buffers = {
      colors = {},
      -- Page-coloured padding at the right margin's inner edge
      right = {
        wo = { statuscolumn = require("config.margins").right_statuscolumn },
      },
    },
    -- Let the status bar and command line know when margins turn on/off
    callbacks = {
      postEnable = function()
        vim.api.nvim_exec_autocmds("User", { pattern = "NoNeckPainChanged" })
      end,
      postDisable = function()
        vim.api.nvim_exec_autocmds("User", { pattern = "NoNeckPainChanged" })
      end,
    },
  },
  config = function(_, opts)
    local margins = require("config.margins")

    -- no-neck-pain copies the colour into per-side settings, so set all three
    local function set_margin_color()
      local color = margins.color()
      opts.buffers.colors.background = color
      for _, side in ipairs({ "left", "right" }) do
        opts.buffers[side] = opts.buffers[side] or {}
        opts.buffers[side].colors = opts.buffers[side].colors or {}
        opts.buffers[side].colors.background = color
      end
    end

    set_margin_color()
    require("no-neck-pain").setup(opts)

    -- Recolour the margins when the theme switches: update the config, then
    -- re-apply colours to any open margin windows (no-neck-pain's internal
    -- colors.init, since its own reload doesn't recolour existing margins).
    vim.api.nvim_create_autocmd("ColorScheme", {
      callback = function()
        set_margin_color()
        _G.NoNeckPain.config = require("no-neck-pain.config").defaults(opts)
        for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
          if vim.bo[vim.api.nvim_win_get_buf(win)].filetype == "no-neck-pain" then
            local side = vim.api.nvim_win_get_position(win)[2] == 0 and "left" or "right"
            require("no-neck-pain.colors").init(win, side)
          end
        end
      end,
    })

    -- Margins only for prose: on in text files and in markdown marked
    -- `display: prose` (see config/prose.lua), off in other files.
    -- Uses BufEnter too, since FileType doesn't fire when returning to an
    -- already-open buffer. Skips floats, prompts (Telescope), help, etc.
    local function wants_margins(buf)
      local ft = vim.bo[buf].filetype
      return ft == "text" or (ft == "markdown" and require("config.prose").is_prose(buf))
    end

    local function update_margins(buf)
      if not vim.api.nvim_buf_is_valid(buf) or buf ~= vim.api.nvim_get_current_buf() then return end
      local ft, bt = vim.bo[buf].filetype, vim.bo[buf].buftype
      if ft == "no-neck-pain" or ft == "" or bt ~= "" then return end
      if vim.api.nvim_win_get_config(0).relative ~= "" then return end
      local nnp = require("no-neck-pain")
      if wants_margins(buf) and not margins.enabled() then
        nnp.enable("prose")
      elseif not wants_margins(buf) and margins.enabled() then
        nnp.disable()
      end
    end

    vim.api.nvim_create_autocmd({ "BufEnter", "FileType" }, {
      callback = function(args)
        vim.schedule(function() update_margins(args.buf) end)
      end,
    })
    vim.api.nvim_create_autocmd("User", {
      pattern = "ProseChanged",
      callback = function(args)
        vim.schedule(function() update_margins(args.data.buf) end)
      end,
    })

    -- The right margin's page-coloured padding (statuscolumn) is only drawn
    -- next to buffer lines, not on the empty rows past the end, so fill the
    -- margin buffers with blank lines.
    vim.api.nvim_create_autocmd("FileType", {
      pattern = "no-neck-pain",
      callback = function(args)
        vim.schedule(function()
          if not vim.api.nvim_buf_is_valid(args.buf) then return end
          vim.bo[args.buf].modifiable = true
          vim.api.nvim_buf_set_lines(args.buf, 0, -1, false, vim.fn["repeat"]({ "" }, 500))
          vim.bo[args.buf].modified = false
        end)
      end,
    })

    -- Command line area matches the margins while they're on
    local function set_cmdline_color()
      vim.api.nvim_set_hl(0, "MsgArea", margins.enabled() and { bg = margins.color() } or {})
    end
    vim.api.nvim_create_autocmd("ColorScheme", { callback = set_cmdline_color })
    vim.api.nvim_create_autocmd("User", { pattern = "NoNeckPainChanged", callback = set_cmdline_color })
  end,
}
