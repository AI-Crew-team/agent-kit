# Codex PreToolUse (hooks/schema/generated/pre-tool-use.command.input.schema.json): tool_name, tool_input, cwd, session_id.
# Bash carries tool_input.command; apply_patch carries the patch text in tool_input.command. The older shell tools carry the
# command as an array and may add workdir. Other tools (MCP tools, view_image, request_permissions) name files under the
# keys of $keys (tools.json path_keys) and the shared ones.
include "common";
select(type == "object" and (.tool_name | type) == "string")
| .tool_name as $name | (.tool_input // {}) as $in | (.cwd // .workspace_cwd // "") as $here
| ["Bash", "shell", "shell_command", "local_shell", "exec_command"] as $shells
| ($in | if type == "object" then (.command // .cmd // "") | line else "" end) as $command
| ($name | IN($shells[])) as $runs
| {command: (if $runs then $command else "" end),
   cwd: ($in | if type == "object" then own_dir else "" end | under($here)),
   session_cwd: ($here | session_dir),
   session_id: (.session_id // ""),
   transcript: ((.transcript_path // "") | strings // "" | posix_path),
   subagent: ([.agent_id, .agent_type, .subagentId, .subagentType] | any(. != null and . != "")),
   edit: ($name == "apply_patch"),
   truncated: false,
   paths: (if $name == "apply_patch" then ($in.command | strings | patch_files)
           elif $runs then []
           else ($in | path_values(($keys["*"] // []) + ($keys[$name] // []))) end)}
