# QA risk score

Read by the `sin-flow:qa-designer` agent. Each condition gets a likelihood `L` (1 to 5) and an impact `I` (1 to 5).
`rpn` = `L` × `I`. A second reader must get the same score from the same facts, so write the facts behind `L` and `I`
in the `statement` cell of the row.

## Likelihood: how likely a defect is there

Start at the base. Add each modifier that has a fact behind it. The result is 1 at the least and 5 at the most.

| base | L |
|---|---|
| the change has tests on the path | 2 |
| the path has no test, or the data flows one way with no check on the other side | 3 |

| modifier | change |
|---|---|
| `scope.md` § Known bugs has a row for the feature | +1 |
| `scope.md` § Changed shows 3 or more commits in 30 days on a path of the row | +1 |
| the change is of a known error class (a boundary, a time zone, a permission check, a retry, a parallel write) | +1 |

## Impact: what a defect costs when it ships

| I | meaning |
|---|---|
| 5 | money, personal data, legal text, a mass send, data loss |
| 4 | a core flow is broken for a role, with no workaround |
| 3 | wrong data is shown but not stored |
| 2 | a flow is degraded, with a workaround |
| 1 | cosmetic |

## Tiers

| rpn | tier | what the check does |
|---|---|---|
| 15 or more | `P0` | designed and run |
| 8 to 14 | `P1` | designed and run |
| 7 or less | `P2` | listed with `run` `deferred`; when every row is `P2`, the row with the highest `rpn` runs |

## Check before the file is written

More than 40 % of the rows at `P0` means that the impact is too high. Read the impact table again. A `P0` row blocks
a release, or it touches money or personal data. `sin-flow-qa conditions` fails the file on this check when 5 or more rows have `run` `yes`.
