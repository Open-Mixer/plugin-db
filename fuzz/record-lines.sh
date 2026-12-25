#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Pau Aliagas <linuxnow@gmail.com>
#
# make test-fuzz-record-lines: EVERY RECORD STILL NAMES ITS LINE. Each `mutant: <path>:<line> `<old>` -> `<new>``
# record of the harnesses (fuzz/checks.awk) must find <old> exactly once on <path>:<line>, and so must the change each
# patch of fuzz/sabotage/ names in its header, whose check must be an abort() of its harness. Before that the ratchet:
# a check with no record and no `not a property:` line, or with lines not of the form, is red.
#
# It needs no compiler and no git, so make test holds it, and public-sources.yml on every pull request: a change to
# include/ that moves a line a record names is red in its own pull request, not first at the tag's fuzz run. make
# fuzz-records runs it before it builds a mutant.
#
# Usage: sh fuzz/record-lines.sh
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT" || exit 1
T="make test-fuzz-record-lines"
us=$(printf '\037')
CHECKED=$(grep -l 'abort()' fuzz/*.c fuzz/*.h | sort)
[ -n "$CHECKED" ] || { echo "$T: RED -- no file of fuzz/ holds an abort()"; exit 1; }

# read_checks <awk option>...: fuzz/checks.awk over every source
read_checks() {
	for f in $CHECKED; do
		awk '{ print NR "|0|" $0 }' "$f" | awk -v file="$f" "$@" -f fuzz/checks.awk || return 1
	done
}

checks=$(read_checks) || { echo "$T: RED -- fuzz/checks.awk failed"; exit 1; }
bad=$(printf '%s\n' "$checks" | awk -F: '$5 == "NONE" || $5 == "BAD" { print "  " $1 ":" $3 " (" $5 ")" }')
if [ -n "$bad" ]; then
	echo "$bad"
	echo "$T: RED -- checks with no record and no 'not a property' line, or records not of the form"
	exit 1
fi
list=$(read_checks -v records=1 -v sep="$us") || { echo "$T: RED -- fuzz/checks.awk failed"; exit 1; }
[ -n "$list" ] || { echo "$T: RED -- no record"; exit 1; }

n=0
patches=0
red=0
# <old> exactly once on line <line> of <path>, as fuzz/records.sh requires before it applies the change
on_line() {
	who=$1 path=$2 line=$3 old=$4
	if [ ! -f "$path" ]; then
		echo "$who: $path is not a file of the tree"
	elif ! OLD=$old awk -v l="$line" '
		BEGIN { old = ENVIRON["OLD"]; bad = 1 }
		NR == l {
			n = 0; t = $0
			while ((i = index(t, old)) > 0) { n++; t = substr(t, i + length(old)) }
			bad = (n != 1)
		}
		END { exit bad }' "$path"; then
		now=$(grep -n -F -- "$old" "$path" | cut -d: -f1 | tr '\n' ' ')
		echo "$who: \`$old\` is not once on $path:$line (it is on line ${now:-none})"
	else
		return 0
	fi
	red=$((red + 1))
}

while IFS=$us read -r file at path line old _new _input; do
	n=$((n + 1))
	on_line "$file:$at" "$path" "$line" "$old"
done <<EOF
$list
EOF

# the header of a patch: Breaks the check of <file>:<abort line> (`<old>` is ... at <path>:<line>).
for p in fuzz/sabotage/*.patch; do
	[ -f "$p" ] || continue
	patches=$((patches + 1))
	row=$(sed -n "s|^Breaks the check of \(fuzz/[^ :]*:[0-9]*\) (\`\([^\`]*\)\` is .* at \([^ :]*\):\([0-9]*\))\.\$|\1$us\3$us\4$us\2|p" "$p")
	if [ -z "$row" ]; then
		echo "$p: its header names no check and no line"
		red=$((red + 1))
		continue
	fi
	IFS=$us read -r check path line old <<EOF
$row
EOF
	if ! printf '%s\n' "$checks" | awk -F: -v c="$check" '$1 ":" $3 == c { ok = 1 } END { exit !ok }'; then
		echo "$p: $check is not an abort() of a check"
		red=$((red + 1))
	fi
	on_line "$p" "$path" "$line" "$old"
done

if [ "$red" -ne 0 ]; then
	echo "$T: RED -- $red of the names in $n records and $patches patches do not hold (above)"
	exit 1
fi
echo "$T: all $n records and $patches patches name a line that holds their text once"
