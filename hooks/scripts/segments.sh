#!/bin/bash

comment_rule='
  function noted(head) {
    return comments && head ~ /(^|\n|(^|[^\\])[ \t;&|])$/ && head !~ /(\$\{[^}\n]*|"\$\([^)\n]*)$/
  }
'

segments_of() {
  LC_ALL=C awk -v comments="${1:-}" "$comment_rule"'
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
        if (c == "#" && noted(substr(text, 1, i - 1))) { while (i < n && substr(text, i + 1, 1) != "\n") i++; continue }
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
  LC_ALL=C awk -v comments="${1:-}" "$comment_rule"'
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
        if (c == "#" && noted(substr($0, 1, i - 1))) break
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

unquote() {
  local v=$1
  case "$v" in \"*\"|\'*\') v=${v#?}; v=${v%?} ;; esac
  printf '%s' "$v"
}

expand() {
  local s=$1 out="" name rest re='\$\{([A-Za-z_][A-Za-z0-9_]*)\}|\$([A-Za-z_][A-Za-z0-9_]*)'
  while [[ $s =~ $re ]]; do
    name=${BASH_REMATCH[1]}${BASH_REMATCH[2]}
    out+=${s%%"${BASH_REMATCH[0]}"*}
    if [[ $vmap == *"$sep$name="* ]]; then
      rest=${vmap#*"$sep$name="}
      out+=${rest%%"$sep"*}
    else
      out+=${BASH_REMATCH[0]}
    fi
    s=${s#*"${BASH_REMATCH[0]}"}
  done
  printf '%s%s' "$out" "$s"
}

resolve() {
  local p
  p=$(expand "$2")
  case "$p" in
    *'$'*) ;;
    '~'|'~/'*) printf '%s%s' "${HOME:-}" "${p#\~}" ;;
    /*) printf '%s' "$p" ;;
    *) [ -z "$1" ] || printf '%s/%s' "$1" "$p" ;;
  esac
}
