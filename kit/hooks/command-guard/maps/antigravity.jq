# Antigravity PreToolUse (docs: hooks): toolCall {name, args}, cwd, conversationId. A command is args.CommandLine, or
# args.Input of a tool that types into a running command. The call may carry its own folder in args.Cwd. Argument values may
# come JSON-quoted. Files are named under the path keys of $keys (tools.json path_keys) and the shared ones.
include "common";
select(type == "object" and (.toolCall.name | type) == "string")
| .toolCall as $t | ($t.args // {}) as $a | (.cwd // .workspacePaths[0]? // "") as $here
| ($a.CommandLine | unq) as $cl
| (if ($cl | type) == "string" then $cl
   elif ($a.Action | unq) == "send_input" or $t.name == "send_command_input" then ($a.Input | unq)
   else null end) as $cmd
| {command: (if ($cmd | type) == "string" then $cmd else "" end),
   cwd: (($a.Cwd | unq) // "" | under($here)),
   session_cwd: ($here | session_dir),
   session_id: (.conversationId // ""),
   transcript: ((.transcriptPath // "") | strings // ""),
   subagent: ([.agent_id, .agent_type, .subagentId, .subagentType] | any(. != null and . != "")),
   edit: ($t.name | test("write|edit|replace|patch|create|delete"; "i")),
   truncated: false,
   paths: ($a | del(.CommandLine, .Input) | path_values(($keys["*"] // []) + ($keys[$t.name] // [])))}
