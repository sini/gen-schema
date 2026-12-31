# THE PER-PROCESS RUNNER — evaluates each cell in `tests-process-cells.nix` in its OWN evaluator
# process and asserts on the exit status, the printed value and a spy's trace count. gen-merge's and
# gen-scope's `ci/tests-process.nix` are the precedent: the verdict is a process predicate, so it is
# not a nix-unit output, and it is evidence only for the evaluator that computed it, so it is not a
# sandboxed check. As `apps.<system>.tests-process` its cells call the `nix-instantiate` on PATH, and
# gen-harness's `ci --tests-process` runs it in every column of `evaluators.yml`. Locally:
#   nix develop ./ci --command ci --tests-process
{ inputs, ... }:
{
  perSystem =
    { pkgs, ... }:
    {
      apps.tests-process.program = pkgs.writeShellScriptBin "tests-process" ''
        set -e
        # The tools the body calls, declared rather than ambient — and never an evaluator.
        export PATH=${
          pkgs.lib.makeBinPath [
            pkgs.coreutils
            pkgs.gnugrep
            pkgs.gnused
          ]
        }:$PATH
        cells=${./tests-process-cells.nix}
        TMPDIR=$(mktemp -d)
        export TMPDIR
        trap 'rm -rf "$TMPDIR"' EXIT
        cd "$TMPDIR"
        export NIX_STATE_DIR=$TMPDIR/nix-state NIX_LOG_DIR=$TMPDIR/nix-log
        echo "evaluator: $(nix-instantiate --version | sed -n 1p)"
        # A thunk count is defined only for a serial run, so the counted cells below (`cellThunks`) are
        # serial, and every other cell runs under the column's own evaluator, Determinate's parallel one
        # included. The options are resolved once (gen-harness `lib.serialEval`); `inst` carries them only
        # while NIX_SHOW_STATS is set, so a counted cell cannot run unpinned, nor a correctness cell pinned.
        # shellcheck disable=SC1091
        source ${inputs.gen-harness.lib.serialEval { inherit pkgs; }}
        serialEvalOptions "$(command -v nix-instantiate)" || {
          echo "tests-process: CONTROL FAILED: the serial options of $(command -v nix-instantiate) could not be resolved" >&2
          exit 2
        }
        echo "tests-process: serial options: ''${SERIAL_EVAL[*]:-(none)}"
        ran=0
        # The spy's trace label, generated fresh per run and never written down, so no text a cell
        # or a document carries can be mistaken for a firing.
        label="spy-$(head -c 12 /dev/urandom | od -An -tx1 | tr -d ' \n')"
        die() {
          echo "tests-process: FAILED at cell $1: $2" >&2
          exit 1
        }
        # inst <flag>...: one evaluation of the cells file, in its own process.
        inst() {
          nix-instantiate ''${NIX_SHOW_STATS:+"''${SERIAL_EVAL[@]}"} --eval --strict --readonly-mode "$@" \
            --argstr label "$label" \
            --argstr libSrc ${../lib} \
            --argstr preludeSrc ${inputs.gen-prelude} \
            --argstr identitySrc ${inputs.gen-identity} \
            --argstr graphSrc ${inputs.gen-graph} \
            --argstr algebraSrc ${inputs.gen-algebra} \
            --argstr typesSrc ${inputs.gen-merge.inputs.gen-types} \
            --argstr memoSrc ${inputs.gen-merge.inputs.gen-memo} \
            --argstr scopeSrc ${inputs.gen-merge.inputs.gen-scope} \
            --argstr mergeSrc ${inputs.gen-merge} \
            "$cells"
        }
        # evalArm <arm>: runs one cell in its own process; leaves rc, val and n (the spy's count) set.
        evalArm() {
          rc=0
          val=$(inst --argstr arm "$1" 2> "$TMPDIR/err") || rc=$?
          n=$(grep -c "trace: $label\$" "$TMPDIR/err" || true)
          ran=$((ran + 1))
          [ "$rc" -eq 0 ] || die "$1" "expected exit 0, got $rc: $(tail -n 3 "$TMPDIR/err")"
        }

        # The kind module's key reads the kind's mark, bound once per kind: the marks
        # minted for one kind do not move with its instance count. A mint inside `__functor` would run
        # once per instance and read 7 more here.
        evalArm mints-one-instance
        [ "$val" = "1" ] || die mints-one-instance "expected value 1, got '$val'"
        one=$n
        evalArm mints-eight-instances
        [ "$val" = "8" ] || die mints-eight-instances "expected value 8, got '$val'"
        eight=$n
        [ "$one" -ge 1 ] || die mints-one-instance "the spy counted no mint at all"
        [ "$eight" = "$one" ] || die mints-eight-instances "kind mints moved with the instance count: $one for 1 instance, $eight for 8"
        # The spy's live control: eight independent kinds mint at least eight times.
        evalArm mints-eight-kinds
        [ "$val" = "8" ] || die mints-eight-kinds "expected value 8, got '$val'"
        [ "$n" -ge 8 ] || die mints-eight-kinds "the spy's control expected at least 8 mints, counted $n"

        control=$n

        # The constant component tags are minted once per evaluation: one component
        # mint per parentless kind beside them, so four kinds mint three more than one kind does. The empty
        # record's tag is one of the constants since the mark came to tell `{ }` from `[ ]`.
        evalArm component-mints-one-kind
        [ "$val" = "1" ] || die component-mints-one-kind "expected value 1, got '$val'"
        c1=$(grep -c "trace: $label-component\$" "$TMPDIR/err" || true)
        evalArm component-mints-four-kinds
        [ "$val" = "4" ] || die component-mints-four-kinds "expected value 4, got '$val'"
        c4=$(grep -c "trace: $label-component\$" "$TMPDIR/err" || true)
        [ "$c1" -ge 1 ] || die component-mints-one-kind "the spy counted no component mint at all"
        [ "$c1" = "4" ] && [ "$c4" = "7" ] ||
          die component-mints-four-kinds "expected 4 component mints for 1 kind and 7 for 4 (one per kind and the three constants once), counted $c1 and $c4"

        # An `mkType`-arm kind's mark is bound once, read by `__mint` and by
        # the node record gen-merge reads where two constructions meet: two constructions mint two marks.
        evalArm mktype-two-constructions-mints
        [ "$val" = "2" ] || die mktype-two-constructions-mints "expected value 2, got '$val'"
        [ "$n" = "2" ] || die mktype-two-constructions-mints "expected 2 kind mints (one per construction), counted $n"

        # A refined type applies each predicate once per
        # demanded value, inside a kind (strict or lazy) and outside one.
        for c in refined-cost-in-kind:5:1 refined-cost-in-kind-lazy:5:1 refined-cost-outside:5:1 \
          "refined-cost-outside-list:[ 1 2 3 ]:3"; do
          cell=''${c%%:*}
          rest=''${c#*:}
          evalArm "$cell"
          [ "$val" = "''${rest%:*}" ] || die "$cell" "expected value ''${rest%:*}, got '$val'"
          [ "$n" = "''${rest##*:}" ] || die "$cell" "expected ''${rest##*:} predicate applications, counted $n"
        done
        # A deferred reference is judged once for the registry and for a module inside the instance.
        evalArm deferred-reference-judged
        [ "$val" = '"b"' ] || die deferred-reference-judged "expected \"b\", got '$val'"
        outside=$n
        [ "$outside" = "7" ] || die deferred-reference-judged "expected 7 predicate applications, counted $outside"
        evalArm deferred-reference-judged-inside
        [ "$val" = '"bkey"' ] || die deferred-reference-judged-inside "expected \"bkey\", got '$val'"
        [ "$n" = "$outside" ] || die deferred-reference-judged-inside "a reader inside the instance judged again: $outside without it, $n with it"
        # An ill-typed predicate aborts uncatchably, and the abort names the refinement. --show-trace is
        # passed here rather than read from nix.conf: without it Lix truncates the frame that names it.
        rc=0
        inst --show-trace --argstr arm refined-attribution > /dev/null 2> "$TMPDIR/err" || rc=$?
        ran=$((ran + 1))
        [ "$rc" -ne 0 ] || die refined-attribution "expected a refusal, got exit 0"
        grep -q 'cannot compare an integer with a string' "$TMPDIR/err" ||
          die refined-attribution "expected the comparison abort: $(tail -n 3 "$TMPDIR/err")"
        attributed=$(grep -c 'gen-schema: refined: while checking the refinement "must be positive"' "$TMPDIR/err" || true)
        [ "$attributed" = "1" ] || die refined-attribution "expected 1 attribution line, counted $attributed"

        # An identity-bearing collection that reads its own kind's instance aborts
        # uncatchably, and the abort names the kind and the collection. --show-trace as above.
        rc=0
        inst --show-trace --argstr arm collection-identity-guard > /dev/null 2> "$TMPDIR/err" || rc=$?
        ran=$((ran + 1))
        [ "$rc" -ne 0 ] || die collection-identity-guard "expected an abort, got exit 0"
        grep -q 'infinite recursion' "$TMPDIR/err" ||
          die collection-identity-guard "expected the recursion abort: $(tail -n 3 "$TMPDIR/err")"
        guarded=$(grep -c "gen-schema: while minting the identity of kind 'host' over its component 'collections.excludes'" "$TMPDIR/err" || true)
        [ "$guarded" -ge 1 ] || die collection-identity-guard "expected the attribution naming 'collections.excludes', counted 0"

        # A computed field partial on the projected declaration aborts, attributed.
        rc=0
        inst --show-trace --argstr arm computed-projection-attribution > /dev/null 2> "$TMPDIR/err" || rc=$?
        ran=$((ran + 1))
        [ "$rc" -ne 0 ] || die computed-projection-attribution "expected an abort, got exit 0"
        projected=$(grep -c "gen-schema: while minting the identity of kind 'host' over its component 'computed.firstTag'" "$TMPDIR/err" || true)
        [ "$projected" -ge 1 ] || die computed-projection-attribution "expected the attribution naming 'computed.firstTag', counted 0"

        # The same abort met through an instance read (the stamp's path), attributed.
        rc=0
        inst --show-trace --argstr arm computed-projection-instance > /dev/null 2> "$TMPDIR/err" || rc=$?
        ran=$((ran + 1))
        [ "$rc" -ne 0 ] || die computed-projection-instance "expected an abort, got exit 0"
        projectedInst=$(grep -c "gen-schema: while minting the identity of kind 'host' over its component 'computed.firstTag'" "$TMPDIR/err" || true)
        [ "$projectedInst" -ge 1 ] || die computed-projection-instance "expected the attribution naming 'computed.firstTag', counted 0"

        # The guard over a collection whose tag sorts after every built-in's.
        rc=0
        inst --show-trace --argstr arm collection-identity-guard-sorted-last > /dev/null 2> "$TMPDIR/err" || rc=$?
        ran=$((ran + 1))
        [ "$rc" -ne 0 ] || die collection-identity-guard-sorted-last "expected an abort, got exit 0"
        grep -q 'infinite recursion' "$TMPDIR/err" ||
          die collection-identity-guard-sorted-last "expected the recursion abort: $(tail -n 3 "$TMPDIR/err")"
        guardedLast=$(grep -c "gen-schema: while minting the identity of kind 'host' over its component 'collections.zones'" "$TMPDIR/err" || true)
        [ "$guardedLast" -ge 1 ] || die collection-identity-guard-sorted-last "expected the attribution naming 'collections.zones', counted 0"

        # Kinds meet by declaration node, so the instance read beside another tree's same-named kind
        # composes and reads the instance's own address.
        rc=0
        residue=$(inst --argstr arm inheriting-same-name-residue 2> "$TMPDIR/err") || rc=$?
        ran=$((ran + 1))
        [ "$rc" -eq 0 ] || die inheriting-same-name-residue "expected the address, got rc $rc: $(tail -n 3 "$TMPDIR/err")"
        [ "$residue" = '"10.0.1.1"' ] || die inheriting-same-name-residue "expected \"10.0.1.1\", got $residue"

        # A kind chain's cost is linear in its depth: one host of the deepest kind of
        # a 16-, 32- and 64-deep chain (values and `id_hash`), the per-level slope from 32 to 64 over the
        # slope from 16 to 32 at most 1.30. A cost quadratic in depth doubles the slope per doubling (the
        # bundle without the layering reads 1.82, main 1.84); the layered chain reads 1.11 on Nix,
        # Determinate and Lix. The value, not the counts, is pinned: counts differ by evaluator. Scope:
        # single-parent chains of plain attrset kinds at k <= 64; the inheritance-cycle walk's own
        # quadratic term is present and within the bound.
        thunks=""
        cellThunks() {
          rm -f "$TMPDIR/stats"
          rc=0
          export NIX_SHOW_STATS=1 NIX_SHOW_STATS_PATH="$TMPDIR/stats"
          val=$(inst --argstr arm "$1" 2> "$TMPDIR/err") || rc=$?
          unset NIX_SHOW_STATS NIX_SHOW_STATS_PATH
          ran=$((ran + 1))
          [ "$rc" -eq 0 ] || die "$1" "expected exit 0, got $rc: $(tail -n 3 "$TMPDIR/err")"
          thunks=$(tr -d ' \n' < "$TMPDIR/stats" | grep -o '"nrThunks":[0-9]*' | cut -d: -f2 || true)
          [ -n "$thunks" ] || die "$1" "the evaluator wrote no nrThunks to $TMPDIR/stats: cannot measure"
        }
        cellThunks depth-host-16
        [ "$val" = "64" ] || die depth-host-16 "expected value 64, got '$val'"
        d16=$thunks
        cellThunks depth-host-32
        [ "$val" = "128" ] || die depth-host-32 "expected value 128, got '$val'"
        d32=$thunks
        cellThunks depth-host-64
        [ "$val" = "256" ] || die depth-host-64 "expected value 256, got '$val'"
        d64=$thunks
        s1=$(((d32 - d16) / 16))
        s2=$(((d64 - d32) / 32))
        [ "$s1" -gt 0 ] || die depth-host-32 "the slope from 16 to 32 is $s1 thunks per level: cannot measure"
        [ $((s2 * 100)) -le $((s1 * 130)) ] ||
          die depth-host-64 "a kind chain's cost is superlinear in depth: $s1 thunks per level from 16 to 32, $s2 from 32 to 64, a ratio over 1.30"

        # A kind's reference key under a schema of 1, 4, 16 and 64 collections, each
        # declaring `merge`: the schema's construction digest reads every collection once, so the cost is
        # linear in the collection count, the per-collection slope from 16 to 64 at most 1.30 times the
        # slope from 4 to 16. A digest reading every collection per collection doubles the slope per
        # quadrupling. The value, not the counts, is pinned.
        cellThunks merge-collections-1
        [ "$val" = "1" ] || die merge-collections-1 "expected value 1, got '$val'"
        m1=$thunks
        cellThunks merge-collections-4
        [ "$val" = "4" ] || die merge-collections-4 "expected value 4, got '$val'"
        m4=$thunks
        cellThunks merge-collections-16
        [ "$val" = "16" ] || die merge-collections-16 "expected value 16, got '$val'"
        m16=$thunks
        cellThunks merge-collections-64
        [ "$val" = "64" ] || die merge-collections-64 "expected value 64, got '$val'"
        m64=$thunks
        r1=$(((m16 - m4) / 12))
        r2=$(((m64 - m16) / 48))
        [ "$r1" -gt 0 ] || die merge-collections-16 "the slope from 4 to 16 is $r1 thunks per collection: cannot measure"
        [ $((r2 * 100)) -le $((r1 * 130)) ] ||
          die merge-collections-64 "a kind key's cost is superlinear in the schema's collections: $r1 thunks per collection from 4 to 16, $r2 from 16 to 64, a ratio over 1.30"

        # 0/0 is a false pass: the runner must have executed every cell above.
        [ "$ran" = "25" ] || die runner "expected 25 evaluations, ran $ran"
        echo "tests-process: 25 cells, every exit read unpiped; kind mints $one for 1 instance and $eight for 8; spy control $control; component mints $c1 for 1 kind and $c4 for 4; mkType two-construction mints 2; refined predicate applications 1/1/1/3; attribution $attributed; identity guard $guarded / $guardedLast; projection $projected / $projectedInst; depth thunks $d16 / $d32 / $d64, slopes $s1 / $s2 thunks per level; merge-collection key thunks $m1 / $m4 / $m16 / $m64, slopes $r1 / $r2 thunks per collection"
      '';
    };
}
