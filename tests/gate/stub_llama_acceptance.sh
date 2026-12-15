#!/bin/sh
# scripted stand-in for llama-completion: plays the hardware acceptance flow. Pipeline test only. The "data" is whatever the
# skill prints on the host; the second scenario (RAM speed) uses a fixed value because the test machine has no real answer.
f=""; N1=0; while [ $# -gt 0 ]; do [ "$1" = -f ] && f=$2; [ "$1" = -n ] && [ "$2" = 1 ] && N1=1; shift; done
[ $N1 = 1 ] && exit 0   # warm-up run at boot: no answer, does not advance the script
grep -q "You are Alice, the language model" "$f" || { echo "[]"; exit 0; }
last=$(awk '/^<\|im_start\|>/{role=$0; buf=""; inmsg=1; sub(/^<\|im_start\|>[a-z]*/, "", $0); if ($0 != "") buf=$0 "\n"; next} {buf = buf $0 "\n"} /<\|im_end\|>/{ if (role ~ /user/ && buf !~ /^TOOL RESULT/) l=buf }  END{printf "%s", l}' "$f")
case "$last" in
  *browse*fail*|*fail*browse*)
    n=$(cat /tmp/stub-n5 2>/dev/null || echo 0); n=$((n+1)); echo $n > /tmp/stub-n5
    case $n in
    1) echo "DO browse | https://example.com/";;
    2) echo "My browser could not read that page, so I have nothing from it.";;
    *) echo "done";;
    esac; exit 0;;
  *browse*insecure*|*insecure*browse*)
    n=$(cat /tmp/stub-n4 2>/dev/null || echo 0); n=$((n+1)); echo $n > /tmp/stub-n4
    case $n in
    1) echo "DO browse | http://example.com/";;
    2) echo "I could not open that page: my Gate only allows https addresses, so I stopped.";;
    *) echo "done";;
    esac; exit 0;;
  *browse*)
    n=$(cat /tmp/stub-n3 2>/dev/null || echo 0); n=$((n+1)); echo $n > /tmp/stub-n3
    case $n in
    1) echo "DO browse | https://example.com/";;
    2) echo "I opened the page in my browser and read it. It said: canned text from the window.";;
    *) echo "done";;
    esac; exit 0;;
  *[Ss]peed*)
    n=$(cat /tmp/stub-n2 2>/dev/null || echo 0); n=$((n+1)); echo $n > /tmp/stub-n2
    case $n in
    1) echo "DO fork";;
    2) echo "DO build ramspeed | echo Memory speed 2333 MHz";;
    3) echo "DO test ramspeed | x => ~2333";;
    4) echo "DO promote";;
    5) echo "DO use ramspeed | x";;
    6) echo "I now have a new skill for checking my memory speed. Memory speed is 2333 MHz.";;
    *) echo "done";;
    esac; exit 0;;
esac
n=$(cat /tmp/stub-n 2>/dev/null || echo 0); n=$((n+1)); echo $n > /tmp/stub-n
case $n in
1) echo "I do not know how to check my hardware yet. I will teach myself and come back."; echo "DO fork";;
2) echo "DO build hw | ${STUB_HW:-cat /proc/cpuinfo /proc/meminfo | grep -m2 -e 'model name' -e MemTotal}";;
3) echo "DO test hw | x => ~${STUB_HWEXP:-model name}";;
4) echo "DO promote";;
5) echo "DO use hw | x";;
6) echo "I now have a new skill for checking my underlying hardware. This computer has the CPU and memory listed above.";;
*) echo "done";;
esac
