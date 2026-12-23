{
  lib,
  prelude,
  genSchema,
  genMerge,
  genAlgebra,
  ...
}:
let
  R = genAlgebra.record;
  record = R;
  mixinLib = import ../../lib/mixin.nix { inherit prelude record; };
  inherit (mixinLib)
    mkMixin
    composeMixins
    beta
    applyMixin
    ;

  a =
    mkMixin
      {
        requires = [ "port" ];
        provides = [ "metrics_port" ];
        name = "a";
      }
      (parent: {
        metrics_port = (R.select "port" parent) + 1000;
      });

  b =
    mkMixin
      {
        requires = [ "metrics_port" ];
        provides = [ "metrics_url" ];
        name = "b";
      }
      (parent: {
        metrics_url = "http://localhost:${toString (R.select "metrics_port" parent)}";
      });

  # The law's fixture: a kind already holding the contested field `x`, and members that each write
  # `x` and record what they read of it. Records are compared whole, stacks and label order, because
  # a head alone hides a duplicated parent.
  kind = R.fromAttrs {
    x = "k";
    k = "k";
  };
  member =
    i: direction:
    let
      m = mkMixin { name = "m${toString i}"; } (parent: {
        x = "m${toString i}";
        "own${toString i}" = i;
        "saw${toString i}" = R.select "x" parent;
        "depth${toString i}" = R.depth "x" parent;
      });
    in
    if direction == "beta" then beta m else m;
  members = builtins.genList (i: member i "smalltalk");
  inTurn = builtins.foldl' (r: m: applyMixin m r "service") kind;
  composedOver = ms: applyMixin (composeMixins ms) kind "service";
  sequences =
    n:
    if n == 0 then
      [ [ ] ]
    else
      lib.concatMap (s: [
        (s ++ [ "smalltalk" ])
        (s ++ [ "beta" ])
      ]) (sequences (n - 1));
  # Every direction sequence of the given lengths: how many ran, and those whose composition, shaped
  # by `shape` into a list of mixins, is not its members applied in turn.
  law =
    lengths: shape:
    let
      cases = lib.concatMap sequences lengths;
    in
    {
      cases = builtins.length cases;
      differing = builtins.filter (
        ds:
        let
          ms = lib.imap0 member ds;
        in
        composedOver (shape ms) != inTurn ms
      ) cases;
    };
  holds = cases: {
    inherit cases;
    differing = [ ];
  };
  at = builtins.elemAt;

  refused = v: !(builtins.tryEval (builtins.deepSeq v v)).success;

  serviceOnly =
    mkMixin
      {
        kinds = [ "service" ];
        name = "service-only";
      }
      (_: {
        svc = 1;
      });

  provider = mkMixin { provides = [ "port" ]; } (_: {
    port = 80;
  });
  undeclaredProvider = mkMixin { } (_: {
    port = 80;
  });
  falseDeclarer = mkMixin { provides = [ "port" ]; } (_: {
    other = 1;
  });
  reader = mkMixin { requires = [ "port" ]; } (parent: {
    url = "u${toString (R.select "port" parent)}";
  });

  # One kind of a schema carrying `mixins`, read as its `tags` collection and an instance's default.
  onSchema =
    mixins:
    let
      str =
        default:
        genMerge.mkOption {
          type = genMerge.types.str;
          inherit default;
        };
      user =
        (genMerge.evalModuleTree { } [
          {
            options.schema = genSchema.mkSchemaOption {
              collections.tags.default = [ ];
              baseModule = {
                cipher = str "base";
                tags = [ "base" ];
              };
              mixins = mixins str;
            };
          }
          { config.schema.user = { }; }
        ]).config.schema.user;
    in
    {
      inherit (user) tags;
      inherit ((genMerge.evalModuleTree { } [ user ]).config) cipher;
    };
  tagger =
    str:
    mkMixin { } (_: {
      other = str "tagger";
      tags = [ "mixin" ];
    });
  cipherUnder =
    str:
    beta (
      mkMixin { } (_: {
        cipher = str "beta-mixin";
      })
    );
in
{
  flake.tests.mixin-composition.test-compose-effective-requires = {
    expr =
      (composeMixins [
        a
        b
      ]).requires;
    expected = [ "port" ];
  };

  flake.tests.mixin-composition.test-compose-effective-provides = {
    expr =
      (composeMixins [
        a
        b
      ]).provides;
    expected = [
      "metrics_port"
      "metrics_url"
    ];
  };

  flake.tests.mixin-composition.test-compose-apply = {
    expr =
      let
        composed = composeMixins [
          a
          b
        ];
        base = R.fromAttrs { port = 8080; };
      in
      R.select "metrics_url" (applyMixin composed base "service");
    expected = "http://localhost:9080";
  };

  flake.tests.mixin-composition.test-compose-wrong-order-unsatisfied = {
    expr =
      let
        composed = composeMixins [
          b
          a
        ];
      in
      composed.requires;
    expected = [
      "metrics_port"
      "port"
    ];
  };

  flake.tests.mixin-composition.test-is-composed = {
    expr =
      (composeMixins [
        a
        b
      ]).__isComposed or false;
    expected = true;
  };

  flake.tests.mixin-composition.test-compose-single = {
    expr =
      let
        composed = composeMixins [ a ];
        base = R.fromAttrs { port = 3000; };
      in
      R.select "metrics_port" (applyMixin composed base "service");
    expected = 4000;
  };

  # Shadowing order: composeMixins [a b] = b ⋆ a (via foldl').
  # Later mixins in the list have HIGHER priority (run last in § Bracha 1990 formula).
  # Earlier mixins run first and PROVIDE base values.
  # This matches the requires/provides dependency flow: earlier provides, later consumes + overrides.
  flake.tests.mixin-composition.test-compose-shadowing-order = {
    expr =
      let
        first =
          mkMixin
            {
              provides = [ "status" ];
              name = "first";
            }
            (_: {
              status = "from-first";
            });
        second =
          mkMixin
            {
              provides = [ "status" ];
              name = "second";
            }
            (_: {
              status = "from-second";
            });
        composed = composeMixins [
          first
          second
        ];
        base = R.empty;
      in
      R.select "status" (applyMixin composed base "test");
    expected = "from-second"; # last listed mixin wins (has priority), first provides base
  };

  # Per-mixin direction: beta mixin is overridden by what came before
  flake.tests.mixin-composition.test-compose-mixed-direction = {
    expr =
      let
        provider =
          mkMixin
            {
              provides = [ "status" ];
              name = "provider";
            }
            (_: {
              status = "from-provider";
            });
        # Beta: this mixin's "status" should be overridden by provider's
        betaMixin = beta (
          mkMixin
            {
              provides = [ "status" ];
              name = "beta-mixin";
            }
            (_: {
              status = "from-beta";
            })
        );
        composed = composeMixins [
          provider
          betaMixin
        ];
        base = R.empty;
      in
      R.select "status" (applyMixin composed base "test");
    # provider is earlier (acc), betaMixin is beta so acc wins
    expected = "from-provider";
  };

  # Confirm: without beta, the later mixin would win
  flake.tests.mixin-composition.test-compose-without-beta-later-wins = {
    expr =
      let
        provider =
          mkMixin
            {
              provides = [ "status" ];
              name = "provider";
            }
            (_: {
              status = "from-provider";
            });
        overrider =
          mkMixin
            {
              provides = [ "status" ];
              name = "overrider";
            }
            (_: {
              status = "from-overrider";
            });
        composed = composeMixins [
          provider
          overrider
        ];
        base = R.empty;
      in
      R.select "status" (applyMixin composed base "test");
    expected = "from-overrider"; # Smalltalk: later wins
  };

  # THE LAW: applying a composition is applying its members in turn, for any directions, any
  # bracketing and any empty composition among them.
  flake.tests.mixin-composition.test-composition-is-its-members-in-turn = {
    expr = law [ 0 1 2 3 4 ] (ms: ms);
    expected = holds 31;
  };

  flake.tests.mixin-composition.test-composition-is-associative = {
    expr = {
      left = law [ 3 ] (ms: [
        (composeMixins [
          (at ms 0)
          (at ms 1)
        ])
        (at ms 2)
      ]);
      right = law [ 3 ] (ms: [
        (at ms 0)
        (composeMixins [
          (at ms 1)
          (at ms 2)
        ])
      ]);
      middle = law [ 4 ] (ms: [
        (at ms 0)
        (composeMixins [
          (at ms 1)
          (at ms 2)
        ])
        (at ms 3)
      ]);
      deep = law [ 4 ] (ms: [
        (composeMixins [
          (composeMixins [
            (at ms 0)
            (at ms 1)
          ])
          (at ms 2)
        ])
        (at ms 3)
      ]);
    };
    expected = {
      left = holds 8;
      right = holds 8;
      middle = holds 16;
      deep = holds 16;
    };
  };

  flake.tests.mixin-composition.test-empty-composition-is-neutral = {
    expr = {
      alone = composedOver [ (composeMixins [ ]) ] == kind;
      first = law [ 3 ] (ms: [ (composeMixins [ ]) ] ++ ms);
      last = law [ 3 ] (ms: ms ++ [ (composeMixins [ ]) ]);
      singletons = law [ 3 ] (map (m: composeMixins [ m ]));
    };
    expected = {
      alone = true;
      first = holds 8;
      last = holds 8;
      singletons = holds 8;
    };
  };

  # What a member SAW: the record the earlier members left, never the original. Handing every member
  # the original record gives `k` for the first and refuses the second.
  flake.tests.mixin-composition.test-a-member-reads-what-the-earlier-members-left = {
    expr = {
      overSmalltalk = R.select "saw1" (composedOver (members 2));
      overBeta = R.select "saw1" (composedOver [
        (member 0 "beta")
        (member 1 "smalltalk")
      ]);
      depths = map (l: R.select l (composedOver (members 3))) [
        "depth0"
        "depth1"
        "depth2"
      ];
      built = R.select "url" (composedOver [
        provider
        reader
      ]);
    };
    expected = {
      overSmalltalk = "m0";
      overBeta = "k";
      depths = [
        1
        2
        3
      ];
      built = "u80";
    };
  };

  # The refusal's text is in `../tests-error.nix`.
  flake.tests.mixin-composition.test-beta-of-a-composition-is-refused = {
    expr = {
      compositions = map (n: refused (beta (composeMixins (members n))).__isMixin) [
        0
        1
        2
      ];
      member = refused (beta (member 0 "smalltalk")).__isMixin;
    };
    expected = {
      compositions = [
        true
        true
        true
      ];
      member = false;
    };
  };

  flake.tests.mixin-composition.test-beta-members-of-a-composition-are-served = {
    expr =
      (composedOver [
        (member 0 "beta")
        (member 1 "beta")
      ]).__entries.x;
    expected = [
      "k"
      "m0"
      "m1"
    ];
  };

  flake.tests.mixin-composition.test-a-members-kinds-hold-in-a-composition = {
    expr =
      let
        on = kindName: m: refused (applyMixin m kind kindName);
        composed = composeMixins [ serviceOnly ];
        nested = composeMixins [ composed ];
      in
      {
        user = map (on "user") [
          serviceOnly
          composed
          nested
        ];
        service = map (on "service") [
          serviceOnly
          composed
          nested
        ];
      };
    expected = {
      user = [
        true
        true
        true
      ];
      service = [
        false
        false
        false
      ];
    };
  };

  flake.tests.mixin-composition.test-composed-kinds-are-those-every-limited-member-accepts = {
    expr =
      let
        limited = kinds: mkMixin { inherit kinds; } (_: { });
        free = mkMixin { } (_: { });
      in
      map (ms: (composeMixins ms).kinds) [
        [ ]
        [ free ]
        [
          (limited [
            "service"
            "gateway"
          ])
          free
          (limited [
            "gateway"
            "host"
          ])
        ]
      ];
    expected = [
      null
      null
      [ "gateway" ]
    ];
  };

  # `requires` is held against the record where the member is applied, not against declarations.
  flake.tests.mixin-composition.test-a-members-requires-read-the-record = {
    expr = builtins.mapAttrs (_: first: {
      composed = refused (composedOver [
        first
        reader
      ]);
      inTurn = refused (inTurn [
        first
        reader
      ]);
    }) { inherit provider undeclaredProvider falseDeclarer; };
    expected = {
      provider = {
        composed = false;
        inTurn = false;
      };
      undeclaredProvider = {
        composed = false;
        inTurn = false;
      };
      falseDeclarer = {
        composed = true;
        inTurn = true;
      };
    };
  };

  flake.tests.mixin-composition.test-a-schema-reads-a-composition-as-its-members = {
    expr = {
      composed = onSchema (str: [
        (composeMixins [
          (tagger str)
          (cipherUnder str)
        ])
      ]);
      listed = onSchema (str: [
        (tagger str)
        (cipherUnder str)
      ]);
    };
    expected = {
      composed = {
        cipher = "base";
        tags = [
          "mixin"
          "base"
        ];
      };
      listed = {
        cipher = "base";
        tags = [
          "mixin"
          "base"
        ];
      };
    };
  };
}
