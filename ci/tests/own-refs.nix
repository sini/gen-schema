# A REGISTRY THAT REFERS TO ITSELF (`ownRefs.<field> = { coerce?; }`, lib/instance.nix `ownRegistry`): the field is looked up
# in the registry being declared, and an instance reads the member its registry hands out. Nothing names the registry, so
# nothing can name the wrong one.
#
# RED, the change that turns each of these cells:
#   test-an-empty-inlet-is-the-registry-without-it: `ownRegistry` laying its collection over a registry whose
#     `ownRefs` states no field (the two `bound == { }` tests, lib/instance.nix) moves the type's mark and every identity above it.
#   test-the-old-spelling-is-refused: reading `deferred = true` as a binding serves it.
{
  lib,
  genSchema,
  genMerge,
  ...
}:
let
  inherit (genSchema) declarationOf evalSchema mkInstanceRegistry;
  t = genMerge.types;
  n = lib.types;
  opt = type: default: genMerge.mkOption { inherit type default; };
  outside = type: default: opt type default // { identity = false; };
  engines = {
    gen = genMerge.evalModuleTree { };
    nixpkgs = modules: lib.evalModules { inherit modules; };
  };
  both = f: builtins.mapAttrs (_: f) engines;
  same = v: {
    gen = v;
    nixpkgs = v;
  };
  attempt =
    v:
    let
      r = builtins.tryEval (builtins.deepSeq v v);
    in
    if r.success then r.value else "REFUSED";
  saved = kind: name: {
    __reference = 1;
    inherit kind;
    fields = { inherit name; };
  };
  node =
    { config, ... }:
    {
      options = {
        size = outside t.int 0;
        peer = opt (t.nullOr (declarationOf "node")) null;
        seen = outside (t.nullOr t.int) (if config.peer == null then null else config.peer.size);
      };
    };
  kinds = evalSchema { } [
    {
      config.schema.node = node;
      config.schema.lamp.options.node = opt (declarationOf "node") null;
    }
  ];
  # one registry `r` with the options `o`, `m` of size 9 and `e` that refers to it
  reg =
    eval: o: change: more:
    (eval (
      [
        (
          { config, ... }:
          {
            options.r = change (mkInstanceRegistry (o config) kinds.node);
            config.r = {
              m.size = 9;
              e.peer = saved "node" "m";
            };
          }
        )
      ]
      ++ more
    )).config.r;
  answer = r: [
    r.e.seen
    r.e.peer.size
  ];
  own = _: { ownRefs.peer = { }; };
  plainly = eval: o: attempt (answer (reg eval o (x: x) [ ]));
  # the identities of a kind that embeds the registry `o`, of an entry of that kind, and the registry's own type
  marks =
    o:
    let
      c = genMerge.evalModuleTree { } [
        (
          { config, ... }:
          {
            options.schema = genSchema.mkSchemaOption { };
            config.schema = {
              inherit node;
              host.options.q = mkInstanceRegistry (o config) config.schema.node;
            };
            options.h = mkInstanceRegistry { } config.schema.host;
            options.r = mkInstanceRegistry (o config) config.schema.node;
            config.h.one = { };
            config.r.m = { };
          }
        )
      ];
    in
    {
      kind = c.config.schema.host.__mint.minted;
      entry = c.config.h.one.id_hash;
      member = c.config.r.m.id_hash;
      type = c.options.r.type.__mint.minted;
    };
  bound = config: { refs.peer = config.r; };
in
{
  flake.tests.own-refs = {
    test-a-reference-has-one-answer-inside-and-outside = {
      expr = both (
        eval:
        answer (reg eval own (x: x) [ ])
        ++ [
          # by key; inside the instance a key is the string it was written as
          (reg eval own (x: x) [ { config.r.e.peer = lib.mkForce "m"; } ]).e.peer.size
        ]
      );
      expected = same [
        9
        9
        9
      ];
    };
    # two registries of one kind, each bound to itself and to the other
    test-two-registries-each-read-their-own = {
      expr = both (
        eval:
        let
          c =
            (eval [
              (
                { config, ... }:
                {
                  options.a = mkInstanceRegistry { ownRefs.peer = { }; } kinds.node;
                  options.b = mkInstanceRegistry { ownRefs.peer = { }; } kinds.node;
                  options.c = mkInstanceRegistry { refs.peer = config.b; } kinds.node;
                  config = lib.genAttrs [ "a" "b" "c" ] (k: {
                    m.size =
                      {
                        a = 1;
                        b = 2;
                        c = 3;
                      }
                      .${k};
                    e.peer = saved "node" "m";
                  });
                }
              )
            ]).config;
        in
        map answer [
          c.a
          c.b
          c.c
        ]
      );
      expected = same [
        [
          1
          1
        ]
        [
          2
          2
        ]
        [
          2
          2
        ]
      ];
    };
    test-a-hook-is-handed-the-raw-members = {
      expr = both (
        eval:
        let
          hooked =
            (evalSchema { } [
              {
                config.schema.node.options = {
                  size = outside t.int 0;
                  peer = opt (t.nullOr (declarationOf "node")) null // {
                    coerce = true;
                  };
                };
              }
            ]).node;
        in
        (eval [
          {
            options.r = mkInstanceRegistry {
              ownRefs.peer.coerce =
                members: default: v:
                if v == "first" then members.m else default;
            } hooked;
            config.r = {
              m.size = 9;
              e.peer = "first";
            };
          }
        ]).config.r.e.peer.size
      );
      expected = same 9;
    };

    test-an-empty-inlet-is-the-registry-without-it = {
      expr = {
        identities = marks (c: bound c // { ownRefs = { }; }) == marks bound;
        # control: a stated field moves the type and the kind above it, and no member of the registry itself
        stated = builtins.mapAttrs (k: v: v == (marks bound).${k}) (marks own);
        values = both (eval: plainly eval (c: bound c // { ownRefs = { }; }));
      };
      expected = {
        identities = true;
        stated = {
          kind = false;
          entry = false;
          member = true;
          type = false;
        };
        values = same [
          9
          9
        ];
      };
    };

    test-malformed-own-references-are-refused = {
      expr = both (
        eval:
        map (o: plainly eval (_: o)) (
          map (ownRefs: { inherit ownRefs; }) [
            3
            null
            [ ]
            ""
            (x: x)
            { peer = 3; }
            { peer = null; }
            {
              peer.instances = { };
            }
            {
              peer = {
                m.size = 1;
              };
            }
            { peer.coerce = 3; }
            {
              peer = { };
              zz = { };
            }
          ]
          ++ [
            {
              ownRefs.peer = { };
              refs.peer = { };
            }
          ]
        )
      );
      expected = same (builtins.genList (_: "REFUSED") 12);
    };
    test-another-kind-is-refused-under-own-references = {
      expr = both (
        eval:
        attempt
          (eval [
            {
              options.lamps = mkInstanceRegistry { ownRefs.node = { }; } kinds.lamp;
              config.lamps.a.node = "a";
            }
          ]).config.lamps.a.node.name
      );
      expected = same "REFUSED";
    };
    # the binding that resolved here and could name another registry: one field, two answers
    test-the-old-spelling-is-refused = {
      expr = both (
        eval:
        map (o: plainly eval o) [
          (c: {
            refs.peer = {
              instances = c.r;
              deferred = true;
            };
          })
          (c: {
            refs.peer = {
              instances = c.r;
              deferred = true;
              coerce =
                _: default: _:
                default;
            };
          })
        ]
      );
      expected = same [
        "REFUSED"
        "REFUSED"
      ];
    };

    # a check that an author states on an instance, on the registry or on another declaration is kept under `ownRefs`
    # (a check stated with its own witness is not asked: on Lix the join of two containers loses it, own references or none)
    test-no-check-of-an-instance-is-lost = {
      expr =
        let
          ways = bad: ty: {
            addCheck = n.addCheck ty bad;
            check = ty // {
              check = bad;
            };
            verify = ty // {
              verify = v: if bad v then null else "refused";
            };
          };
          extra = t.submodule { options.w = outside t.int 7; };
          at =
            judge:
            lib.unique (
              builtins.concatMap (
                k:
                map attempt [
                  (answer (
                    reg engines.gen own (x: x) [
                      {
                        options.r = genMerge.mkOption {
                          type = t.attrsOf (ways (v: judge (!(v ? size))) extra).${k};
                        };
                      }
                    ]
                  ))
                  (answer (
                    reg engines.gen own (x: x) [
                      {
                        options.r = genMerge.mkOption { type = (ways (v: judge (!(v ? m))) (t.attrsOf extra)).${k}; };
                      }
                    ]
                  ))
                  (answer (
                    reg engines.gen own (
                      x:
                      x
                      // {
                        type = x.type.recarry {
                          element = (ways (v: judge (!(v ? size))) x.type.nestedTypes.elemType).${k};
                        };
                      }
                    ) [ ]
                  ))
                  (answer (
                    reg engines.gen (
                      c:
                      own c
                      // {
                        refinements.size = [
                          {
                            check = v: judge (v != 9);
                            message = "refused";
                          }
                        ];
                      }
                    ) (x: x) [ ]
                  ))
                ]
              ) (builtins.attrNames (ways (_: true) extra))
            );
        in
        {
          refusing = at (x: x);
          admitting = at (_: true);
        };
      expected = {
        refusing = [ "REFUSED" ];
        admitting = [
          [
            9
            9
          ]
        ];
      };
    };
  };
}
