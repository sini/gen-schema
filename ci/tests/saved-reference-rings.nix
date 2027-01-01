# A saved reference that is looked up while the members of its registry are being checked, and who may answer for a
# registry that is not the one that made its members. Each program is written three ways: the reference as a key, as the
# member itself, and saved. The first two are pinned to what gen-schema ceed63cb answers, before references could be
# saved. `REFUSED' is a refusal that `tryEval' catches. What recurses is in `ci/tests-error.nix'.
{
  lib,
  genSchema,
  genMerge,
  ...
}:
let
  inherit (genSchema)
    evalSchema
    mkInstanceRegistry
    declarationOf
    refined
    ;
  inherit (genMerge) mkOption evalModuleTree;
  t = genMerge.types;
  n = lib.types;
  yes = {
    check = _: true;
    message = "yes";
  };
  attempt =
    v:
    let
      r = builtins.tryEval (builtins.deepSeq v v);
    in
    if r.success then r.value else "REFUSED";
  engines = {
    gen = modules: evalModuleTree { } modules;
    nixpkgs = modules: lib.evalModules { inherit modules; };
  };
  # the reference to the member `name' of `members', which stands at `key'
  refer =
    form: kind: members: key: name:
    {
      inherit key;
      value = members.${key};
      saved = {
        __reference = 1;
        inherit kind;
        fields = { inherit name; };
      };
    }
    .${form};
  # what a reader meets, down any container: a member's name, or what stands in its place
  show =
    v:
    if builtins.isString v then
      "key ${v}"
    else if builtins.isList v then
      map show v
    else if v == null then
      null
    else if v ? id_hash then
      v.name
    else if v ? __reference then
      "RECORD"
    else
      builtins.mapAttrs (_: show) v;
  note = mkOption {
    type = t.str;
    default = "-";
    identity = false;
  };

  # where a strict check stands: on the field's type, in the registry's `refinements', or nowhere
  field =
    where: kind:
    mkOption {
      type =
        let
          bare = t.nullOr (declarationOf kind);
        in
        if where == "type" then
          refined bare yes
        else if where == "lazy" then
          refined bare (yes // { lazy = true; })
        else
          bare;
      default = null;
    };
  strictly = where: if where == "argument" then { refinements.x = [ yes ]; } else { };

  # one registry whose field `x', of type `type', refers to its own members
  own =
    {
      engine ? "gen",
      deferred ? false,
      type ? t.nullOr (declarationOf "host"),
      default ? null,
      host ? { },
      options ? { },
      second ? { },
    }:
    form: members:
    (engines.${engine} [
      (
        { config, ... }:
        {
          options.r =
            mkInstanceRegistry
              (
                {
                  refs.x =
                    if deferred then
                      {
                        instances = config.r;
                        deferred = true;
                      }
                    else
                      config.r;
                }
                // options
              )
              (evalSchema { } [
                {
                  config.schema.host.options = {
                    x = mkOption { inherit type default; };
                    tag = note;
                  };
                }
                { config.schema.host = host; }
              ]).host;
          config.r = members (key: refer form "host" config.r key key);
        }
      )
      second
    ]).config.r;
  at = where: {
    inherit (field where "host") type;
    options = strictly where;
  };
  chain = to: {
    a.x = to "b";
    b.x = to "c";
    c = { };
  };

  # `n' registries, each bound to the next and the last to the first; the last member refers to `b', which refers to nothing
  round =
    engine: where: size: form:
    let
      name = i: "k${toString i}";
      next = i: name (if i + 1 == size then 0 else i + 1);
      each = f: builtins.listToAttrs (builtins.genList (i: lib.nameValuePair (name i) (f i)) size);
      kinds = evalSchema { } [
        {
          config.schema = each (i: {
            options.x = field where (next i);
          });
        }
      ];
    in
    (engines.${engine} [
      (
        { config, ... }:
        {
          options = each (
            i: mkInstanceRegistry ({ refs.x = config.${next i}; } // strictly where) kinds.${name i}
          );
          config = each (i: {
            a.x =
              let
                to = if i + 1 == size then "b" else "a";
              in
              refer form (next i) config.${next i} to to;
            b = { };
          });
        }
      )
    ]).config.k0.a;

  # A registry of hosts, with a strict check or without, and a second registry that binds it.
  pair = evalSchema { } [
    {
      config.schema = {
        host.options.tag = note;
        user.options.x = mkOption { type = declarationOf "host"; };
      };
    }
  ];
  hosts =
    engine: strict: options: members:
    (engines.${engine} [
      {
        options.r = mkInstanceRegistry (
          (if strict then { refinements.tag = [ yes ]; } else { }) // options
        ) pair.host;
        config.r = members;
      }
    ]).config.r;
  loaded =
    engine: form: members: key: name:
    attempt
      (engines.${engine} [
        {
          options.u = mkInstanceRegistry { refs.x = members; } pair.user;
          config.u.m.x = refer form "host" members key name;
        }
      ]).config.u.m.x.tag;

  everyWay = answer: {
    key = answer;
    value = answer;
    saved = answer;
  };
  cell = of: expected: {
    expr = builtins.mapAttrs (form: _: of form) expected;
    inherit expected;
  };
  named = prefix: lib.mapAttrs' (name: lib.nameValuePair "test-${prefix}-${name}");

  # DIRECT: no cycle in the data, and the check of one member asks for another
  direct = lib.concatMapAttrs (
    engine: _:
    lib.concatMapAttrs
      (where: _: {
        "${engine}-one-registry-${where}" = cell (
          form: show (own (at where // { inherit engine; }) form chain).a.x
        ) (everyWay "b");
        "${engine}-one-registry-two-hops-${where}" = cell (
          form: show (own (at where // { inherit engine; }) form chain).a.x.x
        ) (everyWay "c");
        "${engine}-two-registries-${where}" = cell (form: show (round engine where 2 form).x) (
          everyWay "a"
        );
        "${engine}-two-registries-two-hops-${where}" = cell (form: show (round engine where 2 form).x.x) (
          everyWay "b"
        );
        "${engine}-three-registries-${where}" = cell (form: show (round engine where 3 form).x) (
          everyWay "a"
        );
        "${engine}-three-registries-three-hops-${where}" = cell (
          form: show (round engine where 3 form).x.x.x
        ) (everyWay "b");
      })
      {
        type = null;
        argument = null;
        nowhere = null;
      }
  ) engines;

  # DEFERRED: every hop is the member, for the registry's own step and for a module inside an instance
  inside = read: {
    extraModules = [
      (
        { config, ... }:
        {
          options.chosen = mkOption {
            type = t.str;
            identity = false;
            default = read config;
          };
        }
      )
    ];
  };
  said = v: if builtins.isString (show v) then show v else builtins.toJSON (show v);
  chosen = inside (config: said config.x);
  hop = v: if v == null || builtins.isString v then said v else said v.x;
  ref = declarationOf "host";
  one = t.nullOr ref;
  deferred = args: own ({ deferred = true; } // args);
  ring = to: {
    a.x = to "b";
    b.x = to "a";
  };
  lists = to: {
    a.x = [
      (to "b")
      (to "c")
    ];
    b.x = [ (to "c") ];
    c = { };
  };
  sets = to: {
    a.x = {
      p = to "b";
      q = to "c";
    };
    b.x.p = to "c";
    c = { };
  };
  # a key is left as it is written past the first hop, as on ceed63cb
  hops = value: key: {
    inherit key value;
    saved = value;
  };
  # by value ceed63cb recurses: the saved reference is served as the key is
  keyed = answer: {
    key = answer;
    saved = answer;
  };
  asked = type: refined type yes;
  inList = {
    type = t.listOf ref;
    default = [ ];
  };
  inSet = type: {
    inherit type;
    default = { };
  };
  deferredCells = lib.concatMapAttrs (
    engine: _:
    let
      d = args: deferred ({ inherit engine; } // args);
    in
    lib.mapAttrs' (name: lib.nameValuePair "${engine}-${name}") {
      one-hop = cell (form: show (d { } form chain).a.x) (everyWay "b");
      two-hops = cell (form: show (d { } form chain).a.x.x) (hops "c" "key c");
      three-hops = cell (form: show (d { } form chain).a.x.x.x) {
        value = null;
        saved = null;
      };
      three-hops-refined = cell (form: show (d { type = asked one; } form chain).a.x.x.x) {
        value = null;
        saved = null;
      };
      two-hops-refined = cell (form: show (d { type = asked one; } form chain).a.x.x) (hops "c" "key c");
      two-hops-checked = cell (form: show (d { type = n.addCheck one (_: true); } form chain).a.x.x) (
        hops "c" "key c"
      );
      a-cycle = cell (form: show (d { } form ring).a.x.x) (hops "a" "key a");
      a-cycle-three-hops = cell (form: show (d { } form ring).a.x.x.x) {
        value = "b";
        saved = "b";
      };
      itself =
        cell
          (
            form:
            show
              (d { } form (to: {
                a.x = to "a";
              })).a.x.x.x
          )
          {
            value = "a";
            saved = "a";
          };
      forced = cell (
        form: show (d { } form (to: chain to // { a.x = genMerge.mkForce (to "b"); })).a.x.x
      ) (hops "c" "key c");
      a-list = cell (form: show (d inList form lists).a.x) (everyWay [
        "b"
        "c"
      ]);
      a-list-two-hops = cell (form: show (builtins.head (d inList form lists).a.x).x) (
        hops [ "c" ] [ "key c" ]
      );
      a-refined-list-two-hops = cell (
        form: show (builtins.head (d (inList // { type = asked (t.listOf ref); }) form lists).a.x).x
      ) (hops [ "c" ] [ "key c" ]);
      a-disabled-part = cell (
        form:
        show
          (builtins.head
            (d inList form (
              to:
              lists to
              // {
                a.x = genMerge.mkMerge [
                  [ (to "b") ]
                  (genMerge.mkIf false [ (to "a") ])
                ];
              }
            )).a.x
          ).x
      ) (hops [ "c" ] [ "key c" ]);
      a-lazy-set-two-hops = cell (form: show (d (inSet (t.lazyAttrsOf ref)) form sets).a.x.p.x) (
        hops { p = "c"; } { p = "key c"; }
      );
      a-set-two-hops = cell (form: show (d (inSet (t.attrsOf ref)) form sets).a.x.p.x) (
        hops { p = "c"; } { p = "key c"; }
      );
      a-checked-set-two-hops = cell (
        form: show (d (inSet (n.addCheck (t.lazyAttrsOf ref) (_: true))) form sets).a.x.p.x
      ) (hops { p = "c"; } { p = "key c"; });

      # who demands the field while the registry is built
      by-the-type = cell (form: show (d { type = asked one; } form chain).a.x) (everyWay "b");
      by-the-argument = cell (
        form:
        show
          (d { options.refinements.x = [ (yes // { check = v: (v.name or "") != "z"; }) ]; } form chain).a.x
      ) (everyWay "b");
      by-the-type-in-a-cycle = cell (form: show (d { type = asked one; } form ring).a.x) (keyed "b");
      by-a-validator = cell (
        form:
        show
          (d {
            host.validators = [
              {
                name = "v";
                pred = { x, ... }: x == null || x.name != "z";
                message = "v";
              }
            ];
          } form chain).a.x
      ) (keyed "b");
      by-derive = cell (
        form:
        show (d { options.derive = is: if is.a.x.name == "z" then { a.x = "c"; } else { }; } form chain).a.x
      ) (keyed "b");
      refused = cell (
        form:
        attempt (
          show
            (d {
              type = refined one {
                check = v: v == null || (v.name or v) != "b";
                message = "no";
              };
            } form chain).a.x
        )
      ) (everyWay "REFUSED");

      # a module inside an instance
      inside = cell (form: (d { options = chosen; } form chain).a.chosen) (hops "b" "key b");
      inside-two-hops = cell (form: (d { options = inside (c: hop c.x); } form chain).a.chosen) (
        hops "c" "key b"
      );
      inside-a-cycle = cell (form: (d { options = chosen; } form ring).a.chosen) (hops "b" "key b");
      inside-itself = cell (
        form:
        (d { options = chosen; } form (to: {
          a.x = to "a";
        })).a.chosen
      ) (hops "a" "key a");
      inside-refined = cell (
        form:
        (d {
          type = asked one;
          options = chosen;
        } form chain).a.chosen
      ) (hops "b" "key b");
      inside-a-list = cell (form: (d (inList // { options = chosen; }) form lists).a.chosen) (
        hops ''["b","c"]'' ''["key b","key c"]''
      );
      inside-a-refined-list = cell (
        form:
        (d (
          inList
          // {
            type = asked (t.listOf ref);
            options = chosen;
          }
        ) form lists).a.chosen
      ) (hops ''["b","c"]'' ''["key b","key c"]'');
      inside-a-set = cell (
        form: (d (inSet (t.lazyAttrsOf ref) // { options = chosen; }) form sets).a.chosen
      ) (hops ''{"p":"b","q":"c"}'' ''{"p":"key b","q":"key c"}'');
      inside-what-derive-adds = cell (
        form:
        (d {
          options = inside (c: if c.x == null || builtins.isString c.x then said c.x else c.x.tag) // {
            derive = _: { b.tag = "derived"; };
          };
        } form chain).a.chosen
      ) (hops "derived" "key b");
      # the option itself is under a strict check, so building a member reads the field from inside
      inside-under-a-check = cell (
        form:
        (d {
          options = chosen // {
            refinements.chosen = [ yes ];
          };
        } form chain).a.chosen
      ) (hops "b" "key b");
      the-field-beside-that-check = cell (
        form:
        show
          (d {
            options = chosen // {
              refinements.chosen = [ yes ];
            };
          } form chain).a.x
      ) (everyWay "b");

      # the instances show no option of the binding's
      keys = cell (form: builtins.attrNames (d { type = asked one; } form chain).a) (everyWay [
        "_identity"
        "_identityKeys"
        "id_hash"
        "name"
        "tag"
        "x"
      ]);
      inside-keys = cell (
        form:
        (d { options = inside (c: toString (builtins.attrNames (removeAttrs c [ "chosen" ]))); } form chain)
        .a.chosen
      ) (everyWay "_identity _identityKeys _module id_hash name tag x");
      # nor to the kind's own modules, which may use any name for theirs
      inside-options =
        cell
          (
            form:
            let
              inherit
                (d {
                  host =
                    { options, ... }:
                    {
                      options = {
                        many = mkOption {
                          type = t.int;
                          identity = false;
                          default = builtins.length (builtins.attrNames options);
                        };
                        _settled = mkOption {
                          type = t.str;
                          identity = false;
                          default = "mine";
                        };
                      };
                    };
                } form chain)
                a
                ;
            in
            [
              a._settled
              a.many
            ]
          )
          (everyWay [
            "mine"
            9
          ]);
      # the whole record, read inside, shows what the binding keeps there; its documented part is as ever
      inside-the-identity-record = {
        expr =
          let
            read = f: (d { options = inside f; } "key" chain).a.chosen;
          in
          [
            (read (c: toString (builtins.attrNames c._identity)))
            (read (c: builtins.toJSON c._identity.keys))
          ];
        expected = [
          "__place keys settled"
          "[]"
        ];
      };
      outside-the-identity-record =
        cell (form: builtins.attrNames (d { } form chain).a._identity)
          (everyWay [
            "__place"
            "keys"
          ]);
    }
  ) engines;

  # An `apply' that another declaration of a deferred field states. The binding adds none, and refuses a saved reference.
  toC = v: if v == null then null else "c";
  applyCells =
    lib.concatMapAttrs
      (
        where: type:
        let
          kind =
            form: read:
            attempt (
              read (
                (evalModuleTree { } [
                  (
                    { config, ... }:
                    {
                      options.r =
                        mkInstanceRegistry
                          (
                            chosen
                            // {
                              refs.x = {
                                instances = config.r;
                                deferred = true;
                              };
                            }
                          )
                          (evalSchema { } [
                            {
                              config.schema.host.options.x = mkOption {
                                inherit type;
                                default = null;
                                apply = toC;
                              };
                            }
                          ]).host;
                      config.r = chain (key: refer form "host" config.r key key);
                    }
                  )
                ]).config.r
              )
            );
          extra =
            form: read:
            attempt (
              read (
                deferred {
                  inherit type;
                  options.extraModules = [
                    (_: { options.x = mkOption { apply = toC; }; })
                  ];
                } form chain
              )
            );
          refusedSaved = answer: everyWay answer // { saved = "REFUSED"; };
        in
        {
          "of-the-kind-${where}" = cell (form: kind form (r: show r.a.x)) (refusedSaved "c");
          "of-the-kind-inside-${where}" = cell (form: kind form (r: r.a.chosen)) (refusedSaved "key c");
          "of-extra-modules-${where}" = cell (form: extra form (r: show r.a.x)) (refusedSaved "c");
        }
      )
      {
        plain = one;
        refined = asked one;
      };

  # ONE IDENTITY, TWO MEMBERS, and a member whose key is not its name
  lookup =
    lib.concatMapAttrs
      (
        strictness: strict:
        let
          go =
            options: members: key: name: change: form:
            loaded "gen" form (change (hosts "gen" strict options members)) key name;
          id = r: r;
          two = {
            a.tag = "A";
            b.tag = "B";
          };
          refusedSaved = answer: everyWay answer // { saved = "REFUSED"; };
        in
        lib.mapAttrs' (name: lib.nameValuePair "${name}-${strictness}") {
          twice = cell (go { } (
            two
            // {
              z = {
                name = "a";
                tag = "Z";
              };
            }
          ) "a" "a" id) (refusedSaved "A");
          missing = cell (go { } two "a" "zz" id) (refusedSaved "A");
          renamed = cell (go { } (
            two
            // {
              k = {
                name = "n";
                tag = "K";
              };
            }
          ) "k" "n" id) (everyWay "K");
          swapped = cell (go { } {
            a = {
              name = "b";
              tag = "at a";
            };
            b = {
              name = "a";
              tag = "at b";
            };
          } "b" "a" id) (everyWay "at b");
          derive-renames = cell (go { derive = _: { b.name = "west"; }; } two "b" "west" id) (everyWay "B");
          derive-renames-away = cell (go { derive = _: { b.name = "west"; }; } two "a" "b" id) (
            refusedSaved "A"
          );
          derive-makes-a-second = cell (go { derive = _: { b.name = "a"; }; } two "a" "a" id) (
            refusedSaved "A"
          );
          a-neighbour-with-a-broken-field = cell (go { } (two // { z.tag = throw "UNREAD"; }) "a" "a" id) (
            everyWay "A"
          );
          a-neighbour-without-a-readable-name = cell (go { } (two // { z.name = throw "NAME"; }) "a" "a" id) (
            refusedSaved "A"
          );
          # a union, an exchange and a rebuild keep every answer that the entries give
          exchanged = cell (go { } two "b" "a" (r: {
            a = r.b;
            b = r.a;
          })) (everyWay "A");
          rebuilt = cell (go { } two "a" "a" (builtins.mapAttrs (_: m: m // { tag = "M"; }))) (everyWay "M");
          without-the-second = cell (go { } (
            two
            // {
              z = {
                name = "a";
                tag = "Z";
              };
            }
          ) "a" "a" (r: removeAttrs r [ "z" ])) (everyWay "A");
        }
      )
      {
        strict = true;
        unchecked = false;
      };
  checked = {
    a-neighbour-that-fails-its-check = cell (
      form:
      loaded "gen" form (hosts "gen" false
        {
          refinements.tag = [ (yes // { check = v: v != "B"; }) ];
        }
        {
          a.tag = "A";
          b.tag = "B";
        }
      ) "a" "a"
    ) (everyWay "A");
    a-member-that-fails-its-check = cell (
      form:
      loaded "gen" form (hosts "gen" false
        {
          refinements.tag = [ (yes // { check = v: v != "B"; }) ];
        }
        {
          a.tag = "A";
          b.tag = "B";
        }
      ) "b" "b"
    ) (everyWay "REFUSED");
    twice-in-a-ring = cell (
      form:
      attempt (
        show
          (own (at "type") form (to: {
            a.x = to "b";
            b = { };
            z.name = "b";
          })).a.x
      )
    ) (everyWay "b" // { saved = "REFUSED"; });
  };
  # An entry stands at the saved name, and another member is meant: its registry says which, in a ring too. By value
  # ceed63cb recurses here.
  inARing = {
    swapped = cell (
      form:
      show
        (own (at "type") form (_: {
          a.name = "b";
          b.name = "a";
          c.x = refer form "host" null "b" "a";
        })).c.x
    ) { saved = "a"; };
  };
  # the way out of the ring for a key that is not the name: the check is `lazy'
  wayOut = {
    renamed =
      cell
        (
          form:
          show
            (own (at "lazy") form (_: {
              a.x = if form == "saved" then refer form "host" null "k" "n" else "k";
              k.name = "n";
            })).a.x
        )
        {
          key = "n";
          saved = "n";
        };
    swapped =
      cell
        (
          form:
          show
            (own (at "lazy") form (_: {
              a = {
                name = "b";
                x = if form == "saved" then refer form "host" null "b" "a" else "b";
              };
              b.name = "a";
            })).a.x
        )
        {
          key = "a";
          saved = "a";
        };
  };

  # The first entry read is the one at the saved name. It never answers for a second one, whatever the order of the keys.
  orders =
    lib.concatMapAttrs
      (
        strictness: strict:
        builtins.listToAttrs (
          map
            (
              keys:
              lib.nameValuePair "${lib.concatStringsSep "-" keys}-${strictness}" {
                expr = loaded "gen" "saved" (hosts "gen" strict { } (
                  lib.genAttrs keys (key: {
                    name = "n";
                    tag = key;
                  })
                  // {
                    other = { };
                  }
                )) "n" "n";
                expected = if builtins.length keys == 1 then builtins.head keys else "REFUSED";
              }
            )
            [
              [ "a" ]
              [ "n" ]
              [ "z" ]
              [
                "a"
                "n"
              ]
              [
                "n"
                "z"
              ]
              [
                "a"
                "z"
              ]
              [
                "a"
                "n"
                "z"
              ]
            ]
        )
      )
      {
        strict = true;
        unchecked = false;
      };

  # A BOUND REGISTRY THAT IS NOT THE ONE THAT MADE ITS MEMBERS. Each `changed' one holds a second member named `a'.
  bound = lib.concatMapAttrs (
    engine: _:
    let
      made = hosts engine true { };
      A = made {
        a.tag = "A";
        b.tag = "B";
      };
      Z = made {
        z = {
          name = "a";
          tag = "Z";
        };
      };
      O = made {
        a = {
          name = "q";
          tag = "Q";
        };
        b = {
          name = "a";
          tag = "O";
        };
      };
      # the other registry needs no check for the gap below
      unchecked = hosts engine false { } {
        a = { };
        b = {
          name = "a";
          tag = "U";
        };
      };
      edited = A.b // {
        name = "a";
      };
      through =
        type: v:
        (engines.${engine} [
          {
            options.o = mkOption { inherit type; };
            config.o = v;
          }
        ]).config.o;
      same = {
        as-made = A;
        mapped = builtins.mapAttrs (_: m: m) A;
        through-raw = through t.raw A;
        through-attrs-of-raw = through (t.attrsOf t.raw) A;
        through-nixpkgs = through n.raw A;
        with-one-removed = removeAttrs A [ "b" ];
      };
      changed = {
        union = A // Z;
        union-mapped = builtins.mapAttrs (_: m: m) (A // Z);
        union-through-raw = through t.raw (A // Z);
        # the way the README gives to write an exchange, too
        exchange-rebuilt = builtins.mapAttrs (_: m: m) (A // removeAttrs O [ "a" ]);
        union-through-nixpkgs = through (n.lazyAttrsOf n.raw) (A // Z);
        written = A // {
          b = edited;
        };
        written-by-list = A // builtins.listToAttrs [ (lib.nameValuePair "b" edited) ];
        written-by-genattrs = A // lib.genAttrs [ "b" ] (_: edited);
        written-through-raw = through t.raw (A // { b = edited; });
        written-through-attrs-of-raw = through (t.attrsOf t.raw) (A // { b = edited; });
        one-changed-in-a-map = builtins.mapAttrs (k: m: if k == "b" then edited else m) A;
        added = A // {
          z = edited;
        };
        taken-from-another = A // {
          inherit (O) b;
        };
        removed-and-put-back = removeAttrs A [ "b" ] // {
          b = edited;
        };
      };
      # KNOWN GAP den-hoag-cross-maker-same-key-ambiguity-qb4xg, a fault and no contract: entries exchanged between two
      # registries, each as its registry made it, under the same keys. Nothing yet tells them apart without opening
      # one, so the second member is missed. These cells hold today's answer. When the gap closes, a saved reference is
      # refused here, and they belong with `changed'.
      exchanged =
        lib.mapAttrs' (name: lib.nameValuePair "known-gap-cross-maker-same-key-ambiguity-qb4xg-${name}")
          {
            by-union = A // removeAttrs O [ "a" ];
            by-union-with-an-unchecked-one = A // removeAttrs unchecked [ "a" ];
            by-intersection = A // builtins.intersectAttrs { b = null; } O;
            removed-and-put-back = removeAttrs A [ "b" ] // removeAttrs O [ "a" ];
          };
      cellsOf =
        saved:
        lib.mapAttrs' (
          name: members:
          lib.nameValuePair "${engine}-${name}" (
            cell (form: loaded engine form members "a" "a") (everyWay "A" // { inherit saved; })
          )
        );
    in
    cellsOf "A" same
    // cellsOf "REFUSED" changed
    // cellsOf "A" exchanged
    # The answer names a key of the registry that gave it, and an entry of another may stand there in the bound one: what
    # is served holds the saved identity, or nothing is. `mine' answers `b' for a saved `a'.
    // (
      let
        mine = {
          a = {
            name = "z";
            tag = "Aa";
          };
          b = {
            name = "a";
            tag = "Ab";
          };
        };
        others = {
          a = { };
          b = {
            name = "q";
            tag = "Ob";
          };
        };
        found = members: loaded engine "saved" members "a" "a";
        row =
          strict: extra: extraOther:
          found (
            made (mine // extra) // removeAttrs (hosts engine strict { } (others // extraOther)) [ "a" ]
          );
        is = expected: expr: { inherit expr expected; };
      in
      {
        "${engine}-another-member-at-the-key" = is "REFUSED" (row false { } { });
        "${engine}-another-member-at-the-key-of-a-strict-one" = is "REFUSED" (row true { } { });
        "${engine}-another-member-at-the-key-and-the-right-one-elsewhere" = is "Oc" (
          row false { c.tag = "Ac"; } {
            c = {
              name = "a";
              tag = "Oc";
            };
          }
        );
        # the registry that is asked knows nobody of that name, and the entry exchanged into it is the member
        "${engine}-the-member-came-with-the-exchange" = is "Ob" (
          found (
            made {
              inherit (mine) a;
              b.tag = "Ab";
            }
            // removeAttrs (hosts engine false { } {
              a = { };
              b = {
                name = "a";
                tag = "Ob";
              };
            }) [ "a" ]
          )
        );
        # KNOWN GAP qb4xg, loud: it counts a second member that the exchange took out
        "${engine}-known-gap-cross-maker-same-key-ambiguity-qb4xg-a-second-that-is-gone" = is "REFUSED" (
          found (
            made {
              a.tag = "A";
              b.name = "a";
            }
            // removeAttrs (hosts engine false { } others) [ "a" ]
          )
        );
      }
    )
  ) engines;

  # A LOADED MEMBER IS NOT LOOKED UP AGAIN, in a set that one or several definitions fill, under a property or not. These
  # hosts have no string `name', so a second lookup, as for a member given by value, is refused.
  onlyOnce =
    let
      kinds = evalSchema { } [
        {
          config.schema = {
            host = {
              options.addr = mkOption { type = t.str; };
              config._identity.keys = [ "addr" ];
            };
            user.options.x = mkOption { type = refined (t.lazyAttrsOf (declarationOf "host")) yes; };
          };
        }
      ];
      members =
        (evalModuleTree { } [
          {
            options.r = mkInstanceRegistry {
              nameOption = "caller";
              extraModules = [
                {
                  options.name = mkOption {
                    type = t.nullOr t.str;
                    default = null;
                  };
                }
              ];
            } kinds.host;
            config.r = {
              a.addr = "1";
              b.addr = "2";
            };
          }
        ]).config.r;
      to = addr: {
        __reference = 1;
        kind = "host";
        fields = { inherit addr; };
      };
      filled = definitions: {
        expr = attempt (
          builtins.mapAttrs (_: h: h.addr)
            (evalModuleTree { } (
              [ { options.u = mkInstanceRegistry { refs.x = members; } kinds.user; } ]
              ++ map (x: { config.u.m.x = x; }) definitions
            )).config.u.m.x
        );
        expected = {
          p = "1";
          q = "2";
        };
      };
    in
    {
      one-definition = filled [
        {
          p = to "1";
          q = to "2";
        }
      ];
      two-definitions = filled [
        { p = to "1"; }
        { q = to "2"; }
      ];
      under-a-property = filled [
        {
          p = genMerge.mkForce (to "1");
          q = to "2";
        }
      ];
    };

  # WHAT `_identity' PROMISES: `keys', merged over modules, a closed record, and `_identityKeys' where it is empty,
  # read outside and by the kind's own modules, in a direct and in a deferred registry.
  promised =
    lib.concatMapAttrs
      (
        name: isDeferred:
        let
          registry =
            extra: members:
            own {
              deferred = isDeferred;
              type = asked one;
              host = {
                imports = [
                  (
                    { config, ... }:
                    {
                      options = {
                        addr = mkOption {
                          type = t.str;
                          default = "1";
                        };
                        seen = mkOption {
                          type = t.listOf t.str;
                          default = config._identity.keys;
                        };
                        fallback = mkOption {
                          type = t.listOf t.str;
                          default = config._identityKeys;
                        };
                        hash = mkOption {
                          type = t.str;
                          identity = false;
                          default = config.id_hash;
                        };
                      };
                    }
                  )
                  extra
                ];
              };
            } "key" members;
          read = m: [
            m._identity.keys
            m.seen
            m._identityKeys
            m.fallback
            (m.hash == m.id_hash)
          ];
          members = to: {
            a = { };
            b.x = to "a";
          };
          declared = [
            "addr"
            "name"
          ];
          # as they were stated, over two modules
          pinned = [
            "name"
            "addr"
          ];
        in
        {
          "${name}-default" = {
            expr = map read (builtins.attrValues (registry { } members));
            expected = builtins.genList (_: [
              [ ]
              [ ]
              declared
              declared
              true
            ]) 2;
          };
          "${name}-pinned" = {
            expr =
              read
                (registry { config._identity.keys = [ "name" ]; } (to: {
                  a = { };
                  b = {
                    x = to "a";
                    _identity.keys = [
                      "name"
                      "addr"
                    ];
                  };
                })).b;
            expected = [
              pinned
              pinned
              declared
              declared
              true
            ];
          };
          "${name}-closed" = {
            expr =
              attempt
                (registry { } (_: {
                  a._identity.other = [ "x" ];
                })).a._identity.keys;
            expected = "REFUSED";
          };
          "${name}-an-instance-as-a-definition" = {
            expr =
              let
                finished = (registry { } members).a;
              in
              (registry { } (_: {
                a = removeAttrs finished [
                  "id_hash"
                  "_identityKeys"
                  "x"
                ];
              })).a.id_hash == finished.id_hash;
            expected = true;
          };
        }
      )
      {
        direct = false;
        deferred = true;
      };

  # WHAT AN INSTANCE SHOWS. Under a strict check it carries what its registry says of its members' identities, one value
  # for the registry. Printing, forcing or comparing a member whole asks nothing of it, so no sibling is read. Without a
  # strict check the member still shows its own declaration place.
  shown =
    let
      plain = hosts "gen" false { };
      strict = hosts "gen" true { };
      few = {
        a = { };
        b = { };
      };
      more = few // {
        c = { };
      };
      # a sibling whose name aborts, and one whose name is computed from the print of the member itself
      abrupt = strict {
        a = { };
        z.name = { }.missing;
      };
      knot = strict {
        a = { };
        z.name = builtins.toJSON knot.a;
      };
      # what `derive' may do with the members it is given, before it answers
      deriving =
        ask:
        (hosts "gen" true { derive = is: if ask is then { a.tag = "yes"; } else { a.tag = "no"; }; } few)
        .a.tag;
      row = expr: expected: { inherit expr expected; };
    in
    {
      unchecked-prints-its-place = row (builtins.toJSON (plain more).a._identity) ''{"__place":["r","a","_identity"],"keys":[]}'';
      unchecked-compares-as-before = row ((plain few).a == (plain more).a) true;
      checked-lists-one-more = row (builtins.attrNames (strict few).a._identity) [
        "__among"
        "__place"
        "keys"
      ];
      checked-prints-an-empty-text-for-it = row (builtins.toJSON (strict few).a._identity) ''{"__among":"","__place":["r","a","_identity"],"keys":[]}'';
      checked-keys-open-no-sibling =
        row
          [
            abrupt.a._identity.keys
            abrupt.a._identityKeys
            abrupt.a.name
            (abrupt.a.id_hash == (strict few).a.id_hash)
          ]
          [
            [ ]
            [ "name" ]
            "a"
            true
          ];
      checked-whole-reads-no-sibling =
        row
          [
            (builtins.fromJSON (builtins.toJSON abrupt.a)).name
            (builtins.deepSeq abrupt.a "deep")
            (builtins.isString (builtins.toXML abrupt.a))
            (builtins.isString (lib.generators.toPretty { } abrupt.a))
            (abrupt.a == abrupt.a)
            (abrupt.a == abrupt.b or null)
          ]
          [ "a" "deep" true true true false ];
      a-name-computed-from-that-print = row (builtins.fromJSON (builtins.toJSON knot.a)).name "a";
      derive-prints = row (deriving (is: builtins.stringLength (builtins.toJSON is.a) > 3)) "yes";
      derive-forces = row (deriving (is: builtins.deepSeq is.a true)) "yes";
      derive-compares = row (deriving (is: is.a == is.b)) "no";
      derive-searches = row (deriving (
        is:
        builtins.elem is.a [
          is.b
          is.a
        ]
      )) "yes";
      # LISTED: members of two registries under a strict check do not compare equal; the id is what compares
      checked-compares-by-id-across-registries =
        row
          [
            ((strict few).a == (strict few).a)
            ((strict few).a.id_hash == (strict more).a.id_hash)
          ]
          [ false true ];
      # what a kind's own module sees of its record in a deferred registry prints too
      inside-prints =
        row (deferred { options = inside (c: builtins.toJSON c._identity); } "key" chain).a.chosen
          ''{"__place":["r","a","_identity"],"keys":[],"settled":""}'';
      inside-forces =
        row (deferred { options = inside (c: builtins.deepSeq c._identity "deep"); } "key" chain).a.chosen
          "deep";
    };

  # ONE MEMBER IN EVERY FORM that somebody can hold: finished, through a reference, through a list, read from inside, and
  # as `derive' or `deriveEither' was given it. In one registry they are all equal, as on ceed63cb.
  equal =
    let
      anything = mkOption {
        type = t.raw;
        default = null;
        identity = false;
      };
      # `a' refers to `b', twice, and `derive' hands `b' on
      registry =
        engine: who: strict: way: form:
        (engines.${engine} [
          (
            { config, ... }:
            let
              binding =
                {
                  direct = config.r;
                  deferred = {
                    instances = config.r;
                    deferred = true;
                  };
                  hooked = {
                    instances = config.r;
                    deferred = true;
                    coerce =
                      members: _: v:
                      if v == null then null else members.${v.name or v};
                  };
                }
                .${who};
              # a hook asks for what it can read: a key or a member
              to = refer (if who == "hooked" && form == "saved" then "key" else form) "host" config.r "b" "b";
              hand = is: {
                a.top = [
                  is.b
                  is.a.x
                ];
              };
            in
            {
              options.r =
                mkInstanceRegistry
                  (
                    {
                      refs = {
                        x = binding;
                        xs = if who == "hooked" then removeAttrs binding [ "coerce" ] else binding;
                      };
                      extraModules = [
                        (
                          { config, ... }:
                          {
                            seen = [
                              config.x
                              config.xs
                            ];
                          }
                        )
                      ];
                    }
                    // (if strict then { refinements.tag = [ yes ]; } else { })
                    // {
                      nothing = { };
                      derive.derive = hand;
                      either.deriveEither.derive = is: { right = hand is; };
                    }
                    .${way}
                  )
                  (evalSchema { } [
                    {
                      config.schema.host.options = {
                        x =
                          mkOption {
                            type = one;
                            default = null;
                          }
                          // (if who == "hooked" then { coerce = true; } else { });
                        xs = mkOption {
                          type = t.listOf ref;
                          default = [ ];
                        };
                        tag = note;
                        top = anything;
                        seen = anything;
                      };
                    }
                  ]).host;
              config.r = {
                a = {
                  x = to;
                  xs = [ (refer form "host" config.r "b" "b") ];
                };
                b = { };
              };
            }
          )
        ]).config.r;
      # the pairs that are not equal, by `==' or by `elem'
      unequal =
        engine: who: strict: way: form:
        let
          r = registry engine who strict way form;
          held = lib.filterAttrs (_: v: builtins.isAttrs v) (
            {
              finished = r.b;
              reference = r.a.x;
              listed = builtins.head r.a.xs;
              inside = builtins.head r.a.seen;
              inside-listed = builtins.head (builtins.elemAt r.a.seen 1);
            }
            // (
              if way == "nothing" then
                { }
              else
                {
                  given-to-derive = builtins.head r.a.top;
                  reference-in-derive = builtins.elemAt r.a.top 1;
                }
            )
          );
          names = builtins.attrNames held;
        in
        builtins.concatMap (
          m:
          map (n: "${m} ${n}") (
            builtins.filter (n: !(held.${m} == held.${n} && builtins.elem held.${m} [ held.${n} ])) names
          )
        ) names;
      each = f: names: lib.concatMapAttrs f (lib.genAttrs names (n: n));
    in
    each
      (
        engine: _:
        each
          (
            who: _:
            each
              (
                way: _:
                lib.concatMapAttrs
                  (strictness: strict: {
                    "${engine}-${who}-${way}-${strictness}" = cell (unequal engine who strict way) (everyWay [ ]);
                  })
                  {
                    strict = true;
                    unchecked = false;
                  }
              )
              [
                "nothing"
                "derive"
                "either"
              ]
          )
          [
            "direct"
            "deferred"
            "hooked"
          ]
      )
      [
        "gen"
        "nixpkgs"
      ]
    // {
      # on a tree, whose root refers to nothing
      children =
        cell
          (
            form:
            let
              r = deferred { type = asked one; } form (to: {
                root = { };
                l.x = to "root";
                m.x = to "root";
                n.x = to "l";
              });
            in
            [
              (builtins.attrNames (lib.filterAttrs (_: h: h.x == r.root) r))
              (builtins.length (
                lib.unique [
                  r.l.x
                  r.m.x
                  r.root
                ]
              ))
            ]
          )
          (everyWay [
            [
              "l"
              "m"
            ]
            1
          ]);
    };

  # NUMBERS that `==' takes for one another: 2^53 and 2^53 + 1 are two integers, and a float that a file holds equals both.
  # The members filed where the first entry is are compared with what was saved, each of them.
  numbers =
    let
      low = 9007199254740992;
      high = low + 1;
      float = builtins.fromJSON "9007199254740992.0";
      kinds = evalSchema { } [
        {
          config.schema = {
            host.options = {
              tag = note;
              n = mkOption { type = t.int; };
            };
            user.options.x = mkOption { type = declarationOf "host"; };
          };
        }
      ];
      member = tag: n: {
        name = "a";
        inherit tag n;
      };
      go =
        members: n:
        map
          (
            strict:
            attempt
              (evalModuleTree { } [
                (
                  { config, ... }:
                  {
                    options.r = mkInstanceRegistry (if strict then { refinements.tag = [ yes ]; } else { }) kinds.host;
                    options.u = mkInstanceRegistry { refs.x = config.r; } kinds.user;
                    config.r = members;
                    config.u.m.x = {
                      __reference = 1;
                      kind = "host";
                      fields = {
                        name = "a";
                        inherit n;
                      };
                    };
                  }
                )
              ]).config.u.m.x.tag
          )
          [
            true
            false
          ];
      both = {
        a = member "low" low;
        b = member "high" high;
      };
      turned = {
        a = member "high" high;
        b = member "low" low;
      };
      twice = expr: v: {
        inherit expr;
        expected = [
          v
          v
        ];
      };
    in
    {
      a-float-over-both = twice (go both float) "REFUSED";
      a-float-over-both-turned = twice (go turned float) "REFUSED";
      the-lower = twice (go both low) "low";
      the-higher = twice (go both high) "high";
      the-higher-turned = twice (go turned high) "high";
      a-float-over-one = twice (go { inherit (both) a; } float) "low";
      a-float-over-the-higher-alone = twice (go { a = both.b; } float) "high";
    };

  # WHAT IS LAID OVER A MEMBER brings no answer from another registry. `mine' holds two members named `a'.
  laid =
    let
      foreign = hosts "gen" true { } {
        a.tag = "Oa";
        b.name = "other";
      };
      mine = {
        a.tag = "Ma";
        b = {
          name = "a";
          tag = "Mb";
        };
      };
      failing = evalSchema { } [
        {
          config.schema = {
            host = {
              options.tag = note;
              validators = [
                {
                  name = "never";
                  pred = { tag, ... }: tag != "bad";
                  message = "never";
                }
              ];
            };
            user.options.x = mkOption { type = declarationOf "host"; };
          };
        }
      ];
      after = strict: options: loaded "gen" "saved" (hosts "gen" strict options mine) "a" "a";
      refused = expr: {
        inherit expr;
        expected = "REFUSED";
      };
      record = {
        a = { inherit (foreign.a) _identity; };
      };
    in
    {
      derive-a-member = refused (after false { derive = _: { inherit (foreign) a; }; });
      derive-its-record = refused (after false { derive = _: record; });
      derive-either = refused (after false { deriveEither.derive = _: { right = record; }; });
      # `derive' breaks a validator, and what mends that is laid over last
      second-recovery = refused (
        attempt
          (evalModuleTree { } [
            (
              { config, ... }:
              {
                options.r = mkInstanceRegistry {
                  deriveEither = {
                    derive = _: { right.a.tag = "bad"; };
                    onError = failures: if failures == null then { } else record;
                  };
                } failing.host;
                options.u = mkInstanceRegistry { refs.x = config.r; } failing.user;
                config.r = mine;
                config.u.m.x = refer "saved" "host" null "a" "a";
              }
            )
          ]).config.u.m.x.tag
      );
      derive-under-a-check = refused (after true { derive = _: { inherit (foreign) a; }; });
      recovery = refused (
        attempt
          (evalModuleTree { } [
            (
              { config, ... }:
              {
                options.r = mkInstanceRegistry {
                  deriveEither = {
                    derive = _: { right = { }; };
                    onError = _: record;
                  };
                } failing.host;
                options.u = mkInstanceRegistry { refs.x = config.r; } failing.user;
                config.r = mine // {
                  b = {
                    name = "a";
                    tag = "bad";
                  };
                };
                config.u.m.x = refer "saved" "host" null "a" "a";
              }
            )
          ]).config.u.m.x.tag
      );
      shows-place-without-a-check = {
        expr = builtins.attrNames (hosts "gen" false { derive = _: record; } mine).a._identity;
        expected = [
          "__place"
          "keys"
        ];
      };
      a-record-nobody-reads-stays-unread = {
        expr =
          map (strict: (hosts "gen" strict { derive = _: { a._identity = throw "UNREAD"; }; } mine).a.tag)
            [
              true
              false
            ];
        expected = [
          "Ma"
          "Ma"
        ];
      };
      keeps-its-own-under-one = {
        expr =
          let
            r = hosts "gen" true { derive = _: record; } mine;
          in
          {
            sameAnswer = r.a._identity.__among == r.b._identity.__among;
            places = map (m: m._identity.__place) [
              r.a
              r.b
            ];
          };
        expected = {
          sameAnswer = true;
          places = [
            [
              "r"
              "a"
              "_identity"
            ]
            [
              "r"
              "b"
              "_identity"
            ]
          ];
        };
      };
    };
in
{
  flake.tests.saved-reference-rings =
    named "direct" direct
    // named "deferred" deferredCells
    // named "apply" applyCells
    // named "lookup" (lookup // checked)
    // named "way-out" wayOut
    // named "in-a-ring" inARing
    // named "order" orders
    // named "loaded-once" onlyOnce
    // named "bound" bound
    // named "identity" promised
    // named "shown" shown
    // named "equal" equal
    // named "number" numbers
    // named "laid" laid;
}
