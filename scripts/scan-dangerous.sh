#!/usr/bin/env bash
# SPDX-License-Identifier: MPL-2.0
# Copyright (c) 2026 Jonathan D.A. Jewell (hyperpolymath) <j.d.a.jewell@open.ac.uk>
#
# scan-dangerous.sh — flag dangerous/unsafe constructs USED in proof code.
#
# Dangerous constructs (believe_me, assert_total, postulate, sorry, Admitted,
# unsafeCoerce, Obj.magic) escape the proof obligation and must not appear in
# real proofs.  BUT the previous `proof-scan-dangerous` recipe grepped raw
# lines, so a comment that merely NAMED a banned construct —
#     -- All proofs MUST be constructive (no believe_me, no assert_total).
# — tripped the gate.  A check that fires on its own documentation is a
# false-positive gate: it cries wolf, trains people to override it (violating
# "squabble, don't bypass"), and wired into CI it turns the tree red for
# nothing.  This version strips comments first, so only real usage is flagged.
#
# Some constructs are dangerous in one language only, and are matched as whole
# words there: `partial`/`covering` (Idris2), `axiom`/`admit`/`native_decide`
# (Lean4), `Axiom`/`Parameter`/`Conjecture`/`admit` (Coq).
#
# ALLOWED AXIOMS. A repository that states an axiom on purpose lists it, by name
# and with a reason, in verification/proofs/ALLOWED-AXIOMS, one per line:
#     <path from the repo root>|<axiom name>|<reason>
# It is then printed on every run, not refused. Only a declaration of one named
# Lean4 `axiom` or Coq `Axiom`/`Parameter`/`Conjecture` can be allowed. An entry
# with no reason, or that matches no axiom in its file, fails.
#
# NOT SEEN: axioms that an imported library declares, and a Coq `Variable` or
# `Hypothesis` outside a section. Those need the prover's own axiom report.
#
# Comment syntax handled: `--` line + `{- -}` block (Idris2/Agda), `--` line +
# `/- -/` block (Lean4), `(* *)` block (Coq).  Comment bodies are blanked in place, so reported line
# numbers still match the source.
#
# Usage: scan-dangerous.sh [FILE...]   (paths relative to the repo root)
#   With no arguments it scans every proof file under verification/proofs/.
#   check-proofs.sh passes each gated module, so files outside that tree
#   (the coaptation core) are scanned too.
#
# Exit: 0 = clean; 1 = a proof uses a dangerous construct in code.

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

PATTERNS='believe_me|assert_total|postulate|sorry|Admitted|unsafeCoerce|Obj[.]magic'
ALLOWED=verification/proofs/ALLOWED-AXIOMS
dangerous=0

# The patterns for one file: the shared ones, plus its language's own words.
patterns_for() {
  local file="$1" words='' edge="[^A-Za-z0-9_']"
  case "${file##*.}" in
    idr)  words='partial|covering' ;;
    lean) words='axiom|admit|native_decide|decide[[:space:]]*[+]native' ;;
    v)    words='Axioms?|Parameters?|Conjectures?|admit' ;;
    *)    ;; # the shared patterns only
  esac
  printf '%s' "$PATTERNS${words:+|(^|$edge)($words)($edge|\$)}"
}

# allowed_axioms FILE MATCHES — print the matches that stay refused; report each
# allowed axiom, and each bad ALLOWED-AXIOMS entry for FILE, on stderr.
allowed_axioms() {
  local file="${1#./}" matches="$2" line text name rest path entry reason used='' decl
  case "$file" in
    *.lean) decl='^[[:space:]]*axiom[[:space:]]+([^][:space:](){}:,]+)(.*)$' ;;
    *.v)    decl='^[[:space:]]*(Axiom|Parameter|Conjecture)[[:space:]]+([^][:space:](){}:,]+)[[:space:]]*(:.*)$' ;;
    *)      printf '%s' "$matches"; return 0 ;;
  esac
  while IFS= read -r line; do
    text="${line#*:}"; reason=''
    if [[ "$text" =~ $decl ]]; then
      name="${BASH_REMATCH[-2]}"; rest="${BASH_REMATCH[-1]}"
      # A second construct on the same line must not ride along.
      if [[ -f "$ALLOWED" ]] && ! grep -qE "$(patterns_for "$file")" <<<"$rest"; then
        while IFS='|' read -r path entry reason || [[ -n "$path" ]]; do
          if [[ "$path" == "$file" && "$entry" == "$name" && -n "${reason//[[:space:]]/}" ]]; then break; fi
          reason=''
        done <"$ALLOWED"
      fi
    fi
    if [[ -n "$reason" ]]; then
      used+="|$name|"
      echo "  ALLOWED AXIOM: $file: $name -- ${reason#"${reason%%[![:space:]]*}"}" >&2
    elif [[ -n "$line" ]]; then
      printf '%s\n' "$line"
    fi
  done <<<"$matches"
  if [[ -f "$ALLOWED" ]]; then
    while IFS='|' read -r path entry reason || [[ -n "$path" ]]; do
      if [[ "$path" == "$file" && "$used" != *"|$entry|"* ]]; then
        printf '%s: entry "%s" has no reason, or names no axiom that can be allowed here\n' "$ALLOWED" "$entry"
      fi
    done <"$ALLOWED"
  fi
}

# Blank comment content while preserving line count (so grep -n stays accurate).
strip_comments() {
  local ext="${1##*.}" lc bo bc
  case "$ext" in
    idr|agda)      lc='--'; bo='{-'; bc='-}' ;;   # line + block comments
    lean)          lc='--'; bo='/-'; bc='-/' ;;   # line + block comments
    v)             lc='';   bo='(*'; bc='*)' ;;   # Coq block comments only
    *)             lc='';   bo='';   bc=''   ;;
  esac
  awk -v patterns="$(patterns_for "$1")" -v lc="$lc" -v bo="$bo" -v bc="$bc" '
    BEGIN { inblk = 0 }
    {
      line = $0; out = ""; i = 1; n = length(line)
      while (i <= n) {
        if (inblk) {
          if (bc != "" && substr(line,i,length(bc)) == bc) { inblk = 0; i += length(bc) }
          else { i++ }
        } else if (bo != "" && substr(line,i,length(bo)) == bo) {
          inblk = 1; i += length(bo)
        } else if (lc != "" && substr(line,i,length(lc)) == lc) {
          break                       # rest of the line is a line-comment
        } else {
          out = out substr(line,i,1); i++
        }
      }
      if (out ~ patterns) print NR ":" out
    }' "$1"
}

if [[ $# -eq 0 && -d verification/proofs ]]; then
  list="$(mktemp)"
  trap 'rm -f "$list"' EXIT
  find verification/proofs \( -name '*.idr' -o -name '*.lean' -o -name '*.agda' -o -name '*.v' \) \
    -not -path '*/build/*' -print0 > "$list"
  mapfile -d '' -t files < "$list"
  set -- "${files[@]}"
fi

for f in "$@"; do
  if [[ ! -f "$f" || ! -r "$f" ]]; then
    echo "FAIL: cannot scan $f as a readable regular file." >&2
    exit 1
  fi
  matches="$(allowed_axioms "$f" "$(strip_comments "$f")")"
  if [ -n "$matches" ]; then
    echo "  DANGEROUS (used in code): $f"
    printf '%s\n' "$matches" | sed 's/^/    /'
    dangerous=$((dangerous + 1))
  fi
done

echo
if [ "$dangerous" -gt 0 ]; then
  echo "FAIL: $dangerous file(s) use dangerous constructs in proof CODE (not comments)"
  exit 1
fi
echo "PASS: no dangerous constructs used in proof code"
