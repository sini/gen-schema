# `checkRefinements` answers membership in `{v:B | e}`: the base type first and whole, then the conditions, on
# the value an ordinary option of the type would hold. The oracle for `held` rows is that option.
{
  genSchema,
  genMerge,
  lib,
  ...
}:
let
  inherit (genSchema) checkRefinements refined;
  inherit (genMerge)
    types
    mkOption
    mkForce
    mkDefault
    mkIf
    mkMerge
    ;
  named = message: check: { inherit check message; };
  not22 = named "22 is taken" (v: v != 22);
  port = refined types.int not22;
  record =
    default:
    types.submodule {
      options.port = mkOption {
        type = types.int;
        inherit default;
      };
    };
  recordNot22 = default: refined (record default) (named "22 is taken" (v: v.port != 22));
  # `[ ]` for a member, else the reasons.
  reasons = type: value: map (failure: failure.message) (checkRefinements "f" type value);
  serves =
    type: value:
    (builtins.tryEval (
      builtins.deepSeq
        (genMerge.evalModuleTree { } [
          {
            options.value = mkOption { inherit type; };
            config = { inherit value; };
          }
        ]).config.value
        true
    )).success;
  held = type: value: {
    checked = reasons type value == [ ];
    option = serves type value;
  };
  both = verdict: {
    checked = verdict;
    option = verdict;
  };
  switchedOff = "nothing is set: every definition is switched off";
  threw =
    name:
    "`<value>': reading it as type `${name}' threw, so that type's own merge refused it or a part of it throws; an option of that type shows the thrown text";
in
{
  flake.tests.refined-base-first = {
    # `v > 0` over text aborts, so a condition that ran would take the cell with it.
    test-the-base-is-asked-before-any-condition = {
      expr = checkRefinements "f" (refined types.int [
        (named "must be positive" (v: v > 0))
        (named "never answers" (_: throw "a condition ran"))
      ]) "5432";
      expected = [
        {
          field = "f";
          message = genMerge.verifyValue types.int "5432";
          value = "5432";
          lazy = false;
        }
      ];
    };
    test-the-base-is-asked-below-its-head = {
      expr =
        map
          (
            value:
            builtins.length (reasons (refined (types.listOf types.int) (named "never shown" (_: true))) value)
          )
          [
            [
              1
              2
            ]
            [
              1
              "a"
            ]
          ];
      expected = [
        0
        1
      ];
    };
    test-every-failing-condition-is-still-reported = {
      expr = reasons (refined types.int [
        (named "must be positive" (v: v > 0))
        not22
        (named "must be even" (v: v / 2 * 2 == v))
      ]) (-3);
      expected = [
        "must be positive"
        "must be even"
      ];
    };
    test-an-answer-that-is-not-a-boolean-is-a-failure = {
      expr = reasons (refined types.str (named "lower case" (builtins.match "[a-z]+"))) "wiki";
      expected = [ "the condition \"lower case\" answered a value of type list, not true or false" ];
    };
    test-a-wrapper-that-rewrites-the-check-is-asked = {
      expr = map (reasons (port // { check = v: port.check v && v != 7; })) [
        7
        8
      ];
      expected = [
        [ "not of type `int'" ]
        [ ]
      ];
    };
    # A merge that throws would take the neighbour's failure with it. The first row is a nixpkgs type whose own
    # merge refuses 22, the second a gen type whose definitions disagree, and the last fails its condition.
    test-a-merge-that-throws-is-one-failure-beside-the-others = {
      expr =
        builtins.concatMap
          (
            row:
            map (failure: { inherit (failure) field message; }) (checkRefinements row.field row.type row.value)
          )
          [
            {
              field = "picky";
              type = refined (lib.mkOptionType {
                name = "picky";
                check = builtins.isInt;
                merge = _: definitions: if (builtins.head definitions).value == 22 then throw "no 22" else 0;
              }) (named "never shown" (_: true));
              value = 22;
            }
            {
              field = "torn";
              type = refined types.int (named "never shown" (_: true));
              value = mkMerge [
                1
                2
              ];
            }
            {
              field = "port";
              type = port;
              value = 22;
            }
          ];
      expected = [
        {
          field = "picky";
          message = threw "picky";
        }
        {
          field = "torn";
          message = threw "int";
        }
        {
          field = "port";
          message = "22 is taken";
        }
      ];
    };
    # The same merge on a gen type: alone, inside a set, and as the base of a refined base. 23 is served.
    test-a-gen-type-whose-own-merge-refuses-is-refused =
      let
        any = named "never shown" (_: true);
        picky = types.mkOptionType {
          name = "picky";
          check = builtins.isInt;
          merge =
            _: definitions:
            if (builtins.head definitions).value == 22 then
              throw "no 22"
            else
              (builtins.head definitions).value;
        };
        rows = value: [
          (reasons (refined picky any) value)
          (reasons (refined (types.attrsOf picky) any) { a = value; })
          (reasons (refined (refined picky any) any) value)
        ];
      in
      {
        expr = {
          refused = rows 22;
          served = rows 23;
          option = map (serves picky) [
            22
            23
          ];
        };
        expected = {
          refused = [
            [ (threw "picky") ]
            [ (threw "attrsOf") ]
            [ (threw "picky") ]
          ];
          served = [
            [ ]
            [ ]
            [ ]
          ];
          option = [
            false
            true
          ];
        };
      };
    test-an-unread-part-is-not-forced = {
      expr = reasons (refined types.raw (named "has a" (v: v ? a))) { a = throw "the value was read"; };
      expected = [ ];
    };
    test-a-type-that-is-not-refined-has-no-failure = {
      expr = checkRefinements "f" types.int "5432";
      expected = [ ];
    };

    # ── THE VALUE THE CONDITIONS READ ──
    test-a-priority-is-removed = {
      expr = map (held port) [
        (mkForce 22)
        (mkDefault 22)
        (mkIf true 22)
        (mkMerge [
          (mkDefault 5432)
          22
        ])
        (mkForce 5432)
        (mkMerge [
          (mkDefault 22)
          5432
        ])
      ];
      expected = [
        (both false)
        (both false)
        (both false)
        (both false)
        (both true)
        (both true)
      ];
    };
    test-a-submodule-default-is-filled = {
      expr = [
        (held (recordNot22 22) { })
        (held (recordNot22 5432) { })
        (held (recordNot22 22) { port = 5432; })
        (held (recordNot22 5432) { port = mkForce 22; })
      ];
      expected = [
        (both false)
        (both true)
        (both true)
        (both false)
      ];
    };
    # The inner condition reads the held value too: on the raw `{ }` its `v.port` aborts.
    test-a-refined-base-reads-the-held-value = {
      expr = map (default: held (refined (recordNot22 default) (named "never shown" (_: true))) { }) [
        5432
        22
      ];
      expected = [
        (both true)
        (both false)
      ];
    };

    # ── NOTHING DEFINED ──
    # The option serves the type's empty value, which nobody wrote, so this row differs from it by design.
    test-a-value-switched-off-is-a-failure-marked-unset = {
      expr =
        map
          (
            type:
            map (failure: { inherit (failure) message unset; }) (checkRefinements "f" type (mkIf false 5432))
          )
          [
            port
            (refined (types.nullOr types.int) not22)
            (refined (refined (types.nullOr types.int) not22) not22)
          ];
      expected = builtins.genList (_: [
        {
          message = switchedOff;
          unset = true;
        }
      ]) 3;
    };
  };
}
