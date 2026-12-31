# The fields of a talk entry that may be printed to the session: each is checked, since a login, a file path in the kind or
# a link are written by others too. Shared by read-talk and cr-watch.
def safe_who: if type == "string" and test("^[A-Za-z0-9_.\\[\\]-]+$") then . else "?" end;
def safe_kind: if type != "string" then "comment"
  elif test("^(comment|thread comment|review \\([a-z ]+\\))$") or test("^thread comment on [A-Za-z0-9_./\\[\\]@+-]+$") then .
  elif startswith("thread comment") then "thread comment"
  elif startswith("review") then "review"
  else "comment" end;
def safe_url: if type == "string" and test("^https?://[A-Za-z0-9_./:#?=&%~+\\[\\]@-]+$") then . else "" end;
def safe_thread: if type == "string" and test("^[A-Za-z0-9_=+/:.-]+$") then . else null end;
def safe_time: if type == "string" and test("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$") then . else "" end;
def safe_by: if . == "owner" or . == "other" then . else "unknown" end;
# Not the signed-in account's own: someone else wrote it, or the host shows the account's text may have been changed.
def not_own($me): .who != $me or .written_by == "unknown" or .written_by == "other";
