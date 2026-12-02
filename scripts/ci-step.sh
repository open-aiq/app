#!/usr/bin/env bash
# Runs one CI step with a clear header, the command it runs, and a result
# line with the time it took:
#
#   ━━ ci:lint · go vet and staticcheck
#   $ go vet ./... && staticcheck ./...
#   ...the command's own output...
#   ✓ ci:lint passed in 4.2s
#
# usage: scripts/ci-step.sh <step> <title> <shown command> <command...>
#
# The shown command is what the step does, written for people; the command
# after it is what actually runs (often a make target). Colors are on in a
# terminal and in GitHub Actions, and off with NO_COLOR or in a plain pipe.
set -uo pipefail

[ "$#" -ge 4 ] || {
	echo "usage: $0 <step> <title> <shown command> <command...>" >&2
	exit 2
}
step="$1" title="$2" shown="$3"
shift 3

if [ -z "${NO_COLOR:-}" ] && { [ -t 1 ] || [ -n "${GITHUB_ACTIONS:-}" ]; }; then
	bold=$'\e[1m' dim=$'\e[2m' blue=$'\e[34m' cyan=$'\e[36m'
	green=$'\e[32m' red=$'\e[31m' reset=$'\e[0m'
else
	bold='' dim='' blue='' cyan='' green='' red='' reset=''
fi

printf '\n%s━━ %s%s %s· %s%s\n' "$blue$bold" "$step" "$reset" "$dim" "$title" "$reset"
printf '%s$ %s%s\n' "$cyan" "$shown" "$reset"

start=$(date +%s)
"$@"
status=$?
elapsed=$(($(date +%s) - start))

if [ "$status" -eq 0 ]; then
	printf '%s✓ %s passed%s %sin %ss%s\n' "$green$bold" "$step" "$reset" "$dim" "$elapsed" "$reset"
else
	printf '%s✗ %s failed%s %s(exit %s, %ss) · rerun with: make %s%s\n' \
		"$red$bold" "$step" "$reset" "$dim" "$status" "$elapsed" "$step" "$reset"
	# A red annotation on the run's summary page, next to the failed step.
	[ -n "${GITHUB_ACTIONS:-}" ] && echo "::error title=$step failed::Rerun locally with: make $step"
fi
exit "$status"
