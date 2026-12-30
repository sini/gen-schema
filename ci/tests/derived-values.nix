{ genSchema, genMerge, ... }:
let
  s = genSchema;
  m = genMerge;
  t = m.types;
  positive = {
    check = v: v > 0;
    message = "count must be positive";
  };
  kind =
    validators:
    (s.evalSchema { } [
      {
        config.schema.spool = {
          inherit validators;
          options = {
            count = m.mkOption {
              type = s.refined t.int positive;
              default = 4;
            };
            label = m.mkOption {
              type = t.str;
              default = "kept";
            };
            next = m.mkOption { type = t.int; };
            lazy = m.mkOption {
              type = s.refined t.int (positive // { lazy = true; });
              default = 2;
            };
          };
        };
      }
    ]).spool;
  reg =
    k: opts: fields:
    (m.evalModuleTree { } [
      {
        options.spools = s.mkInstanceRegistry opts k;
        config.spools.a = fields;
      }
    ]).config.spools;
  k = kind [ ];
  given = x: (reg k { } { count = x; }).a;
  patch = a: (reg k { derive = _: { inherit a; }; } { }).a;
  refused = v: !(builtins.tryEval (builtins.deepSeq v null)).success;
  cell = expr: expected: { inherit expr expected; };
  rejects =
    field:
    kind [
      (s.mkFieldValidator {
        name = "reject";
        fields = [ field ];
        check = _: false;
        message = "reached";
      })
    ];
  absent = rejects "absent";
  declared = rejects "next";
  validator = kind [
    (s.mkValidator {
      name = "small";
      pred = x: x.count < 10;
      message = "too large";
    })
  ];
  wrong = {
    count = 11;
  };
  bad = patch { next = throw "unread next"; };
  valid = patch (rec {
    count = 7;
    next = count + 1;
  });
in
{
  flake.tests.derived-values = {
    test-recovery-once =
      cell
        (reg (rejects "count") {
          deriveEither = {
            onError = _: { a.label = "recovered"; };
            derive = xs: { right.a.label = xs.a.label + "-derived"; };
          };
        } { }).a.label
        "recovered-derived";
    test-derive-only-field =
      cell
        (
          let
            custom = kind [
              (s.mkFieldValidator {
                name = "positive-next";
                fields = [ "next" ];
                check = x: x.next > 0;
                message = "next must be positive";
              })
            ];
            hook = next: reg custom { derive = _: { a = { inherit next; }; }; } { next = 1; };
          in
          [
            (hook 3).a.next
            (refused (hook (-1)).a.next)
          ]
        )
        [
          3
          true
        ];
    test-replacement = cell [ valid.count valid.next ] [ 7 8 ];
    test-type =
      cell
        (map (v: refused v.count) [
          (given "text")
          (patch { count = "text"; })
        ])
        [
          true
          true
        ];
    test-refinement =
      cell
        (map (v: refused v.label) [
          (given (-1))
          (patch { count = (-1); })
        ])
        [
          true
          true
        ];
    test-plain = cell (refused (patch { next = "text"; }).next) true;
    test-extra-strict = cell (refused
      (reg k {
        extraModules = [ { options.extra = m.mkOption { type = s.refined t.int positive; }; } ];
        derive = _: { a.extra = (-1); };
      } { }).a.extra
    ) true;
    test-deferred-tree =
      cell
        (
          let
            tree =
              value:
              (reg k {
                extraModules = [
                  {
                    options.extra = m.mkOption { type = t.submodule { options.n = m.mkOption { type = t.int; }; }; };
                  }
                ];
                derive = _: { a.extra.n = value; };
              } { }).a;
          in
          [
            (tree 3).extra.n
            (tree "bad").label
            (refused (tree "bad").extra.n)
          ]
        )
        [
          3
          "kept"
          false
        ];
    test-structured-validator =
      let
        custom = kind [
          (s.mkFieldValidator {
            name = "child";
            fields = [ "child" ];
            check = x: builtins.isInt x.child.n;
            message = "child.n must be an integer";
          })
        ];
        read =
          n:
          (reg custom {
            extraModules = [
              {
                options.child = m.mkOption { type = t.submodule { options.n = m.mkOption { type = t.int; }; }; };
              }
            ];
            derive = _: { a.child = { inherit n; }; };
          } { child.n = 1; }).a.child.n;
      in
      cell [ (read 2) (refused (read "bad")) ] [ 2 true ];
    test-unread = cell [ bad.label (refused bad.next) ] [ "kept" true ];
    test-lazy =
      cell
        (
          let
            v = patch { lazy = (-1); };
          in
          [
            v.label
            (refused v.lazy)
          ]
        )
        [
          "kept"
          true
        ];
    test-extra = cell (refused
      (reg k {
        extraModules = [ { options.extra = m.mkOption { type = t.int; }; } ];
        deriveEither.derive = _: { right.a.extra = "text"; };
      } { }).a.extra
    ) true;
    test-pass = cell (refused
      (reg k {
        refinements.count = [
          {
            check = v: v < 6;
            message = "below six";
          }
        ];
        derive = _: { a.count = 7; };
      } { }).a.label
    ) true;
    test-validator =
      cell
        [
          (refused (reg validator { derive = _: { a = wrong; }; } { }).a.label)
          ((s.validateInstances validator { a = wrong; }) ? left)
        ]
        [ true true ];
    test-skip =
      cell
        (
          let
            xs = reg absent { } { };
          in
          [
            xs.a.label
            ((s.validateInstances absent xs) ? right)
          ]
        )
        [
          "kept"
          true
        ];
    test-declared =
      cell
        [
          (refused (reg declared { } { }).a.label)
          ((s.validateInstances declared { a = { }; }) ? left)
        ]
        [ true true ];
    test-given-first = cell (refused
      (reg k { derive = _: { a.count = 7; }; } { count = (-1); }).a.count
    ) true;
    test-overwrite-lazy = cell (reg k { derive = _: { a.lazy = 7; }; } { lazy = (-1); }).a.lazy 7;
  };
}
