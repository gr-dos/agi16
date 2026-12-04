/*
 * cmdtab.h - the logic command tables (src/cmdtab.c, generated from
 * docs/COVERAGE.md by scripts/gen-cmdtab)
 */

#ifndef AGI16_CMDTAB_H
#define AGI16_CMDTAB_H

#define CMD_ACTIONS 175         /* 00-AE */
#define CMD_TESTS   19          /* 1-18; 0 does not exist */

#define CMD_SAID    14          /* the test with variable arguments */

struct cmd {
    const char *name;           /* NULL for a number that is no command */
    const char *args;           /* a letter per argument byte (COVERAGE.md),
                                   or "*" for said */
};

extern const struct cmd cmd_actions[CMD_ACTIONS];
extern const struct cmd cmd_tests[CMD_TESTS];

#endif
