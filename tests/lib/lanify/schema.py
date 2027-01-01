"""The part of Lanify's GraphQL schema that the tracker adapter uses, and a check of one operation against it.

The stub server refuses what this refuses, as the real server does. A query or mutation that asks for something new
needs it here, copied from Lanify's contracts/api/*.graphqls.
Run alone: the operation on stdin; prints the first problem and exits 1, else exits 0.
"""
import re
import sys

SCALARS = {"ID", "String", "Int", "Boolean", "DateTime"}
ENUMS = {"TaskSize", "LaneStatus", "RelationKind", "AgentAccess"}

ROOTS = {
    "query": {
        "agentViewer": ({}, "AgentViewer!"),
        "tasks": ({"projectId": "ID!", "archived": "Boolean!"}, "[Task!]!"),
        "taskByIdentifier": ({"projectId": "ID!", "identifier": "String!"}, "TaskDetail"),
    },
    "mutation": {
        "createTask": ({"input": "NewTaskInput!"}, "Task!"),
        "updateTask": ({"id": "ID!", "revision": "Int!", "input": "TaskPatchInput!"}, "Task!"),
        "moveTasks": ({"ids": "[ID!]!", "laneId": "ID!", "beforeTaskId": "ID", "expected": "[ExpectedRevision!]"}, "[Task!]!"),
    },
}
# arguments with a default: they may be left out although their type is non-null
DEFAULTED = {"archived"}

TYPES = {
    "AgentViewer": {"connection": "AgentConnection!", "workspace": "Workspace!"},
    "AgentConnection": {"access": "AgentAccess!"},
    "Workspace": {"id": "ID!", "slug": "String!", "name": "String!", "projects": "[Project!]!"},
    "Project": {"id": "ID!", "key": "String!", "name": "String!", "lanes": "[Lane!]!", "labels": "[Label!]!"},
    "Lane": {"id": "ID!", "name": "String!", "status": "LaneStatus!", "position": "Int!"},
    "Label": {"id": "ID!", "name": "String!"},
    "Task": {"id": "ID!", "identifier": "String!", "title": "String!", "description": "String!", "revision": "Int!",
             "size": "TaskSize", "lane": "Lane!", "done": "Boolean!", "archivedAt": "DateTime", "parentId": "ID"},
    "TaskDetail": {"task": "Task!", "subtasks": "[Task!]!", "relations": "[Relation!]!"},
    "Relation": {"kind": "RelationKind!", "outgoing": "Boolean!", "other": "Task!"},
}

INPUTS = {
    "NewTaskInput": {"projectId": "ID!", "title": "String!", "description": "String", "laneId": "ID", "assigneeId": "ID",
                     "size": "TaskSize", "labelIds": "[ID!]", "parentId": "ID", "acceptance": "[AcceptanceInput!]"},
    "TaskPatchInput": {"title": "String", "description": "String", "laneId": "ID", "assigneeId": "ID", "size": "TaskSize",
                       "labelIds": "[ID!]", "autoClose": "Boolean", "acceptance": "[AcceptanceInput!]"},
    "ExpectedRevision": {"taskId": "ID!", "revision": "Int!"},
    "AcceptanceInput": {"id": "ID", "text": "String!", "done": "Boolean!"},
}

TOKEN_RE = re.compile(r"[A-Za-z_]\w*|[$(){}\[\]:!]|[^\s,]")

NON_NULL = "!"
LIST_OPEN, LIST_CLOSE = "[", "]"
ARGS_OPEN, ARGS_CLOSE = "(", ")"
BODY_OPEN, BODY_CLOSE = "{", "}"
VARIABLE_MARK = "$"
COLON = ":"
TYPE_MARKS = LIST_OPEN + LIST_CLOSE + NON_NULL
LIST_OF = LIST_OPEN + "%s" + LIST_CLOSE
PATH_OF = "%s.%s"

SAY_EXPECTED = "expected %s, got %s"
SAY_MORE = "more"
SAY_END = "the end"
SAY_UNKNOWN_TYPE = "unknown type %s"
SAY_NOT_OPERATION = "not a query or a mutation: %s"
SAY_TRAILING = "text after the operation: %s"
SAY_UNUSED = "unused variable $%s"
SAY_NO_FIELD = "%s has no field %s"
SAY_NO_SUBFIELDS = "%s.%s has no fields of its own"
SAY_NO_ARGUMENT = "%s has no argument %s"
SAY_UNDECLARED = "variable $%s is not declared"
SAY_MISMATCH = "$%s is %s, %s(%s:) wants %s"
SAY_MISSING_ARGUMENT = "%s needs the argument %s"
SAY_NULL = "%s is null"
SAY_NOT_OBJECT = "%s is not an object"


class Invalid(Exception):
    pass


def named(type_ref):
    return type_ref.strip(TYPE_MARKS)


def required(type_ref):
    return type_ref.endswith(NON_NULL)


def fits(declared, wanted):
    """A variable of type `declared` may stand where `wanted` is asked: the same type, or a stricter one."""
    return declared in (wanted, wanted + NON_NULL)


class Check:
    def __init__(self, query):
        self.tokens = TOKEN_RE.findall(query)
        self.variables = {}
        self.used = set()

    def peek(self):
        return self.tokens[0] if self.tokens else ""

    def take(self, wanted=None):
        if not self.tokens or (wanted and self.tokens[0] != wanted):
            raise Invalid(SAY_EXPECTED % (wanted or SAY_MORE, self.peek() or SAY_END))
        return self.tokens.pop(0)

    def type_ref(self):
        if self.peek() == LIST_OPEN:
            self.take()
            ref = LIST_OF % self.type_ref()
            self.take(LIST_CLOSE)
        else:
            ref = self.take()
            if ref not in SCALARS | ENUMS | set(INPUTS):
                raise Invalid(SAY_UNKNOWN_TYPE % ref)
        if self.peek() == NON_NULL:
            ref += self.take()
        return ref

    def operation(self):
        kind = self.take()
        if kind not in ROOTS:
            raise Invalid(SAY_NOT_OPERATION % kind)
        self.take()  # the operation's own name
        if self.peek() == ARGS_OPEN:
            self.take()
            while self.peek() != ARGS_CLOSE:
                self.take(VARIABLE_MARK)
                name = self.take()
                self.take(COLON)
                self.variables[name] = self.type_ref()
            self.take(ARGS_CLOSE)
        self.selection(kind, ROOTS[kind])
        if self.tokens:
            raise Invalid(SAY_TRAILING % self.peek())
        unused = set(self.variables) - self.used
        if unused:
            raise Invalid(SAY_UNUSED % sorted(unused)[0])

    def selection(self, owner, fields):
        self.take(BODY_OPEN)
        while self.peek() != BODY_CLOSE:
            name = self.take()
            if name not in fields:
                raise Invalid(SAY_NO_FIELD % (owner, name))
            args, result = fields[name]
            self.arguments(name, args)
            inner = named(result)
            if inner in TYPES:
                self.selection(inner, {k: ({}, v) for k, v in TYPES[inner].items()})
            elif self.peek() == BODY_OPEN:
                raise Invalid(SAY_NO_SUBFIELDS % (owner, name))
        self.take(BODY_CLOSE)

    def arguments(self, field, args):
        given = set()
        if self.peek() == ARGS_OPEN:
            self.take()
            while self.peek() != ARGS_CLOSE:
                arg = self.take()
                self.take(COLON)
                self.take(VARIABLE_MARK)
                var = self.take()
                if arg not in args:
                    raise Invalid(SAY_NO_ARGUMENT % (field, arg))
                if var not in self.variables:
                    raise Invalid(SAY_UNDECLARED % var)
                if not fits(self.variables[var], args[arg]):
                    raise Invalid(SAY_MISMATCH % (var, self.variables[var], field, arg, args[arg]))
                given.add(arg)
                self.used.add(var)
            self.take(ARGS_CLOSE)
        for arg, type_ref in args.items():
            if required(type_ref) and arg not in given and arg not in DEFAULTED:
                raise Invalid(SAY_MISSING_ARGUMENT % (field, arg))


def check_value(path, value, type_ref):
    if value is None:
        if required(type_ref):
            raise Invalid(SAY_NULL % path)
        return
    type_ref = type_ref.rstrip(NON_NULL)
    if type_ref.startswith(LIST_OPEN):
        for item in value if isinstance(value, list) else [value]:
            check_value(path, item, type_ref[1:-1])
        return
    if type_ref not in INPUTS:
        return
    fields = INPUTS[type_ref]
    if not isinstance(value, dict):
        raise Invalid(SAY_NOT_OBJECT % path)
    for key in value:
        if key not in fields:
            raise Invalid(SAY_NO_FIELD % (type_ref, key))
    for key, inner in fields.items():
        if key in value or required(inner):
            check_value(PATH_OF % (path, key), value.get(key), inner)


def problem(query, variables=None):
    """The first thing Lanify would refuse, or None. `variables` is checked only when given."""
    check = Check(query)
    try:
        check.operation()
        if variables is not None:
            for name, type_ref in check.variables.items():
                check_value(VARIABLE_MARK + name, variables.get(name), type_ref)
    except Invalid as error:
        return str(error)
    return None


if __name__ == "__main__":
    found = problem(sys.stdin.read())
    if found:
        print(found)
        sys.exit(1)
