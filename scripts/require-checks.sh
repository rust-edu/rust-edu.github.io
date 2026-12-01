#!/bin/sh
# The required `generator` status of ci.yml. It passes only when the `changes` job succeeded and
# each check that it called for passed. It fails when a check failed, was cancelled, or was skipped
# although the changes called for it, and when no check ran at all. It takes the results that
# GitHub gives the jobs (`success`, `failure`, `cancelled` or `skipped`) and the outputs of
# `changes`:
#
#   sh scripts/require-checks.sh CHANGES SITE_WANTED SITE GENERATOR_WANTED CANDIDATE
#
# for example `sh scripts/require-checks.sh success true success false skipped`.
set -eu

if [ $# -ne 5 ]; then
    echo 'usage: sh scripts/require-checks.sh CHANGES SITE_WANTED SITE GENERATOR_WANTED CANDIDATE' >&2
    exit 2
fi
if [ "$1" != success ]; then
    echo "error: the changes job ended in ${1:-no result}, so nothing shows which checks this change needs" >&2
    exit 1
fi

status=0
require() {
    case $2:$3 in
        true:success) echo "$1: passed" ;;
        false:skipped) echo "$1: not needed for these changes" ;;
        true:*)
            echo "error: the $1 check ended in ${3:-no result}" >&2
            status=1
            ;;
        *)
            echo "error: the $1 check ended in ${3:-no result}, but the changes job asked for ${2:-nothing}" >&2
            status=1
            ;;
    esac
}
require site "$2" "$3"
require candidate "$4" "$5"
if [ "$2" != true ] && [ "$4" != true ]; then
    echo 'error: the changes job asked for no check' >&2
    status=1
fi
exit "$status"
