#!/usr/bin/env bash
# SPDX-License-Identifier: MPL-2.0
# SPDX-FileCopyrightText: 2026 Jonathan D.A. Jewell (hyperpolymath) <j.d.a.jewell@open.ac.uk>
#
# check_proofs_test.sh — positive and negative controls for scripts/check-proofs.sh.
#
# The gate shells out to a real prover. These controls put a FAKE prover first on
# PATH, so they test the gate's own verdict logic (manifest coverage, quarantine,
# toolchain absence, escape hatches, exit-0-with-an-error) and not the prover.
# This is a test of the gate, not a proof that any proof checks. With no argument
# nothing here runs idris2, lean, agda or coqc.
#
# check_proofs_test.sh --real <idris2|lean4|agda|coq> uses the REAL prover: it
# plants true and false lemmas and requires the gate to pass the true ones and
# refuse each false one. proofs.yml runs it before it checks the repo's proofs.
#
# The fake treats a source file as a compile failure when it contains the word
# BROKEN, prints an `error:` line but exits 0 when it contains SILENTERR, and
# otherwise exits 0 quietly.
#
# Exit: 0 all controls hold; 1 a control failed.

set -uo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# --- the real prover, on planted lemmas ------------------------------------------
# planted WANT_RC LABEL FILE TEXT: one module, alone in a throwaway repo root.
planted() {
    local want="$1" label="$2" file="$3" text="$4" dir rc=0 out
    dir="$WORK/real$((++CHECKS))"
    mkdir -p "$dir/scripts" "$dir/verification/proofs/$PROVER"
    cp "$REPO_DIR/scripts/check-proofs.sh" "$REPO_DIR/scripts/scan-dangerous.sh" "$dir/scripts/"
    printf '%b' "$text" >"$dir/verification/proofs/$PROVER/$file"
    echo "verification/proofs/$PROVER|$file|gated|" >"$dir/verification/proofs/$PROVER/MANIFEST"
    out="$(bash "$dir/scripts/check-proofs.sh" "$PROVER" 2>&1)" || rc=$?
    if [[ "$rc" -eq "$want" ]]; then echo "  PASS  $label (rc=$rc)"
    else FAILED=$((FAILED + 1)); echo "  FAIL  $label (want rc=$want, got rc=$rc)"; printf '%s\n' "$out" | sed 's/^/        /'; fi
}
if [[ "${1:-}" == --real ]]; then
    PROVER="${2:-}"; CHECKS=0; FAILED=0
    case "$PROVER" in
    idris2)
        t='%default total\n'; bad='bad : 1 = 2\n'
        planted 0 "a true lemma passes"                 Good.idr  "module Good\n${t}ok : 1 = 1\nok = Refl\n"
        planted 1 "a wrong proof"                       Wrong.idr "module Wrong\n${t}${bad}bad = Refl\n"
        planted 1 "a lemma with no definition"          NoDef.idr "module NoDef\n${t}${bad}"
        planted 1 "a hole"                              Hole.idr  "module Hole\n${t}${bad}bad = ?later\n"
        planted 1 "bad = bad without %default total"    Loop.idr  "module Loop\n${bad}bad = bad\n"
        planted 1 "bad = bad under %default partial"    Part.idr  "module Part\n%default partial\n${bad}bad = bad\n"
        planted 1 "a lemma marked partial"              Mark.idr  "module Mark\n${t}partial\n${bad}bad = bad\n"
        planted 1 "believe_me"                          Bel.idr   "module Bel\n${t}${bad}bad = believe_me ()\n"
        planted 1 "assert_total"                        Ass.idr   "module Ass\n${t}${bad}bad = assert_total bad\n"
        planted 1 "a missing import"                    Imp.idr   "module Imp\nimport No.Such\n${t}ok : 1 = 1\nok = Refl\n" ;;
    lean4)
        planted 0 "a true lemma passes"                 Good.lean '/- no axiom, no sorry -/\ntheorem t : 1 = 1 := rfl\n'
        planted 1 "a wrong proof"                       Wrong.lean 'theorem t : 1 = 2 := rfl\n'
        planted 1 "sorry"                               Sorry.lean 'theorem t : 1 = 2 := sorry\n'
        planted 1 "admit"                               Admit.lean 'theorem t : 1 = 2 := by\n  admit\n'
        planted 1 "an axiom"                            Axiom.lean 'axiom a : 1 = 2\ntheorem t : 1 = 2 := a\n'
        planted 1 "native_decide"                       Native.lean 'theorem t : 2 = 2 := by native_decide\n'
        planted 1 "decide +native"                      Plus.lean 'theorem t : 2 = 2 := by decide +native\n' ;;
    agda)
        planted 0 "a true lemma passes"                 Good.agda 'module Good where\ndata T : Set where\n  t : T\nx : T\nx = t\n'
        planted 1 "a wrong proof"                       Wrong.agda 'module Wrong where\ndata F : Set where\ndata T : Set where\n  t : T\nx : F\nx = t\n'
        planted 1 "a postulate"                         Post.agda 'module Post where\ndata F : Set where\npostulate x : F\n'
        planted 1 "a hole"                              Hole.agda 'module Hole where\ndata F : Set where\nx : F\nx = ?\n'
        planted 1 "a lemma with no definition"          NoDef.agda 'module NoDef where\ndata F : Set where\nx : F\n' ;;
    coq)
        planted 0 "a true lemma passes"                 Good.v '(* no Axiom, not Admitted *)\nTheorem t : True.\nProof. exact I. Qed.\n'
        planted 1 "a wrong proof"                       Wrong.v 'Theorem t : False.\nProof. exact I. Qed.\n'
        planted 1 "Admitted"                            Admitted.v 'Theorem t : False.\nAdmitted.\n'
        planted 1 "an Axiom"                            Axiom.v 'Axiom t : False.\n'
        planted 1 "a Parameter"                         Param.v 'Parameter t : False.\n'
        planted 1 "an unfinished proof"                 Open.v 'Theorem t : False.\n' ;;
    *) echo "usage: $(basename "$0") [--real <idris2|lean4|agda|coq>]" >&2; exit 2 ;;
    esac
    echo "$CHECKS planted $PROVER lemma(s), $FAILED judged wrongly"
    [[ "$FAILED" -eq 0 ]]; exit
fi

# A PATH with the shell tools the gate needs and NO prover; fakes are added per case.
BASEBIN="$WORK/basebin"; mkdir -p "$BASEBIN"
for t in bash sed grep find sort comm mktemp cat head dirname basename rm tr cut wc awk env; do
    p="$(command -v "$t" 2>/dev/null || true)"
    [ -n "$p" ] && ln -s "$p" "$BASEBIN/$t"
done
FAKEBIN="$WORK/fakebin"; mkdir -p "$FAKEBIN"
for t in coqc lean agda; do
    cat >"$FAKEBIN/$t" <<'FAKE'
#!/usr/bin/env bash
if [ "${1:-}" = "--version" ]; then echo "fake 0"; exit 0; fi
# The fake agda refuses unless it is called with PROOF-POLICY §2.1's flags, so
# a gate that drops one of them fails these controls.
if [ "$(basename "$0")" = agda ]; then
  for flag in --safe --without-K --cubical-compatible; do
    case " $* " in *" $flag "*) ;; *) echo "error: fake agda called without $flag"; exit 1 ;; esac
  done
fi
f="${@: -1}"
if grep -q BROKEN "$f" 2>/dev/null; then echo "error: fake compile failure in $f"; exit 1; fi
if grep -q SILENTERR "$f" 2>/dev/null; then echo "error: fake reports an error but exits 0"; exit 0; fi
exit 0
FAKE
    chmod +x "$FAKEBIN/$t"
done

FAILED=0; CHECKS=0
# fixture NAME — a throwaway repo root holding only the gate and its scanner.
fixture() {
    local d="$WORK/$1"; mkdir -p "$d/scripts" "$d/verification/proofs/coq"
    cp "$REPO_DIR/scripts/check-proofs.sh" "$REPO_DIR/scripts/scan-dangerous.sh" "$d/scripts/"
    echo "$d"
}
# run LABEL WANT_RC DIR PROVER WITH_FAKES PATTERN
run() {
    local label="$1" want="$2" dir="$3" prover="$4" fakes="$5" pat="${6:-}" rc=0 out p
    p="$BASEBIN"; [ "$fakes" = yes ] && p="$FAKEBIN:$BASEBIN"
    out="$(PATH="$p" bash "$dir/scripts/check-proofs.sh" "$prover" 2>&1)" || rc=$?
    CHECKS=$((CHECKS + 1))
    if [ "$rc" -ne "$want" ]; then
        FAILED=$((FAILED + 1)); echo "  FAIL  $label (want rc=$want, got rc=$rc)"; printf '%s\n' "        ${out//$'\n'/$'\n'        }" | tail -12
    elif [ -n "$pat" ] && ! grep -qF -- "$pat" <<<"$out"; then
        FAILED=$((FAILED + 1)); echo "  FAIL  $label (rc ok, output lacks: $pat)"; printf '%s\n' "        ${out//$'\n'/$'\n'        }" | tail -12
    else
        echo "  PASS  $label"
    fi
}

# --- positive controls ---------------------------------------------------------
d="$(fixture ok)"; echo 'Lemma a : True. Proof. exact I. Qed.' >"$d/verification/proofs/coq/a.v"
echo 'verification/proofs/coq|a.v|gated|' >"$d/verification/proofs/coq/MANIFEST"
run "a gated module that compiles passes" 0 "$d" coq yes "RESULT: PASS"

d="$(fixture quar)"; echo 'BROKEN' >"$d/verification/proofs/coq/b.v"
echo 'verification/proofs/coq|b.v|quarantine| known broken' >"$d/verification/proofs/coq/MANIFEST"
run "a quarantined module that still fails passes" 0 "$d" coq yes "expected"

d="$(fixture none)"
for prover in coq agda lean4 idris2; do
    run "$prover without obligations needs no toolchain" 0 "$d" "$prover" no "nothing to check"
done
mkdir -p "$d/src/interface/Abi"
echo 'module Abi.Types' > "$d/src/interface/Abi/Types.idr"
run "Idris2 interface source requires a MANIFEST" 1 "$d" idris2 no "has no MANIFEST"
if bash "$d/scripts/scan-dangerous.sh" "$d/missing.idr" >/dev/null 2>&1; then
    echo "FAIL: scanner accepted a missing input" >&2
    exit 1
fi

d="$(fixture literal-dot)"
printf 'module Objxmagic\n' > "$d/clean.idr"
printf 'value = Obj.magic input\n' > "$d/unsafe.idr"
bash "$d/scripts/scan-dangerous.sh" "$d/clean.idr" >/dev/null
if bash "$d/scripts/scan-dangerous.sh" "$d/unsafe.idr" >/dev/null; then
    echo "FAIL: scanner accepted Obj.magic" >&2
    exit 1
fi
echo "  PASS  scanner matches the literal dot in Obj.magic"

d="$(fixture agdaflags)"; mkdir -p "$d/verification/proofs/agda"; echo 'module A where' >"$d/verification/proofs/agda/A.agda"
echo 'verification/proofs/agda|A.agda|gated|' >"$d/verification/proofs/agda/MANIFEST"
run "agda: the gate passes PROOF-POLICY §2.1's flags" 0 "$d" agda yes "RESULT: PASS"

# --- negative controls ---------------------------------------------------------
d="$(fixture notool)"; echo 'x' >"$d/verification/proofs/coq/a.v"
echo 'verification/proofs/coq|a.v|gated|' >"$d/verification/proofs/coq/MANIFEST"
run "a missing toolchain FAILS, it does not skip" 1 "$d" coq no "not found on PATH"

d="$(fixture gatedbad)"; echo 'BROKEN' >"$d/verification/proofs/coq/a.v"
echo 'verification/proofs/coq|a.v|gated|' >"$d/verification/proofs/coq/MANIFEST"
run "a gated module that does not compile fails" 1 "$d" coq yes "RESULT: FAIL"

d="$(fixture quarok)"; echo 'fine' >"$d/verification/proofs/coq/b.v"
echo 'verification/proofs/coq|b.v|quarantine| was broken' >"$d/verification/proofs/coq/MANIFEST"
run "a quarantined module that now compiles fails" 1 "$d" coq yes "UNEXPECTED"

d="$(fixture unlisted)"; echo 'fine' >"$d/verification/proofs/coq/a.v"; echo 'fine' >"$d/verification/proofs/coq/new.v"
echo 'verification/proofs/coq|a.v|gated|' >"$d/verification/proofs/coq/MANIFEST"
run "a proof on disk absent from the MANIFEST fails" 1 "$d" coq yes "absent from"

d="$(fixture stale)"; echo 'fine' >"$d/verification/proofs/coq/a.v"
printf 'verification/proofs/coq|a.v|gated|\nverification/proofs/coq|gone.v|gated|\n' >"$d/verification/proofs/coq/MANIFEST"
run "a MANIFEST entry for a missing file fails" 1 "$d" coq yes "stale entries"

d="$(fixture nomanifest)"; echo 'fine' >"$d/verification/proofs/coq/a.v"
run "proofs with no MANIFEST fail" 1 "$d" coq yes "has no MANIFEST"

d="$(fixture badstatus)"; echo 'fine' >"$d/verification/proofs/coq/a.v"
echo 'verification/proofs/coq|a.v|maybe|' >"$d/verification/proofs/coq/MANIFEST"
run "an unknown status fails" 1 "$d" coq yes "neither 'gated' nor 'quarantine'"

d="$(fixture notsource)"; echo 'text' >"$d/verification/proofs/coq/README.adoc"
echo 'verification/proofs/coq|README.adoc|quarantine| pretend' >"$d/verification/proofs/coq/MANIFEST"
run "a quarantined non-source file cannot pass as a proof" 1 "$d" coq yes "not a .v proof source"

d="$(fixture exit0err)"; echo 'SILENTERR' >"$d/verification/proofs/coq/a.v"; mkdir -p "$d/verification/proofs/lean4"
echo 'SILENTERR' >"$d/verification/proofs/lean4/a.lean"
echo 'verification/proofs/lean4|a.lean|gated|' >"$d/verification/proofs/lean4/MANIFEST"
run "lean4: exit 0 with an error line fails" 1 "$d" lean4 yes "RESULT: FAIL"

d="$(fixture hatch)"; printf 'Lemma a : True. Proof. Admitted.\n' >"$d/verification/proofs/coq/a.v"
echo 'verification/proofs/coq|a.v|gated|' >"$d/verification/proofs/coq/MANIFEST"
run "a module that compiles but uses Admitted fails" 1 "$d" coq yes "RESULT: FAIL"

# Lean4 and Coq axioms: refused, unless listed by name with a reason.
axioms() { # NAME PROVER FILE TEXT ALLOWED-AXIOMS-LINES
    local name="$1" prover="$2" file="$3" text="$4" allowed="${5:-}"
    d="$(fixture "$name")"; mkdir -p "$d/verification/proofs/$prover"
    printf '%b' "$text" >"$d/verification/proofs/$prover/$file"
    echo "verification/proofs/$prover|$file|gated|" >"$d/verification/proofs/$prover/MANIFEST"
    [[ -z "$allowed" ]] || printf '%b' "$allowed" >"$d/verification/proofs/ALLOWED-AXIOMS"
}
L=verification/proofs/lean4/a.lean; V=verification/proofs/coq/a.v
axioms leanax lean4 a.lean 'axiom em : True\n'
run "lean4: an unlisted axiom fails" 1 "$d" lean4 yes "axiom em"
axioms leanlisted lean4 a.lean 'axiom em : True\n' "$L|em| classical logic, on purpose\n"
run "lean4: a listed axiom passes and is printed" 0 "$d" lean4 yes "ALLOWED AXIOM: $L: em -- classical logic, on purpose"
axioms leannoreason lean4 a.lean 'axiom em : True\n' "$L|em| \n"
run "lean4: a listed axiom with no reason fails" 1 "$d" lean4 yes "has no reason"
axioms leanother lean4 a.lean 'axiom em : True\naxiom sneaky : False\n' "$L|em| on purpose\n"
run "lean4: an axiom beside a listed one fails" 1 "$d" lean4 yes "axiom sneaky"
axioms leanride lean4 a.lean 'axiom em : True theorem t : False := sorry\n' "$L|em| on purpose\n"
run "lean4: a hatch on a listed axiom's line fails" 1 "$d" lean4 yes "DANGEROUS"
axioms leanstale lean4 a.lean 'theorem t : True := trivial\n' "$L|gone| on purpose\n"
run "lean4: a listing that matches no axiom fails" 1 "$d" lean4 yes "names no axiom"
axioms leannative lean4 a.lean 'theorem t : True := by native_decide\n' "$L|t| on purpose\n"
run "lean4: native_decide cannot be listed" 1 "$d" lean4 yes "native_decide"
axioms leancomment lean4 a.lean '/- an axiom, sorry -/\ntheorem axioms_ok : True := trivial\n'
run "lean4: a word in a comment or a longer name passes" 0 "$d" lean4 yes "RESULT: PASS"
axioms coqax coq a.v 'Parameter p : nat.\n'
run "coq: an unlisted Parameter fails" 1 "$d" coq yes "Parameter p"
axioms coqlisted coq a.v 'Axiom ext : True.\n' "$V|ext| function extensionality\n"
run "coq: a listed axiom passes and is printed" 0 "$d" coq yes "ALLOWED AXIOM: $V: ext -- function extensionality"
axioms coqtwo coq a.v 'Axiom ext : True. Axiom bad : False.\n' "$V|ext| on purpose\n"
run "coq: a second axiom on the line fails" 1 "$d" coq yes "Axiom bad"

d="$(fixture agdaok)"; mkdir -p "$d/verification/proofs/agda"
printf '{-# OPTIONS --safe #-}\nmodule A where\n' >"$d/verification/proofs/agda/A.agda"
echo 'verification/proofs/agda|A.agda|gated|' >"$d/verification/proofs/agda/MANIFEST"
run "agda: a pragma without a warning flag passes" 0 "$d" agda yes "RESULT: PASS"

d="$(fixture agdawarn)"; mkdir -p "$d/verification/proofs/agda"
printf '{-# OPTIONS -W noerror #-}\nmodule A where\n' >"$d/verification/proofs/agda/A.agda"
echo 'verification/proofs/agda|A.agda|gated|' >"$d/verification/proofs/agda/MANIFEST"
run "agda: an OPTIONS pragma that overrides -W error fails" 1 "$d" agda yes "OPTIONS pragma sets a warning flag"

d="$(fixture agdawarnml)"; mkdir -p "$d/verification/proofs/agda"
printf '{-# OPTIONS\n   -W noerror #-}\nmodule A where\n' >"$d/verification/proofs/agda/A.agda"
echo 'verification/proofs/agda|A.agda|gated|' >"$d/verification/proofs/agda/MANIFEST"
run "agda: a warning override split across lines fails" 1 "$d" agda yes "OPTIONS pragma sets a warning flag"

d="$(fixture usage)"
run "an unknown prover is a usage error (rc 2)" 2 "$d" nonsense yes "usage:"

echo "$CHECKS controls, $FAILED failed"
[ "$FAILED" -eq 0 ]
