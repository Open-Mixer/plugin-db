#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Pau Aliagas <linuxnow@gmail.com>
"""Stage our domains with the domains they require, for omx-contract to read as one contract directory.

    contract-read.py <our domains> <installed contract directory> <staged directory>

A domain's info.x-requires names the domains its words are taken from (format takes the words of omx-contract's term),
and omx-contract refuses to read it without them. Only those are copied from the installed directory: another owner's
installed files, theirs to keep valid, never decide a check of ours. A required domain that is not installed is an error."""
import json
import os
import shutil
import sys

ours, installed, staged = sys.argv[1:]
shutil.rmtree(staged, ignore_errors=True)
shutil.copytree(ours, staged)
todo = sorted(d for d in os.listdir(staged) if os.path.isfile(os.path.join(staged, d, d + ".json")))
if not todo:
    sys.exit(f"contract-read: {ours} holds no domain")
while todo:
    name = todo.pop()
    with open(os.path.join(staged, name, name.split("/")[-1] + ".json"), encoding="utf-8") as f:
        requires = json.load(f)["info"].get("x-requires", [])
    for want in requires:
        if os.path.isdir(os.path.join(staged, want)):
            continue
        if not os.path.isdir(os.path.join(installed, want)):
            sys.exit(f"contract-read: {name} requires the domain {want}, which {installed} does not hold")
        shutil.copytree(os.path.join(installed, want), os.path.join(staged, want))
        todo.append(want)
