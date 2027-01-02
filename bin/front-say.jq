def reply_codes:
  gsub("https?://\\S+"; " ")
  | [match("(?<![\\p{L}\\p{N}_./-])\\p{Lu}[-‑]\\p{N}+(?![\\p{L}\\p{N}_-]|\\.\\p{L})"; "g").string,
     match("(?<![\\p{L}\\p{N}])[A-HJ-Z] (?:ok|OK|Ok|ок|ОК|Ок)(?![\\p{L}\\p{N}])"; "g").string]
  | unique;

def earlier_message:
  [match("(?:previous|earlier|last) message|message above|(?:попередн|минул)\\p{L}* повідомлен\\p{L}*|повідомлен\\p{L}* вище"; "gi").string] | unique;

def titled:
  [match("[\"»”)]\\s*[(,]?\\s*(?:PRs? )?#?(\\p{N}+)"; "g").captures[0].string,
   match("(?:\\bPRs? #?|#|/pull/)(\\p{N}+)\\)?\\s*[\"«“(:]"; "g").captures[0].string];

def bare_numbers($titled):
  [match("\\bPR #?(\\p{N}+)|(?<![\\p{L}\\p{N}&])#(\\p{N}{2,})\\b|/pull/(\\p{N}+)"; "g")
   | select([.captures[].string | select(. != null)] | any(IN($titled[])) | not) | .string] | unique;

def unit_names($units):
  . as $text
  | [$units[] | select(. != "") | . as $name
     | select($text | if $name | test("[-0-9]") then test("(?<![\\p{L}\\p{N}_/.-])" + $name + "(?![\\p{L}\\p{N}_/-])") else contains("`" + $name + "`") end)];

def not_checked:
  ascii_downcase
  | gsub("not (?:yet )?(?:checked|measured|verified)|unchecked|unknown|не (?:перевір|замір|міря)\\p{L}*"; " ")
  | [match("[\\p{L}\\p{N}]+"; "g").string | select(IN("it", "is", "this", "yet", "was", "ще", "поки", "це", "no", "none", "nothing", "ні") | not)]
  | length < 3;

def part_faults($units; $titled):
  (unit_names($units)[] | "\"\(.)\" is the name of a unit: say what it does for the user of the product"),
  (reply_codes[] | "\"\(.)\" is a code of yours: write the decision itself"),
  (earlier_message[] | "\"\(.)\" points to another message: write the fact itself"),
  (bare_numbers($titled)[] | "\"\(.)\" has no title: write it after the number, as PR 12 \"Faster list\"");

def question_faults($units):
  . as $parts
  | (map(.text) | join(" \n ") | titled) as $titled
  | ({about: "what the user of the product sees, and why it matters now", decide: "what he decides, in one sentence",
      pick: "your option, and why", checked: "the read that can prove your pick wrong, its scope and its result. No fact to check: say why"}
     | to_entries[] | . as $need | select($parts | any(.part == $need.key and .text != "") | not) | "--\(.key) is absent: \(.value)"),
    ($parts | map(select(.part == "option" and .text != "")) | length | select(. < 2 or . > 3) | "--option: give two or three, each with what it changes, not \(.)"),
    ($parts[] | . as $one | .text | part_faults($units; $titled) | "--\($one.part): \(.)"),
    ($parts[] | select(.text != "" and (.part == "checked" or .part == "open")) | select(.text | not_checked)
     | "--\(.part): \"\(.text)\": check it first, a subagent can read production. A point that stays open names the route that you tried and why it failed, or the write, the money or the person that it needs");

def pick_faults($units): titled as $titled | part_faults($units; $titled);

def ends_in_question:
  gsub("```[\\s\\S]*?```"; " ") | test("\\?[\\s\"»”)*_]*$");

def from_news: test("<task-notification>|orchestration message");

def turn_start:
  def said: if type == "string" then . elif type == "array" then [.[] | .text? // empty] | join("\n") else "" end;
  reduce (inputs | fromjson? | objects | select(.isSidechain != true and .isMeta != true)) as $row (null;
    if $row.type == "user" and ($row.message.content | type == "string" or (type == "array" and any(.[]; .type == "tool_result") | not)) then
      ($row.message.content | said) as $text
      | {news: ((($row.origin.kind? // "human") != "human") or ($text | from_news)), words: $text}
    elif . != null and $row.type == "attachment" and $row.attachment.type? == "queued_command" and (($row.attachment.origin.kind? // "human") == "human") then
      ($row.attachment.prompt | said) as $text
      | if $text | from_news then . else {news: false, words: (.words + "\n" + $text)} end
    else . end);

def stop_reason($front; $asked; $turn):
  (.last_assistant_message // "") as $text
  | ($text | ascii_downcase) as $low
  | (($text | reply_codes) - (($turn.words // "") | reply_codes)) as $codes
  | ($turn.news == true and ($text | ends_in_question) and ($asked | any(. != "" and (ascii_downcase as $short | $low | contains($short))) | not)) as $loose
  | select($loose or ($codes | length) > 0)
  | [(if $loose then "Your last message ends in a question to the owner that has no row. He reads it with no context." else empty end),
     (if ($codes | length) > 0 then "Your last message has a code that only you know: \($codes | join(", "))." else empty end),
     (if $loose then "Run `sin-flow-front question \($front) <unit|-> [<n>] \"<two or three words>\"` with --about, --decide, --option two or three times, --pick and --checked, one call for each decision. Then send only the block that it prints. When he has nothing to decide, say the fact in one line with no question."
      else "Say in one short message what the code stands for, in words of the product. An open decision goes through `sin-flow-front question \($front)`, and you send the block that it prints." end)]
  | join(" ");
