"""The oracle scenarios (docs/ORACLES.md, "Scenarios"), shared by
scripts/oracle-compare and scripts/screens-manifest: each a game, the
keys agi16 is given, the keys and screenshots the oracle is given, and
each screenshot's references; and how their games are built.

This is a host-side test module. It is not part of agi16.exe.
"""

import os
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
TOP = os.path.dirname(HERE)
# the Questive fixtures each scenario's games are built with
FIXTURE_GAMES = ("hello", "room", "ego", "world")

# NAME: (game, agi16 cycles, agi16 key script lines, oracle script
# lines, {shot: [references]}[, variants]). A reference is "cap:CYCLE" (agi16's
# capture at that cycle, taken by the key script built here), or
# "mapvis:MAP" / "mappri:MAP" (tests/expect/MAP). Times are in ms after
# the oracle's window appears; agi16 runs v10 = 2 as 10 cycles a second,
# and so does an interpreter that keeps time, so each shot is taken well
# after the screen it wants has become still. With variants V, agi16
# runs the key script V times, the lines from cycle 3 on 0 to V - 1
# cycles later, and "cap:C" names each run's capture.

SCENARIOS = {
    "hello": ("hello", 3,
              ["2 capture", "2 reply enter"],
              ["3000 shot window"],
              {"window": ["cap:2"]}),
    # room's logic quits (quit(1)) when its window closes
    "room": ("room", 3,
             ["2 capture", "2 reply enter"],
             ["3000 shot window"],
             {"window": ["cap:2"]}),
    # ego's cel cycles while it stands, and while it is blocked
    "ego": ("ego", 323,
            ["2 capture", "2 reply enter", "4 capture", "5 capture",
             "6 capture",
             "10 key up", "60 capture", "61 capture",
             "62 capture", "70 key left", "100 capture",
             "101 capture", "102 capture", "110 key down",
             "200 capture", "201 capture", "202 capture",
             "210 key right", "320 capture", "321 capture",
             "322 capture"],
            ["3000 shot window", "3500 key Return", "5000 shot start",
             "5500 key Up", "10500 shot up", "11000 key Left",
             "13500 shot left", "14000 key Down", "22000 shot down",
             "22500 key Right", "32000 shot right"],
            {"window": ["cap:2"], "start": ["cap:4", "cap:5", "cap:6"],
             "up": ["cap:60", "cap:61", "cap:62"],
             "left": ["cap:100", "cap:101", "cap:102"],
             "down": ["cap:200", "cap:201", "cap:202"],
             "right": ["cap:320", "cap:321", "cap:322"]}),
    # Alt-Z is set.key's controller 1 in Questive's logic 0: quit(0),
    # whose prompt Esc answers
    "quit": ("ego", 5,
             ["2 capture", "2 reply enter", "4 key 0 44", "4 capture",
              "4 reply esc"],
             ["3000 shot window", "3500 key Return", "4500 key alt+z",
              "6000 shot prompt"],
             {"window": ["cap:2"], "prompt": ["cap:4"]},
             3),    # ego's cel under the prompt: as for world
    "world": ("world", 87,
              ["2 capture", "2 reply enter", "4 key right",
               "79 capture", "79 reply enter", "81 key left",
               "85 capture", "85 reply enter"],
              ["3000 shot room1", "3500 key Return", "4000 key Right",
               "14000 shot room2", "14500 key Return", "15000 key Left",
               "19000 shot back"],
              {"room1": ["cap:2"], "room2": ["cap:79"],
               "back": ["cap:85"]},
              3),   # ego's cel on arrival depends on the cycle Right
                    # was pressed: variants 1 and 2 press it later
    # CONTROL's branches (or, not, else, goto, short-circuits), each
    # branch's variable shown in a window: "1 2 1 2 1 1 0 1 0 1"
    "tcontrol": ("tcontrol", 2,
                 ["1 capture", "1 reply enter"],
                 ["3000 shot window"],
                 {"window": ["cap:1"]}),
    # windows and pictures not shown (make-fixtures, TEXT_GAMES): cycle 2
    # a window over blue drawn but not shown; 3 a window left up (f15),
    # replaced by 4's; 5 show.pic; 6 a window left up, 7 draw.pic (not
    # shown) under it, replaced by 8's. What is left after 8's closes
    # differs in 2.936 (docs/ORACLES.md): no screenshot of it yet
    "tvis": ("tvis", 9,
             ["2 capture", "2 reply enter", "4 capture", "4 reply enter",
              "8 capture", "8 reply enter"],
             ["3000 shot w2", "3500 key Return", "5500 shot w4",
              "6000 key Return", "8000 shot w8", "8500 key Return"],
             {"w2": ["cap:2"], "w4": ["cap:4"], "w8": ["cap:8"]}),
    # tmsg's windows (TMSG) of cycles 4-6: a hard break, an escaped
    # space and too verbose, each waiting for a key. Cycle 2's (\%x) differs in 2.936
    # and leaves a mark that cycle 3's shows (docs/ORACLES.md), so both
    # are answered but not shot; from cycle 7 on, not yet
    "tmsg": ("tmsg", 7,
             ["2 reply enter", "3 reply enter",
              "4 capture", "4 reply enter", "5 capture", "5 reply enter",
              "6 capture", "6 reply enter"],
             ["3500 key Return", "5500 key Return",
              "7000 shot m4", "7500 key Return",
              "9000 shot m5", "9500 key Return", "11000 shot m6",
              "11500 key Return"],
             {"m%d" % c: ["cap:%d" % c] for c in (4, 5, 6)}),
}
# agi16's own capture of each screenshot whose references are only maps
# (tests/expect/pics): what an approved screenshot is compared with
# (agi16_refs), while the map stays a check of the approval itself
AGI16_CAPS = {}
for _p in ("lines", "fill", "pens", "ctrl"):
    AGI16_CAPS["p" + _p] = {"pic": ["cap:1"]}
    AGI16_CAPS["pr" + _p] = {"pri": ["cap:1"]}
    SCENARIOS["p" + _p] = ("p" + _p, 2, ["1 capture"],
                           ["2500 shot pic"],
                           {"pic": ["mapvis:pics/p%s.map" % _p]})
    SCENARIOS["pr" + _p] = ("pr" + _p, 1,
                            ["1 capture", "1 reply 97 30"],
                            ["2500 shot pri"],
                            {"pri": ["mappri:pics/p%s.map" % _p]})
for _n in range(3):
    SCENARIOS["qpri%d" % _n] = ("qpri%d" % _n, 1,
                                ["1 capture", "1 reply 97 30"],
                                ["2500 shot pri"], {"pri": ["cap:1"]})


def variants(name):
    return SCENARIOS[name][5] if len(SCENARIOS[name]) > 5 else 1


def shifted(cycle, v):
    """A key script's cycle in variant v: from cycle 3 on (after the
    first window closes), v cycles later."""
    return cycle + v if cycle >= 3 else cycle


def build_games(work):
    """Every scenario's game in work/GAME: the Questive fixtures, copied,
    and the hand-written games of scripts/make-fixtures. The output of
    make-fixtures on failure, or None."""
    for game in FIXTURE_GAMES:
        shutil.copytree(os.path.join(TOP, "tests", "fixtures", game),
                        os.path.join(work, game))
    r = subprocess.run((sys.executable, "-I",
                        os.path.join(HERE, "make-fixtures"), work),
                       capture_output=True, text=True)
    return (r.stdout + r.stderr).strip() if r.returncode else None


def agi16_refs(name, shot):
    """agi16's captures ("cap:CYCLE") of a screenshot: its cap
    references, or AGI16_CAPS's."""
    caps = [r for r in SCENARIOS[name][4][shot] if r.startswith("cap:")]
    return caps or AGI16_CAPS[name][shot]


def map_refs(name, shot):
    """A screenshot's hand-authored map references."""
    return [r for r in SCENARIOS[name][4][shot] if r.startswith("map")]


def oracle_script(name):
    """The oracle's script of a scenario, as lines."""
    return SCENARIOS[name][3]


def shots(name):
    """A scenario's screenshots, in order."""
    return list(SCENARIOS[name][4])
