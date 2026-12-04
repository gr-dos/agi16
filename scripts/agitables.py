"""The logic command tables in docs/COVERAGE.md, read strictly.

The one reader of those tables, shared by scripts/gen-cmdtab (which makes
src/cmdtab.c from them) and scripts/agi-opcodes (which decodes the
fixtures with them), so that the two cannot disagree. Each script loads
it with load(), which works under `python3 -I` and writes no bytecode.

    tables = agitables.read(path)   # or raises agitables.TableError
    tables.actions[3]               # ("assignn", "vn")
    tables.tests[14]                # ("said", "*")

An argument signature has one letter per argument byte, from
SIGNATURE_LETTERS (COVERAGE.md, "Actions"); a command with no arguments
is written "—" and read as ""; said, the one command with a variable
number of arguments, is written "variable" and read as "*". The actions
must be exactly 0-174 and the tests 1-18, each listed once.

This is a host-side tool. It is not part of agi16.exe.
"""

import re

ACTIONS = 175                   # 0-174
TESTS = 18                      # 1-18

# n number, v variable, f flag, m message, o animated object,
# i inventory item, s string, w word, c controller
SIGNATURE_LETTERS = "nvfmoiswc"

NO_ARGS = ("—",)
SAID = "said"


class TableError(Exception):
    pass


class Tables:
    def __init__(self, actions, tests):
        self.actions = actions
        self.tests = tests


def parse_args(path, num, name, cell):
    """The signature in a table cell: "" for none, "*" for said."""
    cell = cell.strip()
    if name == SAID:
        if cell != "variable":
            raise TableError("%s: said's arguments must be 'variable', not %r"
                             % (path, cell))
        return "*"
    if cell in NO_ARGS:
        return ""
    m = re.fullmatch(r"`([%s]+)`" % SIGNATURE_LETTERS, cell)
    if not m:
        raise TableError("%s: command %d (%s): bad argument signature %r "
                         "(letters %s, or — for none)"
                         % (path, num, name, cell, SIGNATURE_LETTERS))
    return m.group(1)


def read(path):
    actions, tests = {}, {}
    section = None
    with open(path, encoding="utf-8") as f:
        for line in f:
            if line.startswith("## "):
                section = line[3:].strip()
                continue
            cells = [c.strip() for c in line.strip().strip("|").split("|")]
            if not cells or not cells[0].isdigit():
                continue
            if section == "Actions":
                if len(cells) < 4:
                    raise TableError("%s: short action row: %s"
                                     % (path, line.strip()))
                num, name, args = int(cells[0]), cells[2], cells[3]
                table, kind = actions, "action"
            elif section and section.startswith("Conditions"):
                if len(cells) < 3:
                    raise TableError("%s: short test row: %s"
                                     % (path, line.strip()))
                num, name, args = int(cells[0]), cells[1], cells[2]
                table, kind = tests, "test"
            else:
                continue
            if not re.fullmatch(r"`[a-z0-9.]+`", name):
                raise TableError("%s: %s %d: bad name %r"
                                 % (path, kind, num, name))
            name = name.strip("`")
            if num in table:
                raise TableError("%s: %s %d listed twice" % (path, kind, num))
            table[num] = (name, parse_args(path, num, name, args))
    if sorted(actions) != list(range(ACTIONS)):
        raise TableError("%s: the actions must be 0-%d, each once"
                         % (path, ACTIONS - 1))
    if sorted(tests) != list(range(1, TESTS + 1)):
        raise TableError("%s: the tests must be 1-%d, each once"
                         % (path, TESTS))
    return Tables(actions, tests)
