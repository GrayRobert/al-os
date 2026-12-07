#!/bin/bash
# Regression: if the human names Wikipedia, search goes straight there (no Tavily/Context first), and a failed
# search service says WHY in the log. Extracts search_adapter and search_web from src/init and runs them with stubs.
INIT=${INIT:-$(dirname "$0")/../../src/init}; T=$(mktemp -d); AL=$T; : > $AL/ledger; BAD=0
act() { echo "ACT $*" >> $AL/ledger; }
web_req() { WEBERR="no reply (offline, blocked or slow)"; echo "$2" >> $T/calls; return 1; }
web_get() { echo "$1" >> $T/calls; printf '{"query":{"search":[{"title":"Chromebox","snippet":"a small PC"}]}}' > /tmp/web.raw; return 0; }
eval "$(sed -n '/^search_adapter()/,/^# ---------------- tools/p' $INIT | sed '$d')"
LUABIN=/nonexistent; Q="ASUS Chromebox"
HUMANLINE="look up on wikipedia what the asus chromebox is"; : > $T/calls; search_web "$Q"
grep -q "tavily\|context" $T/calls && { echo "FAIL: named Wikipedia but another service was called"; BAD=1; }
grep -q "wikipedia.org" $T/calls || { echo "FAIL: Wikipedia not used"; BAD=1; }
HUMANLINE="what is a chromebox"; : > $T/calls; : > $AL/ledger; search_web "$Q"
grep -q "tavily" $T/calls || { echo "FAIL: normal search should try the search services first"; BAD=1; }
grep -q "The search service tavily did not work for me: no reply" $AL/ledger || { echo "FAIL: failure reason missing from the log"; BAD=1; }
# Lua missing must be named, not 'no results'
web_req() { printf '{"results":[]}' > /tmp/web.body; ST="HTTP/1.0 200 OK"; WEBERR=""; return 0; }
search_adapter tavily; grep -q "" /dev/null; [ "$WEBERR" = "${WEBERR#my reader}" ] && { echo "FAIL: missing Lua not reported ($WEBERR)"; BAD=1; }
[ $BAD = 0 ] && echo "PASS: search routing and failure reasons"; rm -rf $T; exit $BAD
