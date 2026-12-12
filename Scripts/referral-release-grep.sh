#!/bin/sh
# D-328 supersedes D-327. Referral rewards must stay out of the iOS UI.
# Legacy package symbols alone do not establish that a reward is offered.
set -eu
target=${1:-}
if [ -z "$target" ] || [ ! -e "$target" ]; then
    echo "usage: $0 <built-app-or-binary>" >&2
    exit 2
fi
if [ -d "$target" ] && [ ! -s "$target/Makhtoot" ]; then
    echo "Missing Makhtoot executable" >&2
    exit 2
fi
if [ -f "$target" ] && [ ! -s "$target" ]; then
    echo "Empty executable" >&2
    exit 2
fi

# Search binary strings and resources, and distinguish no match from I/O failure.
if LC_ALL=C grep -rlaE 'الدعوات|رمز الدعوة|تفعيل الرمز' "$target"; then
    echo "FAIL: referral UI vocabulary detected (D-328)" >&2
    exit 1
else
    status=$?
    [ "$status" -eq 1 ] || exit "$status"
fi
echo "PASS: no referral UI vocabulary detected (D-328)"
