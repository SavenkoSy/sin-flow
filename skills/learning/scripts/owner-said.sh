#!/usr/bin/env bash
set -uo pipefail
[ $# -eq 1 ] && [ -f "$1" ] || { echo "usage: owner-said.sh <transcript.jsonl>" >&2; exit 2; }
grep -E '"kind": ?"human"|"type": ?"assistant"' "$1" | jq -nc '
  def words: if type == "string" then . else [.[]? | select(.type == "text") | .text] | join("\n") end;
  def images: if type == "array" then [.[] | select(.type == "image") | .source.media_type // "image/png"] else [] end;
  def pasted: gsub("<pasted_content id=\"[^\"]*\">\\s*(?<p>.*?)\\s*</pasted_content[^>]*>";
    if (.p | length) > 300 then "[pasted: \(.p[:300]) …+\(.p | length - 300)]" else "[pasted: \(.p)]" end; "s");
  def command: (capture("<command-name>(?<c>[^<]*)</command-name>") | .c) as $c
    | ((capture("<command-args>(?<a>.*)</command-args>"; "s") | .a) // "") as $a
    | if ($a | test("\\S")) then "\($c) \($a)" else "" end;
  def automatic: test("^\\s*(Please carry out this task from my Orca coordinator|Another Claude session|\\[Subagent|From the coordinator \\(|Coordinator brief \\(|Message from @)");
  foreach (inputs | select(.isSidechain != true)) as $e ({seen: 0, group: 0, before: ""};
    .out = null
    | if $e.type == "assistant" then
        (if $e.message.model == "<synthetic>" then "" else ($e.message.content | words) end) as $t
        | if ($t | test("\\S")) then .before = $t | .group += 1 else . end
      else
        (if $e.type == "user" and $e.origin.kind == "human" and $e.promptSource != "sdk" and $e.isMeta != true then $e.message.content
         elif $e.type == "attachment" and $e.attachment.type == "queued_command" and $e.attachment.origin.kind == "human" then $e.attachment.prompt
         else null end) as $c
        | if $c == null then . else
            .seen += 1
            | ($c | words) as $raw
            | (if ($raw | test("<command-name>")) then (if .seen == 1 then "" else $raw | command end) else $raw end
               | gsub("You have [0-9]+ orchestration messages?\\. Run `[^`]*`\\.?"; "") | pasted | gsub("^\\s+|\\s+$"; "")) as $said
            | if ($said == "" and ($c | images | length) == 0) or ($said | automatic) then . else
                .out = {time: $e.timestamp[:19], uuid: $e.uuid, group: .group, text: $said, images: ($c | images), before: .before}
              end
          end
      end;
    .out // empty)'
exit "${PIPESTATUS[1]}"
