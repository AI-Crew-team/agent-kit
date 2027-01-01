# shellcheck shell=bash
# shellcheck disable=SC2034,SC2154  # state, token and the rest are shared with the suites that source this file; tmp is theirs
# A stub Lanify server for the suites of the Lanify tracker: python3 on 127.0.0.1, a free port. Source it after lib.sh, with $tmp set.
#   lanify_stub_start   starts it; sets state, token, url, reqfile and stubpid. The caller's trap kills $stubpid.
# The workspace `demo`, the projects `DEM` and `OTH`, the lanes, the labels and the token are made up.
# Modes (file $state/mode, read on every request). For every request: down (HTTP 502), oddshape (lanes is not a list).
# The file $state/access holds what the token may do (READ; READ_WRITE when it is missing).
# For mutations only: ok, http502, http400, gqlerror, forbidden, stale, tokencode, oddcode, drop (applied, then no answer),
# race (a person edits the task just before the update lands), mangle (the update is stored with other text).
# A request whose types, fields, arguments or input keys do not fit lanify/schema.py is answered with HTTP 422 (INVALID), as Lanify does, and nothing
# is read or written. A request with no `{`, which only a suite's own peek sends, is not checked.
# The file $state/seed, when there, becomes the description of DEM-1 before the next request, and is removed.
readonly STUB_HUMAN_EDIT="edited by a person"
readonly STUB_WAIT_TRIES=100
readonly STUB_WAIT_SLEEP=0.1
token="lan_FAKEtoken0123456789SECRETvalue"      # gitleaks:allow, a fake value for the tests

lanify_stub_start() {
  local i
  state="$tmp/state"; reqfile="$state/requests.jsonl"; mkdir -p "$state"
  cat >"$tmp/stub.py" <<'STUB_EOF'
import importlib.util, json, os, re, sys
from http.server import BaseHTTPRequestHandler, HTTPServer

state_dir, expected_token, human_edit = sys.argv[1], sys.argv[2], sys.argv[3]
spec = importlib.util.spec_from_file_location("lanify_schema", sys.argv[4])
schema = importlib.util.module_from_spec(spec)
spec.loader.exec_module(schema)
OP_RE = re.compile(r"^\s*(query|mutation)\s+(\w+)", re.MULTILINE)
LANES = [("Backlog", "BACKLOG"), ("Todo", "TODO"), ("Doing", "DOING"), ("Review", "REVIEW"), ("Done", "DONE")]
LABELS = ["Bug", "Critical"]
lanes = [{"id": "lane-%d" % (i + 1), "name": n, "status": s, "position": i} for i, (n, s) in enumerate(LANES)]
labels = [{"id": "label-%d" % (i + 1), "name": n, "color": "GRAY"} for i, n in enumerate(LABELS)]
PROJECTS = {"project-1": "DEM", "project-2": "OTH"}
tasks, counters = [], {pid: 1 for pid in PROJECTS}

def add_task(title, description, size, lane_name, parent_id=None, project_id="project-1"):
    lane = next(l for l in lanes if l["name"] == lane_name)
    n = counters[project_id]; counters[project_id] += 1
    prefix = "task" if project_id == "project-1" else project_id + "-task"
    t = {"id": "%s-%d" % (prefix, n), "identifier": "%s-%d" % (PROJECTS[project_id], n), "project_id": project_id, "title": title, "description": description, "size": size,
         "lane_id": lane["id"], "label_ids": [], "parent_id": parent_id, "revision": 0}
    tasks.append(t)
    return t

add_task("First item", "Describe the first thing.", "M", "Backlog")
add_task("Small item", "A quick one about printers.", "S", "Doing")
add_task("Item without size", "No estimate yet.", None, "Todo")
add_task("Finished thing", "Already shipped printers.", "L", "Done")
add_task("Other first item", "It lives in the second project.", "S", "Backlog", project_id="project-2")

def mode():
    try:
        return open(os.path.join(state_dir, "mode")).read().strip() or "ok"
    except OSError:
        return "ok"

def view(t):
    lane = next(l for l in lanes if l["id"] == t["lane_id"])
    return {"id": t["id"], "identifier": t["identifier"], "title": t["title"], "description": t["description"],
            "size": t["size"], "done": lane["status"] == "DONE", "parentId": t["parent_id"],
            "parentIdentifier": next((x["identifier"] for x in tasks if x["id"] == t["parent_id"]), None),
            "revision": t.get("revision", 0),
            "lane": {"id": lane["id"], "name": lane["name"], "status": lane["status"]},
            "labelIds": list(t["label_ids"])}

def relations(t):
    # $state/relations.json: {"DEM-6": [{"kind": "BLOCKS", "outgoing": false, "other": "DEM-5"}]}
    try:
        listed = json.load(open(os.path.join(state_dir, "relations.json"))).get(t["identifier"], [])
    except OSError:
        return []
    return [{"id": "relation-%d" % i, "kind": r["kind"], "outgoing": r["outgoing"],
             "other": view(next((x for x in tasks if x["identifier"] == r["other"]), t) )
             if any(x["identifier"] == r["other"] for x in tasks) else {"identifier": r["other"]}}
            for i, r in enumerate(listed)]

def project(pid):
    return {"id": pid, "name": "Project " + PROJECTS[pid], "key": PROJECTS[pid], "lanes": lanes, "labels": labels}

def err(message, code):
    return {"errors": [{"message": message, "extensions": {"code": code}}], "data": None}

def access():
    try:
        return open(os.path.join(state_dir, "access")).read().strip()
    except OSError:
        return "READ_WRITE"

def read(name, v, q=""):
    # an adapter may name its own operation: the field it asks decides
    if name not in ("AgentWorkspace", "AgentProject", "TaskByIdentifier", "ProjectTasks"):
        name = "TaskByIdentifier" if "taskByIdentifier" in q else "ProjectTasks" if "tasks(" in q else name
    if name == "AgentWorkspace":
        return {"data": {"agentViewer": {"connection": {"access": access()}, "workspace": {"slug": "demo", "name": "Demo Team"}}}}
    if name == "AgentProject":
        return {"data": {"agentViewer": {"workspace": {"id": "ws-1", "slug": "demo", "projects": [project(pid) for pid in PROJECTS]}}}}
    if name == "TaskByIdentifier":
        found = next((t for t in tasks if t["project_id"] == v.get("projectId") and t["identifier"] == v.get("identifier")), None)
        if not found:
            return {"data": {"taskByIdentifier": None}}
        return {"data": {"taskByIdentifier": {"task": view(found), "relations": relations(found),
                                             "subtasks": [view(t) for t in tasks if t["parent_id"] == found["id"]]}}}
    if name == "ProjectTasks":
        if v.get("projectId") not in PROJECTS:
            return err("project not found", "NOT_FOUND")
        return {"data": {"tasks": [view(t) for t in tasks if t["project_id"] == v["projectId"]]}}
    return err("unknown query %s" % name, "INVALID")

def mutate(name, v):
    if name == "CreateTask":
        inp = v.get("input") or {}
        lane = next((l for l in lanes if l["id"] == inp.get("laneId")), None)
        if lane is None or inp.get("projectId") not in PROJECTS or not inp.get("title"):
            return err("invalid input", "INVALID")
        t = add_task(inp["title"], inp.get("description") or "", inp.get("size"), lane["name"], inp.get("parentId"), inp["projectId"])
        t["label_ids"] = list(inp.get("labelIds") or [])
        return {"data": {"createTask": view(t)}}
    if name == "MoveTasks":
        ids = v.get("ids") or []
        lane = next((l for l in lanes if l["id"] == v.get("laneId")), None)
        if lane is None or not ids:
            return err("invalid input", "INVALID")
        moved = []
        for tid in ids:
            t = next((x for x in tasks if x["id"] == tid), None)
            if t is None:
                return err("task not found", "NOT_FOUND")
            t["lane_id"] = lane["id"]
            moved.append(view(t))
        return {"data": {"moveTasks": moved}}
    if name == "UpdateTask":
        tid = v.get("id")
        revision = v.get("revision")
        t = next((x for x in tasks if x["id"] == tid), None)
        if t is None:
            return err("task not found", "NOT_FOUND")
        if mode() == "race":
            t["description"] = human_edit
            t["revision"] = t.get("revision", 0) + 1
        if t.get("revision", 0) != revision:
            return err("the task changed", "STALE_REVISION")
        inp = v.get("input") or {}
        if "description" in inp:
            t["description"] = inp["description"] + (" mangled" if mode() == "mangle" else "")
        t["revision"] = t.get("revision", 0) + 1
        return {"data": {"updateTask": view(t)}}
    return err("unknown operation %s" % name, "INVALID")

class H(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass
    def send(self, status, payload):
        raw = json.dumps(payload).encode()
        self.send_response(status); self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(raw))); self.end_headers(); self.wfile.write(raw)
    def do_POST(self):
        raw = self.rfile.read(int(self.headers.get("Content-Length") or 0)).decode()
        try:
            body = json.loads(raw)
        except ValueError:
            body = {"unparsed": raw}
        with open(os.path.join(state_dir, "requests.jsonl"), "a") as log:
            log.write(json.dumps({"method": "POST", "path": self.path, "auth": self.headers.get("Authorization", ""),
                                  "content_type": self.headers.get("Content-Type", ""), "body": body}) + "\n")
        if self.path != "/graphql":
            return self.send(404, {"error": "not found"})
        if self.headers.get("Authorization", "") != "Bearer " + expected_token:
            return self.send(200, err("sign in first", "UNAUTHENTICATED"))
        seed = os.path.join(state_dir, "seed")
        if os.path.exists(seed):
            with open(seed, newline="") as f:
                tasks[0]["description"] = f.read()
            tasks[0]["revision"] += 1
            os.remove(seed)
        q = body.get("query", "") if isinstance(body, dict) else ""
        v = (body.get("variables") if isinstance(body, dict) else None) or {}
        f = OP_RE.search(q)
        if f is None:
            return self.send(200, err("no operation", "INVALID"))
        m = mode()
        if m == "down":
            return self.send(502, {"error": "bad gateway"})
        if m == "oddshape":
            return self.send(200, {"data": {"agentViewer": {"workspace": {"id": "ws-1", "slug": "demo", "projects": [
                {"id": "project-1", "key": "DEM", "lanes": "none", "labels": []}]}}}})
        wrong = schema.problem(q, v) if "{" in q else None
        if wrong:
            return self.send(422, err(wrong, "INVALID"))
        if f.group(1) == "query":
            return self.send(200, read(f.group(2), v, q))
        if m == "http502":
            return self.send(502, {"error": "bad gateway"})
        if m == "gqlerror":
            return self.send(200, err("something broke", "INTERNAL"))
        if m == "forbidden":
            return self.send(200, err("this agent may only read", "FORBIDDEN"))
        if m == "stale":
            return self.send(200, err("the task changed", "STALE_REVISION"))
        if m == "http400":
            return self.send(400, err("bad input", "INVALID"))
        if m == "tokencode":   # a server that echoes the token as the error code
            return self.send(200, err(expected_token, expected_token))
        if m == "oddcode":
            return self.send(200, err("odd", "NOT A CODE\n\x1b[31mred"))
        result = mutate(f.group(2), v)
        if m == "drop":
            self.close_connection = True
            self.connection.close()
            return
        return self.send(200, result)

srv = HTTPServer(("127.0.0.1", 0), H)
open(os.path.join(state_dir, "port"), "w").write(str(srv.server_address[1]))
srv.serve_forever()
STUB_EOF
  python3 -I "$tmp/stub.py" "$state" "$token" "$STUB_HUMAN_EDIT" "$src/tests/lib/lanify/schema.py" >"$tmp/stub.out" 2>&1 &
  stubpid=$!
  for ((i = 0; i < STUB_WAIT_TRIES; i++)); do [ -s "$state/port" ] && break; sleep "$STUB_WAIT_SLEEP"; done
  [ -s "$state/port" ] || { echo "  the stub server did not start: $(cat "$tmp/stub.out")"; exit 1; }
  url="http://127.0.0.1:$(cat "$state/port")"
}
setmode() { printf '%s' "$1" >"$state/mode"; }
nreq() { if [ -f "$reqfile" ]; then wc -l <"$reqfile" | tr -d ' '; else echo 0; fi; }
mutations() { [ -f "$reqfile" ] && jq -c 'select((.body.query? // "") | test("^\\s*mutation"))' "$reqfile"; }
nmut() { { mutations || true; } | wc -l | tr -d ' '; }
lastmut() { mutations | tail -n 1; }
