local M = {}

-- Called by scripts/agent-follow.py after an agent's tool finishes.
-- Edits and new files open in the editor with the changed lines lit up (config/agent_live.lua).
-- Reads are ignored, so the editor does not jump around while the agent looks at files.
function M.receive(encoded)
  local path, action, _, anchor = unpack(vim.json.decode(vim.base64.decode(encoded)))
  if action == "Read" then return 0 end
  vim.schedule(function() pcall(require("config.agent_live").show, path, anchor) end)
  return 1
end

function M.configure(tools)
  for _, name in ipairs({ "claude_review", "claude_auto", "codex", "codex_auto" }) do
    local script = vim.fn.stdpath("config") .. "/scripts/agent-follow.py"
    local command = "python3 " .. vim.fn.shellescape(script) .. " " .. name
    local cmd = tools[name].cmd
    if name:match("^claude") then
      local hooks = { PostToolUse = { { matcher = "Read|Write|Edit|MultiEdit|Bash", hooks = { { type = "command", command = command } } } } }
      vim.list_extend(cmd, { "--settings", vim.json.encode({ hooks = hooks }) })
    else
      local hooks = 'hooks.PostToolUse=[{matcher="Bash|apply_patch|Edit|Write",hooks=[{type="command",command='
        .. vim.json.encode(command) .. '}]}]'
      vim.list_extend(cmd, { "--no-daemon", "-c", hooks })
    end
  end
end

return M
