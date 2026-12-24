#!/usr/bin/env bash
# Renders the "Gate decisions (shadow)" Markdown section (spec 016 AC9, AC10).
# Input on stdin: JSON array of {state: MERGED|CLOSED|OPEN, labels: [..], decision: approve|request-changes|escalate|null,
# reworked: bool}, one per claude/* PR in the window; decision is null when there is no shadow comment.
# Agreement: approve is agreed when merged without rework; request-changes/escalate when reworked,
# labelled needs-human or closed unmerged.
set -euo pipefail

jq -r '
  [.[] | select(.decision != null and .state != "OPEN")] as $d
  | def agreed: if .decision == "approve" then (.state == "MERGED" and (.reworked | not))
      else (.reworked or (.labels | index("needs-human") != null) or .state == "CLOSED") end;
  def row(name): [$d[] | select(.decision == name)] as $s
    | "| \(name) | \($s | length) | \([$s[] | select(agreed)] | length) |";
  "### Gate decisions (shadow)\n",
  (if ($d | length) == 0 then "No shadow decisions in this window: n/a\n"
   else
     "| Decision | Count | Agreed with human outcome |", "|---|---|---|",
     row("approve"), row("request-changes"), row("escalate"),
     "| Total | \($d | length) | \([$d[] | select(agreed)] | length) (\(100 * ([$d[] | select(agreed)] | length) / ($d | length) | floor)%) |\n"
   end)'
