{
  lib,
  genSchema,
  genMerge,
  ...
}:
let
  s = genSchema;
  m = genMerge;
  t = m.types;
  peer = s.declarationOf "spool";
  list = t.listOf peer;
  kinds = (
    s.evalSchema { } [
      {
        config.schema.user.options.count = m.mkOption {
          type = t.int;
          default = 1;
        };
      }
    ]
  );
  uid =
    number:
    (m.evalModuleTree { } [
      (import ../test-fixtures/derive-users.nix {
        inherit lib genSchema;
        config.schema = kinds;
        assignIds = _: users: lib.mapAttrs (_: _: number) users;
      })
      { config.fleet.users.tux = { }; }
    ]).config.fleet.users.tux.uid;
  read =
    ty: binding: v:
    let
      k =
        (s.evalSchema { } [
          {
            config.schema.spool.options.peers = m.mkOption { type = ty; } // {
              coerce = binding == "custom";
            };
          }
        ]).spool;
    in
    (m.evalModuleTree { } [
      ({ config, ... }: {
        options.r = s.mkInstanceRegistry {
          refs.peers =
            if binding == "deferred" then
              {
                deferred = true;
                instances = config.r;
              }
            else if binding == "custom" then
              {
                instances.x = {
                  name = "x";
                };
                coerce = default: _: default;
              }
            else
              {
                x = {
                  name = "x";
                };
              };
          derive = _: { a.peers = v; };
        } k;
        config.r.a.peers = if ty.name == "attrsOf" then { } else [ ];
      })
    ]).config.r.a.peers;
  refused = v: !(builtins.tryEval (builtins.deepSeq v true)).success;
  bad = ty: v: refused (read ty "plain" v);
in
{
  flake.tests.derived-containers = {
    test-readme = {
      expr = [
        (
          let
            fixture = builtins.readFile ../test-fixtures/derive-users.nix;
            readme = builtins.readFile ../../README.md;
          in
          builtins.replaceStrings [ fixture ] [ "" ] readme != readme
        )
        (uid 1234)
        (refused (uid "text"))
      ];
      expected = [
        true
        1234
        true
      ];
    };
    test-outer = {
      expr = [
        (bad list "x")
        (bad list 5)
        (bad list null)
        (bad (s.setOf peer) "x")
        (bad (t.attrsOf peer) [ "x" ])
        (bad (t.nullOr list) "x")
      ];
      expected = lib.replicate 6 true;
    };
    test-inner = {
      expr = [
        (bad (t.attrsOf list) { k = "x"; })
        (bad (t.listOf list) [ "x" ])
        (bad (t.listOf (t.attrsOf peer)) [ "x" ])
        (bad (t.listOf (s.setOf peer)) [ "x" ])
      ];
      expected = lib.replicate 4 true;
    };
    test-bindings = {
      expr = [
        (refused (read list "deferred" "a"))
        (refused (read list "custom" "x"))
        (map (p: p.name) (read list "plain" [ "x" ]))
      ];
      expected = [
        true
        true
        [ "x" ]
      ];
    };
  };
}
