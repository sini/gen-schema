{
  genSchema,
  genMerge,
  lib,
  ...
}:
let
  s = genSchema;
  m = genMerge;
  t = m.types;
  n = lib.types;
  cell = expr: expected: { inherit expr expected; };
  refused = x: !(builtins.tryEval (builtins.deepSeq x true)).success;
  opt = type: default: m.mkOption { inherit type default; };
  kind =
    hooked: type:
    (s.evalSchema { } [
      {
        config.schema.spool.options = {
          count = opt t.int 1;
          l =
            m.mkOption {
              inherit type;
              identity = false;
            }
            // (if hooked then { coerce = true; } else { });
        };
      }
    ]).spool;
  copy = xs: builtins.mapAttrs (_: x: x // { count = 7; }) xs;
  reg =
    type: opts: given:
    (m.evalModuleTree { } [
      {
        options.r = s.mkInstanceRegistry opts (kind ((opts.refs.l or { }) ? coerce) type);
        config.r.a = given;
      }
    ]).config.r.a;
  given = type: v: (reg type { } { l = v; }).l;
  copied = type: v: (reg type { derive = copy; } { l = v; }).l;
  derived = type: v: (reg type { derive = _: { a.l = v; }; } { }).l;
  leaf =
    type: v: bad:
    cell
      [
        (copied type v == given type v)
        (refused (derived type bad))
      ]
      [ true true ];
  bang = x: x + "!";
  cast = n.coercedTo n.str bang n.str;
  numeric = n.coercedTo n.str builtins.stringLength n.int;
  sub =
    ctor:
    ctor {
      options.f = m.mkOption {
        type = t.str;
        default = "x";
        apply = x: { p = x; };
      };
      options.g = m.mkOption {
        type = t.str;
        default = "x";
        apply = bang;
      };
      options.r = m.mkOption {
        type = t.int;
        default = 2;
        readOnly = true;
      };
      options.n = opt (s.refined t.int s.refinements.positive) 3;
    };
  inner = s.mkInstanceType { } (kind false t.int);
  tagged = m.mkOptionType {
    name = "tagged";
    description = "tagged";
    check = builtins.isString;
    merge = _: ds: { tag = (builtins.head ds).value; };
  };
  targets = {
    x = {
      name = "x";
      label = "kept";
    };
  };
  custom =
    default: v:
    if v == "primary" then
      targets.x
    else
      {
        name = v;
        via = default.label;
      };
  ref = s.declarationOf "spool";
  via =
    type: derive: v:
    (reg type {
      refs.l = {
        instances = targets;
        coerce = custom;
      };
      inherit derive;
    } { l = v; }).l;
  choose = t.either (t.lazyAttrsOf t.int) (t.lazyAttrsOf t.str);
  checked = (t.attrsOf t.int) // {
    verify = v: if v ? red then "red is reserved" else null;
  };
  mixed = {
    a = 1;
    b = "s";
  };
  result =
    type: v:
    let
      x = copied type v;
    in
    [
      x.f.p
      x.g
      x.r
      x.n
    ];
  store = {
    type = "derivation";
    outPath = builtins.toFile "sample" "example";
  };
in
{
  flake.tests.settled-derive = {
    test-entry-context =
      let
        declaration = { config, name, ... }: {
          options.things = opt (t.attrsOf t.int) { };
          options.main = m.mkOption {
            type = t.enum "things" (builtins.attrNames config.things);
            identity = false;
          };
          options.own = opt (t.enum "own" [ name ]) name;
          options.count = opt t.int 1;
        };
        example = {
          things.web = 80;
          main = "web";
        };
        run =
          extra: derive:
          (m.evalModuleTree { } [
            {
              options.r = s.mkInstanceRegistry {
                inherit derive;
                extraModules = lib.optional extra declaration;
              } (s.evalSchema { } [ { config.schema.spool = if extra then { } else declaration; } ]).spool;
              config.r.a = example;
            }
          ]).config.r.a;
      in
      cell
        (map
          (
            extra:
            let
              x = run extra copy;
            in
            [
              x.main
              x.own
              (run extra (_: {
                a = {
                  things.db = 81;
                  main = "db";
                };
              })).main
            ]
          )
          [
            false
            true
          ]
        )
        [
          [
            "web"
            "a"
            "db"
          ]
          [
            "web"
            "a"
            "db"
          ]
        ];
    test-nested-context =
      cell
        (copied (t.attrsOf (
          t.submodule (
            { name, ... }: {
              options.label = opt (t.enum "own" [ name ]) name;
            }
          )
        )) { web = { }; }).web.label
        "web";
    test-copy-unions =
      cell
        [
          (copied (n.either (n.attrsOf n.int) tagged) "abc").tag
          (copied (n.either (n.attrsOf n.int) (n.coercedTo n.str (x: { p = x; }) (n.attrsOf n.str))) "abc").p
        ]
        [ "abc" "abc" ];
    test-deferred-structures =
      cell
        [
          (derived (n.addCheck (n.nullOr n.int) (x: x != 3)) 3)
          (derived (t.submodule { freeformType = t.attrsOf t.int; }) { key = "v"; }).key
          (derived (sub t.submodule) { undeclared = 2; }).undeclared
        ]
        [ 3 "v" 2 ];
    test-coercion =
      cell
        [
          (given cast "abc")
          (copied cast "abc")
          (derived cast "abc")
          (derived numeric 3)
          (refused (derived numeric "abc"))
        ]
        [ "abc!" "abc!" "abc" 3 false ];
    test-nested = cell (result (sub t.submodule) { }) [
      "x"
      "x!"
      2
      3
    ];
    test-foreign = cell (result (sub n.submodule) { }) [
      "x"
      "x!"
      2
      3
    ];
    test-map = cell (copied (t.attrsOf (sub t.submodule)) { a = { }; }).a.f.p "x";
    test-list = cell (builtins.head (copied (t.listOf (sub t.submodule)) [ { } ])).g "x!";
    test-sibling =
      cell
        (
          let
            v = derived (sub t.submodule) {
              f.p = "p";
              n = (-1);
            };
          in
          [
            v.f.p
            (refused v.n)
            (builtins.attrNames v)
          ]
        )
        [
          "p"
          false
          [
            "f"
            "n"
          ]
        ];
    test-readonly = cell (derived (sub t.submodule) { r = 8; }).r 8;
    test-instance = cell (builtins.isString (copied inner { l = 1; }).id_hash) true;
    test-instance-map = cell (builtins.isString
      (copied (t.attrsOf inner) { item.l = 1; }).item.id_hash
    ) true;
    test-opaque =
      cell
        [
          (copied tagged "abc")
          (derived tagged { tag = "untouched"; })
        ]
        [
          { tag = "abc"; }
          { tag = "untouched"; }
        ];
    test-coerce-output = cell (via ref copy "x") {
      name = "x";
      via = "kept";
    };
    test-coerce-alias = cell (via ref (_: { a.l = "primary"; }) "x").label "kept";
    test-custom-list =
      cell
        (
          let
            xs = reg (t.listOf ref) {
              refs.l = {
                instances = targets;
                coerce = defaults: v: [
                  {
                    name = v;
                    via = (builtins.head defaults).label;
                  }
                ];
              };
              derive = copy;
            } { l = [ "x" ]; };
          in
          xs.l
        )
        [
          {
            name = "x";
            via = "kept";
          }
        ];
    test-custom-deferred =
      cell
        (
          let
            xs = reg ref {
              refs.l = {
                deferred = true;
                instances = throw "do not enter the completed registry";
                coerce = raw: default: v: {
                  name = v;
                  via = default.count;
                };
              };
              derive = _: { a.l = "a"; };
            } { };
          in
          xs.l
        )
        {
          name = "a";
          via = 1;
        };
    test-lazy =
      cell
        (
          let
            v = derived (t.lazyAttrsOf t.int) {
              a = 1;
              b = throw "cold";
            };
          in
          [
            v.a
            (refused v.b)
          ]
        )
        [
          1
          true
        ];
    test-union =
      cell
        [ (derived (t.either t.int t.str) "v") (refused (derived (t.either t.int t.str) false)) ]
        [ "v" false ];
    test-overlap =
      cell
        (map
          (v: [
            v.a
            (refused v.b)
          ])
          [
            (given choose mixed)
            (derived choose mixed)
          ]
        )
        [
          [
            1
            true
          ]
          [
            1
            false
          ]
        ];
    test-union-opaque = cell (derived (t.either t.int tagged) { tag = "v"; }) { tag = "v"; };
    test-deeper-choice =
      cell
        (
          let
            choice = t.either checked (t.attrsOf t.str);
            input.red = "later";
          in
          [
            (given choice input).red
            (derived choice input).red
            (refused (derived checked input))
          ]
        )
        [
          "later"
          "later"
          false
        ];
    test-coerced-child = cell (derived (t.attrsOf numeric) { a = 3; }).a 3;
    test-deferred-coerced-source = cell (refused (derived (t.attrsOf numeric) { a = "abc"; }).a) false;
    test-converter-is-cold = cell (derived (n.coercedTo n.str (_: throw "conversion") n.str) "ok") "ok";
    test-arm-order = cell (derived (t.either t.str (throw "unselected")) "ok") "ok";
    test-list-opaque = cell (copied (t.listOf tagged) [ "abc" ]) [ { tag = "abc"; } ];
    test-deferred-lazy = cell (derived (t.lazyAttrsOf t.int) { bad = "bad"; }).bad "bad";
    test-nested-null = cell (derived (n.nullOr numeric) null) null;
    test-stock-enum = leaf (n.enum [ "ok" ]) "ok" "wrong";
    test-passwd = leaf (n.passwdEntry n.str) "ok" "bad:name";
    test-attrs = leaf n.attrs { a = 1; } 5;
    test-inline = leaf n.luaInline (lib.mkLuaInline "true") false;
    test-unique = cell (derived (n.uniq n.int) "no") "no";
    test-port = leaf n.port 33 70000;
    test-pattern = leaf (n.strMatching "[a-z]+") "red" "23";
    test-nonempty = leaf n.nonEmptyStr "red" "";
    test-lines = leaf n.lines "red" 3;
    test-commas = leaf n.commas "red" 3;
    test-env = leaf n.envVar "red" 3;
    test-single = leaf n.singleLineStr "red" "a\nb";
    test-enum = leaf (t.enum "tint" [ "red" ]) "red" "blue";
    test-bool = leaf n.boolByOr true 3;
    test-package =
      cell
        (
          let
            v = copied n.package store;
          in
          [
            (n.package.check v)
            (v.outPath == (given n.package store).outPath)
            (refused (derived n.package 1))
          ]
        )
        [
          true
          true
          true
        ];
  };
}
