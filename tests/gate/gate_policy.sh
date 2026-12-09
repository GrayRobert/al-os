
AL=/tmp/tt/al; WALL=/tmp/tt/w; DEV=1; SAFEPATH=/usr/bin:/bin; RUN_SECS=3; ACTIONS=0; MAX_ACTIONS=200; BOOTMEDIA=/tmp/bm; DATA=/tmp/tt/data; MEM=1
rm -rf /tmp/tt; mkdir -p $AL/gens/0/skills $WALL $DATA; echo 1 > $AL/nextgen; echo 0 > $AL/stack; echo 0 > $AL/current; : > $AL/candidate; : > $AL/ledger
rm -f /tmp/quota.*
cat > /tmp/tt/memstub <<'S'
#!/bin/sh
[ "$1" = dump ] && { echo "== FACTS (current first) =="; echo "#1 Robert Gray lives_in Dublin  [conf 0.9, asserted, tier user]"; echo "#2 Robert Gray phone_number 0858196175  [conf 0.9]"; echo "== EPISODES =="; echo "#3 turn 1 user: Look up the Linux proc filesystem"; }
S
chmod +x /tmp/tt/memstub; MEMBIN=/tmp/tt/memstub
act(){ echo "ACT $*" >> $AL/ledger; }; say(){ echo "SAY $*"; }; save_state(){ :; }; CUR=0; CAND=""
echo hi > $WALL/commandments.txt; WALLSUM=x
eval "$(sed -n '/^runsafe()/,/^# ---------------- the mind/p' /tmp/chk/src/init | sed '$d')"
eval "$(sed -n '/^# ---- v0.8: network/,/^ram_start$/p' /tmp/chk/src/init | sed '$d')"
LUABIN=/tmp/verify/build/mem/lua
NETUP=1; TAINT=0; HUMANSAID="look up the Linux proc filesystem"
t(){ echo "== $1"; tool "$1"; echo "-> $RES" | cut -c1-${2:-450}; }
STRIKES=0; NETON=1; TAINT=0; HUMANSAID="please read https://example.com/ for me"; t "DO fetch | https://example.com/" 200
t "DO fetch | https://example.com/?q=abc" 200
HUMANSAID="open https://expired.badssl.com/ now"; t "DO fetch | https://expired.badssl.com/"
HUMANSAID="x"; t "DO fetch | http://example.com/"
t "DO fetch | https://192.168.1.1/"
TAINT=1; t "DO search | $(printf 'word %.0s' 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30)"
STRIKES=0; NETON=1; TAINT=0; for i in 1 2 3; do t "DO fetch | https://evil$i.example.net/a" 120; done
echo "--- strikes=$STRIKES NETON=$NETON"; t "DO search | linux kernel"
