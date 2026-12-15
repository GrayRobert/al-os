#!/bin/sh
# Bridge fixture only. Match the llama-embedding CLI contract that alos-embed consumes.
# One deterministic 384-element vector per synthetic input, with no model or GPU load.
set -eu
input=
while [ "$#" -gt 0 ]; do
    case "$1" in
        -f) [ "$#" -ge 2 ] || exit 2; input=$2; shift 2 ;;
        *) shift ;;
    esac
done
[ -n "$input" ] && [ -f "$input" ] || exit 2
awk '
  { items += gsub(/<#sep#>/, "<#sep#>") }
  END {
    printf "["
    for (i=0; i<=items; i++) {
      if (i) printf ","
      printf "[1"
      for (j=1; j<384; j++) printf ",0"
      printf "]"
    }
    print "]"
  }
' "$input"
