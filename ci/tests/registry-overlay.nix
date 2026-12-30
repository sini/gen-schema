{ genSchema, genMerge, ... }:
let
  s = genSchema;
  m = genMerge;
  t = m.types;
  option = type: default: m.mkOption { inherit type default; };
  kind =
    extra: validators:
    (s.evalSchema { } [
      {
        config.schema.spool = {
          inherit validators;
          options = {
            label = option t.str "kept";
            count = option t.int 4;
          }
          // extra;
        };
      }
    ]).spool;
  registry =
    k: opts: records:
    (m.evalModuleTree { } [
      {
        options.spools = s.mkInstanceRegistry opts k;
        config.spools = records;
      }
    ]).config.spools;
  run = k: opts: (registry k opts { a = { }; }).a;
  plain = kind { } [ ];
  cell = expr: expected: { inherit expr expected; };
  refuses = x: !(builtins.tryEval (builtins.deepSeq x null)).success;
  small = kind { } [
    (s.mkValidator {
      name = "small";
      message = "too large";
      pred = v: v.count < 10;
    })
  ];
  repair =
    initial: patch:
    (registry small {
      deriveEither = {
        onError = _: { a.count = 1; };
        derive = _: { right.a = patch; };
      };
    } { a.count = initial; }).a.count;
  own =
    field: extras:
    (run plain {
      extraModules = extras;
      derive = _: { a.${field} = 5; };
    }).${field};
  odd = kind { } [
    (s.mkFieldValidator {
      name = "positive";
      fields = [ "extra" ];
      message = "positive only";
      check = v: v.extra > 0;
    })
  ];
  mixed =
    n:
    (registry odd
      {
        derive = _: {
          ${n}.extra = 1;
          b.label = "z";
        };
      }
      {
        ${n} = { };
        b = { };
      }
    ).b.label;
  targets = registry plain { } { x = { }; };
  peer = s.declarationOf "spool";
  reference =
    deferred: type: value:
    let
      k = kind { peer = m.mkOption { inherit type; }; } [ ];
      xs =
        registry k
          {
            refs.peer =
              if deferred then
                {
                  deferred = true;
                  instances = xs;
                }
              else
                targets;
            derive = _: { a.peer = value; };
          }
          {
            a = { };
            b = { };
          };
    in
    xs.a.peer;
  copy = xs: builtins.mapAttrs (_: x: x // { count = 7; }) xs;
  applied = kind {
    f = m.mkOption {
      type = t.str;
      default = "x";
      apply = x: { p = x; };
    };
  } [ ];
  refined = s.refined t.int {
    check = x: x > 0;
    message = "positive";
  };
  extra = {
    options.e = m.mkOption { type = refined; };
  };
  side =
    derive:
    (registry plain {
      inherit derive;
      extraModules = [ extra ];
    } { a = if derive == null then { e = (-1); } else { }; }).a;
in
{
  flake.tests.registry-overlay = {
    test-repaired-input-is-not-an-exemption =
      cell
        [
          (repair 11 { count = 50; })
          (repair 2 { count = 50; })
          (repair 11 { })
        ]
        [ 1 1 1 ];
    test-injected =
      cell
        (map
          (
            field:
            map (mods: refuses (own field mods)) [
              [ ]
              [ extra ]
            ]
          )
          [
            "name"
            "id_hash"
          ]
        )
        [
          [
            true
            true
          ]
          [
            true
            true
          ]
        ];
    test-field-per-entry =
      cell
        (map
          (
            n:
            (s.validateInstances odd {
              b = { };
              ${n}.extra = (-1);
            })
              ? left
          )
          [
            "a"
            "z"
          ]
        )
        [
          true
          true
        ];
    test-no-cross-read =
      cell
        (map mixed [
          "a"
          "z"
        ])
        [
          "z"
          "z"
        ];
    test-bound-missing =
      cell
        (map (d: refuses (reference d peer "ghost")) [
          false
          true
        ])
        [
          true
          true
        ];
    test-bound-list = cell (refuses (reference false (t.listOf peer) [ "ghost" ])) true;
    test-bound-present =
      cell
        (map (x: x.name or "raw") [
          (reference false peer "x")
          (reference true peer "b")
          (reference false peer targets.x)
        ])
        [
          "x"
          "b"
          "x"
        ];
    test-bound-forged = cell (refuses (reference false peer { bogus = 1; })) true;
    test-apply-is-settled = cell (run applied { derive = copy; }).f { p = "x"; };
    test-apply-output = cell (run applied { derive = _: { a.f.p = "y"; }; }).f.p "y";
    test-copied-strict-apply =
      cell
        (run (kind {
          f = m.mkOption {
            type = refined;
            default = 3;
            apply = toString;
          };
        } [ ]) { derive = copy; }).label
        "kept";
    test-direct-ref =
      cell
        (
          let
            k = kind { peer = m.mkOption { type = s.declarationOf targets; }; } [ ];
            get = value: (run k { derive = _: { a.peer = value; }; }).peer;
          in
          [
            (get "x").name
            (refuses (get "ghost"))
          ]
        )
        [
          "x"
          true
        ];
    test-strict-extra-on-read =
      cell
        (map
          (a: [
            a.label
            (refuses a.e)
          ])
          [
            (side null)
            (side (_: {
              a.e = (-1);
            }))
          ]
        )
        [
          [
            "kept"
            true
          ]
          [
            "kept"
            true
          ]
        ];
    test-undefined-extra-copied = cell (side copy).label "kept";
  };
}
