# Two registries put together in one is exact; a set mixed by hand from two finished registries is not always seen. The
# programs are the README's, section "Putting two registries together". What is refused by name, and what recurses, is
# in `ci/tests-error.nix'.
{
  lib,
  genSchema,
  genMerge,
  ...
}:
let
  p = import ../test-fixtures/registries-composed.nix { inherit lib genSchema genMerge; };
  attempt =
    v:
    let
      r = builtins.tryEval (builtins.deepSeq v v);
    in
    if r.success then r.value else "REFUSED";
  row = expr: expected: { inherit expr expected; };
  readme = builtins.readFile ../../README.md;
  perEngine = f: lib.concatMapAttrs (engine: _: f engine) p.engines;
  show = builtins.mapAttrs (_: h: { inherit (h) name tag addr; });
  member = name: tag: addr: { inherit name tag addr; };

  composed = perEngine (
    engine:
    lib.concatMapAttrs (way: _: {
      "${engine}-${way}-serves" = row (attempt (p.load engine (p.ways engine "b2").${way})) "ours a";
      "${engine}-${way}-refuses-a-second" = row (attempt (
        p.load engine (p.ways engine "a").${way}
      )) "REFUSED";
    }) (p.ways engine "a")
    // {
      "${engine}-mapped-by-hand-serves-where-no-check-asks" = row (attempt (
        p.load engine (builtins.mapAttrs (_: h: h) (p.mixed engine p.strict "b2"))
      )) "ours a";
      "${engine}-mapped-by-hand-refuses-a-second-where-no-check-asks" = row (attempt (
        p.load engine (builtins.mapAttrs (_: h: h) (p.mixed engine p.strict "a"))
      )) "REFUSED";

      # the silent answer: two members of the saved identity, and one is served
      "${engine}-known-limit-mixed-by-hand-answers-in-silence" = row (attempt (
        p.load engine (p.mixed engine p.strict "a")
      )) "ours a";
      "${engine}-mixed-by-hand-does-hold-two" =
        row (map (h: h.name) (builtins.attrValues (p.mixed engine p.strict "a")))
          [
            "a"
            "a"
          ];

      "${engine}-foreign-declarations-serves" = row (attempt
        (p.foreign "declarations" engine "b2").both.b.tag
      ) "a";
      "${engine}-foreign-declarations-refuses-a-second" = row (attempt
        (p.foreign "declarations" engine "a").both.b.tag
      ) "REFUSED";
      "${engine}-foreign-definitions-serves" = row (attempt
        (p.foreign "definitions" engine "b2").both.b.tag
      ) "a";
      "${engine}-foreign-definitions-refuses-a-second" = row (attempt
        (p.foreign "definitions" engine "a").both.b.tag
      ) "REFUSED";
      "${engine}-foreign-lazy-checks-by-hand-serves" = row (attempt
        (p.foreign "lazy-checks" engine "b2").theirs.b.tag
      ) "a";
      "${engine}-foreign-lazy-checks-by-hand-refuses-a-second" = row (attempt
        (p.foreign "lazy-checks" engine "a").theirs.b.tag
      ) "REFUSED";
      "${engine}-known-limit-foreign-mixed-by-hand-answers-in-silence" = row (attempt
        (p.foreign "by-hand" engine "a").theirs.b.tag
      ) "a";

      # `==', `elem', `unique' and a method, over the paths to one member of a composed registry
      "${engine}-one-member-by-every-path" =
        let
          inherit (p.paths engine) one held;
        in
        row
          {
            eq = map (h: h == one) held;
            elem = map (h: builtins.elem one [ h ]) held;
            unique = builtins.length (lib.unique ([ one ] ++ held));
            method = map (h: h.hi "x") held;
          }
          {
            eq = map (_: true) held;
            elem = map (_: true) held;
            unique = 1;
            method = map (_: "tx") held;
          };

      # `mkMerge' merges the two declarations of `b': one member made of both
      "${engine}-mkMerge-makes-a-hybrid" =
        row
          (show (
            p.hostsOf engine p.strict [
              (genMerge.mkMerge [
                p.ours
                (removeAttrs {
                  a = { };
                  b.addr = "theirs";
                } [ "a" ])
              ])
            ]
          ))
          {
            a = member "a" "ours a" "-";
            b = member "b" "ours b" "theirs";
          };
      "${engine}-mkMerge-refuses-two-values-of-one-field" = row (attempt (
        show (
          p.hostsOf engine p.strict [
            (genMerge.mkMerge [
              p.ours
              (removeAttrs (p.theirs "b2") [ "a" ])
            ])
          ]
        )
      )) "REFUSED";
      "${engine}-removeAttrs-on-mkMerge-removes-nothing" = row (show (
        p.hostsOf engine p.strict [
          (genMerge.mkMerge [
            { inherit (p.ours) a; }
            (removeAttrs (genMerge.mkMerge [ { a.addr = "theirs"; } ]) [ "a" ])
          ])
        ]
      )) { a = member "a" "ours a" "theirs"; };
      "${engine}-removeAttrs-on-mkIf-removes-nothing" =
        row
          (builtins.attrNames (
            p.hostsOf engine p.strict [
              (removeAttrs (genMerge.mkIf true {
                a = { };
                c = { };
              }) [ "a" ])
            ]
          ))
          [
            "a"
            "c"
          ];

      # the members are new: the id is the source's. Under a strict check `==' with the source's member is false; without
      # one the answer for a function depends on the evaluator, so it is not pinned
      "${engine}-compares-by-id-with-the-source" =
        let
          withFunction = genSchema.evalSchema { } [
            {
              config.schema.host.options.fn = genMerge.mkOption {
                type = genMerge.types.raw;
                default = x: x;
                identity = false;
              };
            }
          ];
          one =
            (p.engines.${engine} [
              {
                options.hosts = genSchema.mkInstanceRegistry {
                  refinements.fn = [
                    {
                      check = _: true;
                      message = "yes";
                    }
                  ];
                } withFunction.host;
                config.hosts.a = { };
              }
            ]).config.hosts.a;
          two =
            (p.engines.${engine} [
              {
                options.hosts = genSchema.mkInstanceRegistry {
                  refinements.fn = [
                    {
                      check = _: true;
                      message = "yes";
                    }
                  ];
                } withFunction.host;
                config.hosts.a = { };
              }
            ]).config.hosts.a;
        in
        row
          [
            (one == two)
            (one.id_hash == two.id_hash)
          ]
          [ false true ];
    }
  );

  # a reference inside a taken declaration is looked up in the new registry
  inside =
    let
      kinds = genSchema.evalSchema { } [
        {
          config.schema.host.options.peer = genMerge.mkOption {
            type = genMerge.types.nullOr (genSchema.declarationOf "host");
            default = null;
          };
        }
      ];
      hosts =
        engine: declared:
        (p.engines.${engine} [
          (
            { config, ... }:
            {
              options.hosts = genSchema.mkInstanceRegistry { refs.peer = config.hosts; } kinds.host;
              config.hosts = declared;
            }
          )
        ]).config.hosts;
    in
    perEngine (engine: {
      "${engine}-a-taken-reference-needs-its-target" =
        row
          [
            (attempt
              (hosts engine {
                b.peer = "c";
                c = { };
              }).b.peer.name
            )
            (attempt (hosts engine { b.peer = "c"; }).b.peer.name)
          ]
          [ "c" "REFUSED" ];
    });

  # A ring under a strict check, bound `deferred': a renamed member loads
  ring =
    let
      kinds = genSchema.evalSchema { } [
        {
          config.schema.host.options.peer = genMerge.mkOption {
            type = genMerge.types.nullOr (genSchema.declarationOf "host");
            default = null;
          };
        }
      ];
    in
    perEngine (engine: {
      "${engine}-deferred-loads-a-renamed-member-in-a-ring" =
        row
          (p.engines.${engine} [
            (
              { config, ... }:
              {
                options.hosts = genSchema.mkInstanceRegistry {
                  refinements.peer = [
                    {
                      check = _: true;
                      message = "yes";
                    }
                  ];
                  ownRefs.peer = { };
                } kinds.host;
                config.hosts = {
                  a.peer = p.saved "host" "n";
                  k.name = "n";
                };
              }
            )
          ]).config.hosts.a.peer.name
          "n";
    });

  # A different kind requires a direct binding, even when both registries hold the key.
  deferredAcross =
    let
      kinds = genSchema.evalSchema { } [
        {
          config.schema = {
            a.options.x = genMerge.mkOption { type = genSchema.declarationOf "b"; };
            b.options.tag = genMerge.mkOption {
              type = genMerge.types.str;
              default = "-";
              identity = false;
            };
          };
        }
      ];
      read =
        engine: bind: key:
        attempt
          (p.engines.${engine} [
            (
              { config, ... }:
              {
                options.a = genSchema.mkInstanceRegistry (bind config.b) kinds.a;
                options.b = genSchema.mkInstanceRegistry { } kinds.b;
                config.a.own.x = key;
                config.b.theirs = { };
                config.b.own = { };
              }
            )
          ]).config.a.own.x.name;
    in
    perEngine (engine: {
      "${engine}-deferred-does-not-reach-another-registry" =
        row
          [
            (read engine (r: { refs.x = r; }) "theirs")
            (read engine (_: { ownRefs.x = { }; }) "theirs")
            (read engine (_: { ownRefs.x = { }; }) "own")
            # the old spelling
            (read engine (r: {
              refs.x = {
                instances = r;
                deferred = true;
              };
            }) "theirs")
            (read engine (r: {
              refs.x = {
                instances = r;
                deferred = true;
              };
            }) "own")
          ]
          [ "theirs" "REFUSED" "REFUSED" "REFUSED" "REFUSED" ];
    });

  # the README's programs, as they are printed
  printed =
    let
      block =
        start:
        start
        + builtins.head (
          lib.splitString "\n```" (builtins.elemAt (lib.splitString "```nix\n${start}" readme) 1)
        );
      example = ../test-fixtures/registries-composed-example.nix;
    in
    {
      the-example-is-the-file-that-runs = row (block "# `genSchema' and `genMerge'" + "\n") (
        builtins.readFile example
      );
      the-example-refuses = row (attempt (import example { inherit genSchema genMerge; })) "REFUSED";
      # not `lib.hasInfix': its pattern overflows the stack on a text of this size under Determinate
      the-definitions-program-is-the-one-that-runs = row (builtins.length (
        lib.splitString (lib.concatMapStringsSep "\n" (lib.removePrefix "  ") (
          lib.sublist 6 4 (
            lib.splitString "\n" (builtins.readFile ../test-fixtures/registries-composed-definitions.nix)
          )
        )) readme
      )) 2;
    };
in
{
  flake.tests.registry-composition = lib.mapAttrs' (name: lib.nameValuePair "test-${name}") (
    composed // inside // ring // deferredAcross // printed
  );
}
