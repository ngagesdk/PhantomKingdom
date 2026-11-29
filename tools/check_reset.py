#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Checks that pk_reset_all() (src/core/pk_reset.h) covers every static
and global variable of the engine library.

The iOS app runs the game's main() more than once in one process, so
every variable must be set back to its initial value by the
pk_reset_<module>() function of its source file. This lists the variables
of the built library with objdump (GNU binutils, ELF) and looks for each
name in that function. Run it after a Linux build:

    python3 tools/check_reset.py build/libpkcore.a
"""
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, 'src')
# host configuration that is meant to survive a new start (pk_host.h)
EXEMPT = {'pk_host.c'}


def sources():
    found = {}
    for base, _, files in os.walk(SRC):
        for f in files:
            if f.endswith('.c'):
                found[f] = os.path.join(base, f)
    return found


def reset_body(path):
    text = open(path, encoding='utf-8').read()
    m = re.search(r'\bvoid pk_reset_(\w+)\(void\)\s*\{(.*?)\n\}', text, re.S)
    return (m.group(1), m.group(2)) if m else (None, None)


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    out = subprocess.run(['objdump', '-t'] + sys.argv[1:], check=True,
                         capture_output=True, text=True).stdout
    srcs = sources()
    modules = open(os.path.join(SRC, 'core', 'pk_reset.h'), encoding='utf-8').read()
    obj, errors, checked = None, [], 0
    for line in out.splitlines():
        m = re.match(r'^(?:.*\()?([\w.-]+?)(?:\.c)?\.o\)?:\s+file format', line)
        if m:
            obj = m.group(1) + '.c'
            continue
        parts = line.split()
        if obj is None or len(parts) < 5 or parts[-3] not in ('.data', '.bss') or 'O' not in parts[1:-3]:
            continue
        name = parts[-1]
        if obj in EXEMPT:
            continue
        if obj not in srcs:
            errors.append('%s: source of %s not found' % (name, obj))
            continue
        checked += 1
        if '.' in name:
            errors.append('%s: function-local static %s; move it to file scope and reset it'
                          % (obj, name.split('.')[0]))
            continue
        module, body = reset_body(srcs[obj])
        if body is None:
            errors.append('%s: no pk_reset_<module>() for %s' % (obj, name))
        elif not re.search(r'\b%s\b' % re.escape(name), body):
            errors.append('%s: %s is not reset in pk_reset_%s()' % (obj, name, module))
        elif not re.search(r'X\(%s\)' % module, modules):
            errors.append('%s: pk_reset_%s() is not listed in PK_RESET_MODULES' % (obj, module))
    for e in errors:
        print('error: ' + e)
    print('%d variables checked, %d problems' % (checked, len(errors)))
    sys.exit(1 if errors or checked == 0 else 0)


if __name__ == '__main__':
    main()
