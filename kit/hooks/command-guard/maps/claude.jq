# Claude Code PreToolUse for its PowerShell tool (tool_name PowerShell; the Bash tool has hooks of its own): tool_input.command
# holds the PowerShell text. transcript_path is Claude Code's own transcript.
include "common";
select(type == "object" and .tool_name == "PowerShell")
| (.tool_input // {}) as $in | (.cwd // "" | strings // "" | posix_path) as $here
| {command: ($in | if type == "object" then (.command // "" | strings // "") else "" end),
   cwd: ($here | under($here)),
   session_cwd: ($here | session_dir),
   session_id: (.session_id // ""),
   transcript: ((.transcript_path // "") | strings // "" | posix_path),
   subagent: ([.agent_id, .agent_type] | any(. != null and . != "")),
   edit: false,
   truncated: false,
   paths: []}
