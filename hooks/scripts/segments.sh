#!/bin/bash

segments_of() {
  awk '
    function keep(s) { gsub(/\n/, "\001", s); seg = seg s }
    function flush() {
      sub(/^[ \t]+/, "", seg); sub(/[ \t]+$/, "", seg)
      if (seg != "") out[++count] = seg
      seg = ""
    }
    { text = text (NR > 1 ? "\n" : "") $0 }
    END {
      n = length(text); seg = ""; quote = ""
      for (i = 1; i <= n; i++) {
        c = substr(text, i, 1)
        if (quote == "\047") { if (c == "\047") quote = ""; keep(c); continue }
        if (c == "\\") { keep(c substr(text, i + 1, 1)); i++; continue }
        if (quote == "\"") { if (c == "\"") quote = ""; keep(c); continue }
        if (c == "\047" || c == "\"") { quote = c; keep(c); continue }
        if (c == "\n") { flush(); continue }
        if (c == "&" && substr(text, i + 1, 1) == "&") { flush(); i++; continue }
        if (c == "|") { if (substr(text, i + 1, 1) == "|") i++; flush(); continue }
        if (c == ";") { flush(); continue }
        keep(c)
      }
      flush()
      if (quote != "") exit
      for (j = 1; j <= count; j++) print out[j]
    }'
}

heredoc_free() {
  awk '
    body {
      line = $0
      if (tabs[current]) sub(/^\t+/, "", line)
      if (line == delim[current] && ++current > pending) body = pending = 0
      next
    }
    {
      print
      n = length($0)
      for (i = 1; i <= n; i++) {
        c = substr($0, i, 1)
        if (quote == "\047") { if (c == "\047") quote = ""; continue }
        if (c == "\\") { i++; continue }
        if (c == "$" && substr($0, i + 1, 1) == "(") { stack[++depth] = quote; quote = ""; i++; continue }
        if (quote == "\"") { if (c == "\"") quote = ""; continue }
        if (c == "\047" || c == "\"") { quote = c; continue }
        if (depth > 0 && c == "(") { stack[++depth] = ""; continue }
        if (depth > 0 && c == ")") { quote = stack[depth--]; continue }
        if (substr($0, i, 2) != "<<") continue
        if (substr($0, i, 3) == "<<<") { i += 2; continue }
        rest = substr($0, i + 2)
        if (!match(rest, /^-?[ \t]*[^ \t;&|<>()]+/)) continue
        word = substr(rest, 1, RLENGTH)
        tabs[++pending] = sub(/^-/, "", word)
        sub(/^[ \t]*/, "", word)
        gsub(/["\047\\]/, "", word)
        delim[pending] = word
        i += 1 + RLENGTH
      }
      if (pending > 0 && quote == "") { body = 1; current = 1 }
    }'
}
