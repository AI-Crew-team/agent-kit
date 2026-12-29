# What the per-tool maps share. Each map turns one PreToolUse payload into
# {command, cwd, session_cwd, session_id, transcript, subagent, edit, truncated, paths}: the shell command ("" when the call is no command), the
# folder it runs in, the session's own folder as the payload gives it ("" when it gives none; a call's own folder never
# changes it), whether the call writes a file, whether the tool cut the call short, and the values of the call that name a file.

# Native Windows (kit/bin/windows/run sets AGENT_KIT_OS): paths come in Windows form, and jq sees HOME that way too.
def windows: $ENV.AGENT_KIT_OS == "windows";
# C:\x and C:/x become /c/x; other text is left as it is.
def posix_path:
  if windows and type == "string"
  then sub("^\\\\\\\\\\?\\\\"; "") | sub("^(?<d>[A-Za-z]):(?=[\\\\/]|$)"; "/" + (.d | ascii_downcase)) | gsub("\\\\"; "/")
  else . end;
# Windows also opens a file by its name with dots behind it or its data stream.
def file_name: if windows then posix_path | sub("::\\$DATA$"; "") | gsub("(?<=[^./ ])[. ]+(?=/|$)"; "") else . end;
# One argument as PowerShell text reads it back.
def ps_quoted: "'" + gsub("(?<q>['\u2018\u2019\u201a\u201b])"; .q + .q) + "'";
# An argument some tools send JSON-quoted.
def unq: if type == "string" and startswith("\"") and endswith("\"") then . as $s | (try fromjson catch $s) else . end;
# A shell given as an array (bash -lc SCRIPT) is its script; any other array is quoted word by word.
# On Windows the shell text is PowerShell, so an array is written as a PowerShell call.
def line:
  if type == "array" and windows then "& " + (map(tostring | ps_quoted) | join(" "))
  elif type == "array" then
    map(tostring) as $a
    | ([range(1; ($a | length) - 1) | select($a[.] | test("^-[A-Za-z]*c[A-Za-z]*$"))] | first) as $c
    | if ($a[0] | split("/") | last | IN("bash", "sh", "zsh", "dash", "ksh")) and $c != null then $a[$c + 1]
      else $a | map(@sh) | join(" ") end
  elif type == "string" then . else "" end;
# The folder a call names for itself, when it names one.
def own_dir: (.workdir // .cwd // .working_directory // "") | unq | if type == "string" then posix_path else "" end;
# A path that starts with ~ or $HOME reads from the home.
def home_expand: posix_path | if test("^(~|\\$HOME|\\$\\{HOME\\})(/|$)") then ($ENV.HOME | posix_path) + sub("^(~|\\$HOME|\\$\\{HOME\\})"; "") else . end;
# The session's folder, from the payload alone.
def session_dir: if type == "string" then home_expand else "" end;
# A folder given in the call: absolute stays, ~ and $HOME read as the home, relative joins the session's folder, empty is the
# session's folder.
def under($base):
  if . == "" then $base | home_expand
  elif startswith("/") then .
  else home_expand | if startswith("/") then . else ($base | home_expand) + "/" + . end end;

# The keys whose values are files or folders, in any tool: names lower-case, without _ or -.
def shared_path_keys: ["path", "paths", "file", "files", "filepath", "filepaths", "targetfile", "targetfiles", "filename",
  "filenames", "directory", "dir", "dirpath", "folder", "targetdirectory", "uri", "uris"];
def key_name: ascii_downcase | gsub("[_-]"; "");
# The strings under a path key, at any depth, of the shared keys and $extra (the tool's own, as in tools.json).
def path_values($extra):
  ($extra | map(key_name)) as $own
  | [.. | objects | to_entries[] | select((.key | key_name) | IN(shared_path_keys[], $own[]))
     | .value | .. | strings | unq | .. | strings | select(length <= 4096) | file_name];
# The files an apply_patch text names: its Add, Update, Delete and Move lines.
def patch_files: [split("\n")[] | rtrimstr("\r") | capture("^\\*\\*\\* (?:Add File|Update File|Delete File|Move to): (?<p>.+)$")? | .p | file_name];

# The forms of a path the deny list is read against: as given, trimmed, with ~ and $HOME expanded, and joined to $base when
# relative, with . and .. resolved and slashes collapsed (also as a folder, with a slash at the end).
def path_forms($base; $home):
  . as $given
  | (gsub("^\\s+|\\s+$"; "") | sub("^file://"; "")) as $t
  | (if $t == "~" or ($t | startswith("~/")) then $home + $t[1:]
     elif $t | test("^\\$(HOME|\\{HOME\\})(/|$)") then $home + ($t | sub("^\\$(HOME|\\{HOME\\})"; ""))
     else $t end) as $x
  | (if $x == "" or ($x | startswith("/")) or $base == "" then $x else $base + "/" + $x end) as $abs
  | (if $abs | startswith("/")
     then "/" + ($abs | split("/") | reduce .[] as $s ([]; if $s == "" or $s == "." then . elif $s == ".." then .[:-1] else . + [$s] end) | join("/"))
     else $abs end) as $n
  | [$given, $t, $x, $n, $n + "/"] | map(select(. != "")) | unique;
