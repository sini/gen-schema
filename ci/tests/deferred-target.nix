{ genSchema, genMerge, ... }:
let
  inherit (import ../test-fixtures/deferred-target.nix { inherit genSchema genMerge; }) read;
  both =
    opts:
    let
      r = read opts;
    in
    [
      r.inside
      r.outside
    ];
  refused = v: !(builtins.tryEval (builtins.deepSeq v v)).success;
  forms = map (form: { inherit form; }) [
    "key"
    "value"
    "saved"
  ];
  cross = forms ++ [
    { key = "local"; }
    { key = "remote"; }
    { key = "missing"; }
    { supply = _: throw "UNREAD"; }
    { supply = _: 4; }
  ];
in
{
  flake.tests.deferred-target = {
    test-two-registries-of-one-kind-bind-directly =
      let
        kind =
          (genSchema.evalSchema { } [
            {
              config.schema.node.options.peer = genMerge.mkOption {
                type = genMerge.types.nullOr (genSchema.declarationOf "node");
                default = null;
              };
            }
          ]).node;
        ring =
          strict:
          let
            registry =
              other:
              genSchema.mkInstanceRegistry (
                {
                  refs.peer = other;
                }
                // (
                  if strict then
                    {
                      refinements.peer = [
                        {
                          check = _: true;
                          message = "ok";
                        }
                      ];
                    }
                  else
                    { }
                )
              ) kind;
            r =
              (genMerge.evalModuleTree { } [
                ({ config, ... }: {
                  options.left = registry config.right;
                  options.right = registry config.left;
                  config.left.start.peer = "middle";
                  config.right.middle.peer = "end";
                  config.left.end = { };
                })
              ]).config;
          in
          [
            r.left.start.peer.name
            r.left.start.peer.peer.name
          ];
      in
      {
        expr = map ring [
          false
          true
        ];
        expected = [
          [
            "middle"
            "end"
          ]
          [
            "middle"
            "end"
          ]
        ];
      };
    test-other-kind-refuses-at-either-reader = {
      expr = builtins.all (x: x) (
        builtins.concatMap (
          opts:
          builtins.concatMap
            (
              hooked:
              map
                (
                  old:
                  let
                    r = read (opts // { inherit hooked old; });
                  in
                  refused r.inside && refused r.outside
                )
                [
                  true
                  false
                ]
            )
            [
              true
              false
            ]
        ) cross
      );
      expected = true;
    };
    test-direct-reads-the-other-kind = {
      expr = map (opts: both (opts // { deferred = false; })) forms;
      expected = map (_: [
        [ "other" ]
        [ "other" ]
      ]) forms;
    };
    # Two registries of one kind: the binding that named the one and resolved in the other is refused, and a field bound
    # to its own registry has one answer, inside the instance and outside.
    test-same-kind-other-registry-has-one-answer = {
      expr = {
        own = both {
          target = "a";
          form = "saved";
        };
        direct = both {
          target = "a";
          form = "saved";
          deferred = false;
        };
        old =
          let
            r = read {
              target = "a";
              form = "saved";
              old = true;
            };
          in
          map refused [
            r.inside
            r.outside
          ];
      };
      expected = {
        own = [
          [ "local" ]
          [ "local" ]
        ];
        direct = [
          [ "other" ]
          [ "other" ]
        ];
        old = [
          true
          true
        ];
      };
    };
    test-renamed-strict-self = {
      expr =
        (read {
          target = "a";
          own = true;
          strict = true;
          form = "saved";
          key = "renamed";
        }).name;
      expected = "renamed";
    };
  };
}
