#!/bin/sh
# scripted stand-in for llama-completion: plays the hardware acceptance flow. Pipeline test only.
f=""; while [ $# -gt 0 ]; do [ "$1" = -f ] && f=$2; shift; done
grep -q "You are Alice, the language model" "$f" || { echo "[]"; exit 0; }
n=$(cat /tmp/stub-n 2>/dev/null || echo 0); n=$((n+1)); echo $n > /tmp/stub-n
case $n in
1) echo "I do not know how to check my hardware yet. I will teach myself and come back."; echo "DO fork";;
2) echo "DO build hw | cat /proc/cpuinfo /proc/meminfo | grep -m2 -e 'model name' -e MemTotal";;
3) echo "DO test hw | x => ~model name";;
4) echo "DO promote";;
5) echo "DO use hw | x";;
6) echo "I taught myself a skill called hw. This computer has the CPU and memory listed above.";;
*) echo "done";;
esac
