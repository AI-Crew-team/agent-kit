# Grok PreToolUse (xai-grok-hooks event.rs): camelCase keys, with snake_case twins that Claude-style hooks read. Bash is
# run_terminal_command with toolInput.command (so are monitor, bash and run_terminal_cmd); file tools name a file under a
# path key (read_file: target_file, search_replace: file_path, list_dir: target_directory) and apply_patch holds a patch.
# Above 131072 bytes toolInput is a cut-off string and toolInputTruncated is true. $keys is tools.json path_keys.
include "common";
select(type == "object" and ((.toolName // .tool_name) | type) == "string")
| (.toolName // .tool_name) as $name | (.toolInput // .tool_input // {}) as $in | (.cwd // .workspaceRoot // "") as $here
| ["run_terminal_command", "run_terminal_cmd", "Bash", "bash", "monitor"] as $shells
| ($in | if type == "object" then (.command // "") | line else "" end) as $command
| ($name | IN($shells[])) as $runs
| ($name | test("^(write|search_replace|hashline_edit|apply_patch|edit|multi_?edit|notebook_?edit|delete)$"; "i")) as $edit
| {command: (if $runs then $command else "" end),
   cwd: ($in | if type == "object" then own_dir else "" end | under($here)),
   session_cwd: ($here | session_dir),
   session_id: (.sessionId // .session_id // ""),
   transcript: ((.transcriptPath // .transcript_path // "") | strings // "" | posix_path),
   subagent: ([.agent_id, .agent_type, .subagentId, .subagentType] | any(. != null and . != "")),
   edit: $edit,
   truncated: ((.toolInputTruncated // .tool_input_truncated // false) == true and ($runs or $edit)),
   paths: (if $runs then []
           else ($in | path_values(($keys["*"] // []) + ($keys[$name] // [])))
                + ($in | if type == "object" then [(.patch // .command // empty) | strings | patch_files[]] else [] end) end)}
