# Saved references: a codec writes `{ __reference; kind; fields; }` where `name' is the target's whole
# declared identity, and the registry binding resolves any complete tuple on load.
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
    mkCodec
    declarationOf
    setOf
    refined
    ;
  t = genMerge.types;
  opt = type: genMerge.mkOption { inherit type; };
  outside = type: default: genMerge.mkOption { inherit type default; } // { identity = false; };
  ref = declarationOf "host";

  # `host' and `vm' share one declaration; `use.host' is the referring field, and `hookedKinds' declares that
  # a registry's hook answers for it.
  kinds = kindsWith { };
  hookedKinds = kindsWith { coerce = true; };
  kindsWith =
    mark: host: type:
    evalSchema { } [
      {
        config.schema.host = host;
        config.schema.vm = host;
        config.schema.use.options.host = opt type // mark;
      }
    ];
  regWith =
    o: kind: hosts:
    (genMerge.evalModuleTree { } [
      {
        options.hosts = mkInstanceRegistry o kind;
        config.hosts = hosts;
      }
    ]).config.hosts;
  reg = regWith { };
  codec = k: mkCodec { } k.use;
  text = k: v: (codec k).json.serialize { host = v; };
  read = k: s: (codec k).json.deserialize s;
  use =
    opts: k: registry: u:
    (genMerge.evalModuleTree { } [
      {
        options.uses = mkInstanceRegistry ({ refs.host = registry; } // opts) k.use;
        config.uses.u = u;
      }
    ]).config.uses.u.host;
  try =
    e:
    let
      r = builtins.tryEval (builtins.deepSeq e e);
    in
    if r.success then r.value else "REFUSED";
  saved = kind: fields: {
    __reference = 1;
    inherit kind fields;
  };
  toHost = fields: { host = saved "host" fields; };

  tagged = {
    options.tags = genMerge.mkOption {
      type = t.listOf t.str;
      default = [ ];
    };
  };
  k = kinds tagged ref;
  one = reg k.host { a = { }; };
  savedA = text k one.a;
  tagsOf = registry: try (use { } k registry (read k savedA)).tags;

  # several identity keys
  pinned = {
    options = {
      addr = opt t.str;
      token = opt t.str;
      tags = genMerge.mkOption {
        type = t.listOf t.str;
        default = [ ];
      };
    };
    config._identity.keys = [
      "name"
      "addr"
    ];
  };
  pk = kinds pinned ref;
  A = {
    addr = "A";
    token = "T";
    tags = [ "prod" ];
  };
  B = {
    addr = "B";
    token = "T";
  };
  pr = reg pk.host {
    a = A;
    b = B;
  };
  load = registry: fields: try (use { } pk registry (toHost fields)).tags;
  tupleA = {
    name = "a";
    addr = "A";
  };

  withOptions = options: keys: {
    inherit options;
    config._identity.keys = keys;
  };
  savedOrRefused =
    host:
    let
      kk = kinds host ref;
    in
    try (builtins.isString (text kk (reg kk.host { a = { }; }).a));
  defaulted = type: default: genMerge.mkOption { inherit type default; };

  pair = import ../test-fixtures/saved-reference-pair.nix;
  pairFor =
    domain:
    pair {
      kind = "host";
      allow = [
        "name"
        "addr"
      ];
      inherit domain;
    };
  pairCodec = domain: kk: mkCodec { fields.host = pairFor domain; } kk.use;
  pairText =
    domain: kk: v:
    (pairCodec domain kk).json.serialize { host = v; };
  pairLoad =
    domain: kk: registry: s:
    use { } kk registry ((pairCodec domain kk).json.deserialize s);

  # containers and refinements
  notB = {
    check = h: (if builtins.isString h then h else h.name or "") != "b";
    message = "not b";
  };
  through =
    type: value: project:
    let
      kk = kinds tagged type;
      r = reg kk.host {
        a = { };
        b = { };
      };
    in
    try (project (use { } kk r (read kk (text kk (value r)))));
  names = map (x: x.name);

  # a `coerce' hook answering a different member for a written key
  hooked = registry: {
    instances = registry;
    coerce = _: v: registry.${if builtins.isString v then "b" else "no-such-member"};
  };
  two = reg k.host {
    a = { };
    b = { };
  };
  self =
    let
      sk =
        (evalSchema { } [
          {
            config.schema.host = {
              options.peer = genMerge.mkOption {
                type = t.nullOr ref;
                default = null;
              };
              validators = [
                (genSchema.mkValidator {
                  name = "peer";
                  pred = h: h.peer == null || h.peer.name != "";
                  message = "m";
                })
              ];
            };
          }
        ]).host;
      c = mkCodec { } sk;
      mk =
        f:
        (genMerge.evalModuleTree { } [
          (
            { config, ... }:
            {
              options.hosts = mkInstanceRegistry {
                refs.peer = {
                  instances = config.hosts;
                  deferred = true;
                };
              } sk;
              config.hosts = f config.hosts;
            }
          )
        ]).config.hosts;
      written = c.json.serializeAll (
        mk (_: {
          a.peer = "b";
          b = { };
        })
      );
    in
    {
      inherit mk c written;
      loaded = mk (_: c.json.deserializeAll written);
    };
in
{
  flake.tests.saved-references = {
    # only `name' alone as the declared identity is saved automatically
    test-saved-shape = {
      expr = [
        (builtins.fromJSON savedA).host
        (read k savedA).host
      ];
      expected = lib.replicate 2 (saved "host" { name = "a"; });
    };
    test-which-identities-are-saved = {
      expr = builtins.mapAttrs (_: savedOrRefused) {
        bare = tagged;
        str = withOptions { addr = defaulted t.str "A"; } [ ];
        int = withOptions { port = defaulted t.int 1; } [ ];
        bool = withOptions { on = defaulted t.bool true; } [ ];
        internal = withOptions {
          i = genMerge.mkOption {
            type = t.str;
            default = "x";
            internal = true;
          };
        } [ ];
        refinedInt = withOptions {
          p = defaulted (refined t.int {
            check = x: x > 0;
            message = "m";
          }) 1;
        } [ ];
        identityFalse = withOptions { addr = outside t.str "A"; } [ ];
        nullOrStr = withOptions { d = defaulted (t.nullOr t.str) null; } [ ];
        enum = withOptions {
          r = defaulted (t.enum [
            "w"
            "d"
          ]) "w";
        } [ ];
        pinnedName = withOptions { addr = defaulted t.str "A"; } [ "name" ];
        pinnedAddr = withOptions { addr = defaulted t.str "A"; } [ "addr" ];
      };
      expected = {
        bare = true;
        str = "REFUSED";
        int = "REFUSED";
        bool = "REFUSED";
        internal = "REFUSED";
        refinedInt = "REFUSED";
        identityFalse = true;
        nullOrStr = true;
        enum = true;
        pinnedName = true;
        pinnedAddr = "REFUSED";
      };
    };
    # the refusal reads key names and never a value
    test-refused-save-reads-no-value = {
      expr =
        let
          kk = kinds { options.token = opt t.str; } ref;
        in
        try (text kk (reg kk.host { a.token = throw "READ"; }).a);
      expected = "REFUSED";
    };
    test-value-without-identity-refused = {
      expr = try (text k { name = "a"; });
      expected = "REFUSED";
    };
    test-null-stays-null = {
      expr =
        let
          kk = kinds tagged (t.nullOr ref);
        in
        [
          (text kk null)
          (read kk ''{"host":null}'').host
        ];
      expected = [
        ''{"host":null}''
        null
      ];
    };

    # loading a name-only record resolves the member NAME, never a coincident key
    test-rekeyed = {
      expr = tagsOf (
        reg k.host {
          z = {
            name = "a";
            tags = [ "Z" ];
          };
          a = {
            name = "q";
            tags = [ "WRONG" ];
          };
        }
      );
      expected = [ "Z" ];
    };
    test-swapped-names = {
      expr =
        let
          r = reg k.host {
            a = {
              name = "b";
              tags = [ "A" ];
            };
            b = {
              name = "c";
              tags = [ "B" ];
            };
          };
        in
        (use { } k r (read k (text k r.a))).tags;
      expected = [ "A" ];
    };
    test-missing-alias-and-other-kind = {
      expr = [
        (tagsOf (reg k.host { b = { }; }))
        (tagsOf (
          reg k.host {
            a = { };
            z.name = "a";
          }
        ))
        (tagsOf (reg k.vm { a = { }; }))
      ];
      expected = [
        "REFUSED"
        "REFUSED"
        "REFUSED"
      ];
    };
    test-bare-string-in-a-file = {
      expr = try (read k ''{"host":"a"}'').host;
      expected = "REFUSED";
    };
    # In a union a bare string is no saved reference either, so it goes on to the branch that takes it as text;
    # a record goes to the reference, whichever branch stands first
    test-a-union-loads-text-as-text =
      let
        kk = type: kinds tagged type;
        load = type: v: ((codec (kk type)).decode { host = v; }).host;
        record = saved "host" { name = "a"; };
      in
      {
        expr = [
          (load (t.either ref t.str) "a")
          (load (t.either (t.listOf ref) (t.listOf t.str)) [ "a" ])
          (load (t.either ref t.str) record)
          (load (t.either t.str ref) record)
          (load (t.either (t.listOf ref) (t.listOf t.str)) [ record ])
          (try (load ref "a"))
        ];
        expected = [
          "a"
          [ "a" ]
          record
          record
          [ record ]
          "REFUSED"
        ];
      };
    test-ordinary-references-unchanged = {
      expr = [
        (use { } k (reg k.host {
          a = { };
          z.name = "a";
        }) { host = "z"; }).name
        (use { } k one { host = one.a; }).name
      ];
      expected = [
        "a"
        "a"
      ];
    };
    test-unrelated-field-is-not-read = {
      expr = tagsOf (
        reg k.host {
          a.tags = [ "A" ];
          b.tags = throw "T";
        }
      );
      expected = [ "A" ];
    };
    test-nonidentity-option-added = {
      expr =
        let
          k2 = kinds {
            options = tagged.options // {
              note = outside t.str "n";
              more = defaulted (t.listOf t.str) [ ];
            };
          } ref;
        in
        (use { } k2 (reg k2.host { a = { }; }) (read k2 savedA)).name;
      expected = "a";
    };
    test-identity-extension-refused = {
      expr =
        let
          k2 = kinds {
            options = tagged.options // {
              addr = defaulted t.str "A";
            };
          } ref;
        in
        try (use { } k2 (reg k2.host { a = { }; }) (read k2 savedA)).name;
      expected = "REFUSED";
    };

    # a complete explicit tuple of several keys
    test-tuple-loads = {
      expr = [
        (load pr tupleA)
        (load (reg pk.host {
          z = A // {
            name = "a";
          };
        }) tupleA)
        (use { } pk pr (toHost {
          name = "b";
          addr = "B";
        })).name
      ];
      expected = [
        [ "prod" ]
        [ "prod" ]
        "b"
      ];
    };
    test-same-name-replaced = {
      expr = load (reg pk.host {
        a = A // {
          addr = "N";
        };
      }) tupleA;
      expected = "REFUSED";
    };
    test-partial-wider-wrong-kind-ambiguous = {
      expr = [
        (load pr { name = "a"; })
        (load pr (tupleA // { token = "T"; }))
        (load pr {
          name = "a";
          addr = "B";
        })
        (try (use { } pk pr { host = saved "vm" tupleA; }).name)
        (load (reg pk.vm { a = A; }) tupleA)
        (load (reg pk.host {
          a = A;
          z = A // {
            name = "a";
          };
        }) tupleA)
      ];
      expected = lib.replicate 6 "REFUSED";
    };
    test-malformed = {
      expr = map (h: try (use { } pk pr { host = h; }).name) [
        { __reference = 1; }
        (saved "host" { })
        (saved "host" "a")
        (saved "host" (tupleA // { addr = [ "A" ]; }))
        (saved "host" tupleA // { __reference = 2; })
        (saved "host" tupleA // { extra = 1; })
        (saved "host" tupleA // { domain = "prod"; })
      ];
      expected = lib.replicate 7 "REFUSED";
    };
    test-number-keys = {
      expr =
        let
          nk = kinds (withOptions {
            port = opt t.int;
            ratio = opt t.float;
          } [ ]) ref;
          r = reg nk.host {
            a = {
              port = 2;
              ratio = 1.5;
            };
          };
          go =
            port: ratio:
            try
              (use { } nk r (toHost {
                name = "a";
                inherit port ratio;
              })).name;
        in
        [
          (go 2 1.5)
          (go 2.0 1.5)
          (go 3 1.5)
          (go "2" 1.5)
        ];
      expected = [
        "a"
        "a"
        "REFUSED"
        "REFUSED"
      ];
    };
    # keys pinned without `name': the record is matched on them alone, the registry key aside
    # -0.0 equals 0.0, so a file that holds either finds the member that holds the other
    test-negative-zero =
      let
        host = {
          options.f = opt t.float;
          config._identity.keys = [ "f" ];
        };
        kk = kinds host ref;
        at = f: reg kk.host { a = { inherit f; }; };
        # the literal `-0.0' is `0 - 0.0', which is 0.0
        minus = builtins.fromJSON "-0.0";
        find =
          held: written:
          try
            (use { } kk (at held) (toHost {
              f = written;
            })).name;
      in
      {
        expr = [
          (find minus 0.0)
          (find 0.0 minus)
          (find minus 0)
          (find minus 1.0)
        ];
        expected = [
          "a"
          "a"
          "a"
          "REFUSED"
        ];
      };
    # what a refinement reads is the member itself: no mark, no copy with a field more or less
    test-a-refinement-reads-the-very-member =
      let
        rk =
          type: pick:
          kinds tagged (
            refined type {
              check =
                v: builtins.attrNames (pick v) == builtins.attrNames one.a && (pick v).id_hash == one.a.id_hash;
              message = "m";
            }
          );
        ask = kk: host: try (builtins.isString (builtins.toJSON (use { } kk one { inherit host; })));
        r = saved "host" { name = "a"; };
      in
      {
        expr = [
          (ask (rk ref (v: v)) r)
          (ask (rk (t.lazyAttrsOf (t.nullOr ref)) (v: v.x)) { x = r; })
          (ask (rk (t.listOf ref) builtins.head) [ r ])
        ];
        expected = [
          true
          true
          true
        ];
      };
    # beside a saved reference, a written key is still the key it was written as
    test-a-written-key-stays-a-key-for-the-condition =
      let
        rk = kinds tagged (
          refined (t.listOf ref) {
            check =
              v:
              map builtins.typeOf v == [
                "set"
                "string"
              ];
            message = "m";
          }
        );
        host = [
          (saved "host" { name = "a"; })
          "a"
        ];
      in
      {
        expr = try (map (h: h.name) (use { } rk one { inherit host; }));
        expected = [
          "a"
          "a"
        ];
      };
    # an entry computed from its own field: reading it early would never end
    test-a-lazy-entry-may-read-its-own-field =
      let
        lazy = kinds tagged (
          refined (t.lazyAttrsOf ref) {
            check = v: v ? x;
            message = "m";
          }
        );
        field =
          first:
          (genMerge.evalModuleTree { } [
            (
              { config, ... }:
              {
                options.uses = mkInstanceRegistry { refs.host = one; } lazy.use;
                config.uses.u.host = {
                  x = first;
                  y = config.uses.u.host.x.name;
                };
              }
            )
          ]).config.uses.u.host;
      in
      {
        expr = map (first: map (e: e.name) (builtins.attrValues (field first))) [
          "a"
          one.a
          (saved "host" { name = "a"; })
        ];
        expected = lib.replicate 3 [
          "a"
          "a"
        ];
      };
    # a hook may answer without its value, which then need not be one
    test-a-hook-that-reads-nothing =
      let
        answer =
          type: result: host:
          use {
            refs.host = {
              instances = one;
              coerce = _: _: result;
            };
          } (hookedKinds tagged type) one { inherit host; };
      in
      {
        expr = [
          (try (answer (t.lazyAttrsOf ref) one.a { x = 5; }).x.name)
          (try (answer (t.attrsOf ref) one.a { x = 5; }).x.name)
          (try (builtins.length (answer (t.listOf ref) [ one.a ] [ 5 ])))
        ];
        expected = [
          "a"
          "a"
          1
        ];
      };
    # an earlier refinement guards a later one, which would abort on what the earlier one refuses
    test-refinements-stop-at-the-first-that-fails =
      let
        type = refined (t.listOf ref) [
          {
            check = v: v != [ ];
            message = "empty";
          }
          {
            check = v: (builtins.elemAt v 0).missing or true;
            message = "first";
          }
        ];
        k1 = kinds tagged type;
        plain =
          x:
          (genMerge.evalModuleTree { } [
            {
              options.x = opt type;
              config.x = x;
            }
          ]).config.x;
      in
      {
        expr = [
          (try (use { } k1 one { host = [ ]; }))
          (try (map (h: h.name) (use { } k1 one { host = [ (saved "host" { name = "a"; }) ]; })))
          (try (plain [ ]))
        ];
        expected = [
          "REFUSED"
          [ "a" ]
          "REFUSED"
        ];
      };
    # A type may carry itself. Refining it is refused, by gen-merge and catchably, never a walk without end.
    test-a-refined-type-that-carries-itself =
      let
        tree = t.nullOr (t.lazyAttrsOf tree);
        type = refined tree {
          check = v: v ? x;
          message = "m";
        };
        at =
          type: x:
          try (
            builtins.attrNames
              (genMerge.evalModuleTree { } [
                {
                  options.x = opt type;
                  config.x = x;
                }
              ]).config.x
          );
      in
      {
        expr = [
          (at tree { x.y = null; })
          (at type { x.y = null; })
        ];
        expected = [
          [ "x" ]
          "REFUSED"
        ];
      };
    test-record-without-name = {
      expr =
        let
          nk = kinds (withOptions {
            port = opt t.int;
            zone = opt t.str;
          } [ "port" ]) ref;
          r = reg nk.host {
            a = {
              port = 2;
              zone = "x";
            };
            b = {
              port = 3;
              zone = throw "UNREAD";
            };
            # two ints that are one float: filed together, told apart by `=='
            c = {
              port = 9007199254740992;
              zone = "x";
            };
            d = {
              port = 9007199254740993;
              zone = "x";
            };
          };
          go =
            port:
            try
              (use { } nk r (toHost {
                inherit port;
              })).name;
        in
        [
          (go 2)
          (go 2.0)
          (go 4)
          (go 9007199254740993)
        ];
      expected = [
        "a"
        "a"
        "REFUSED"
        "d"
      ];
    };
    # a member already ruled out is read no further: another first value, or another key set
    test-ruled-out-members-are-not-read = {
      expr =
        let
          three = kinds (withOptions {
            addr = opt t.str;
            token = opt t.str;
          } [ ]) ref;
          nameless = kinds (withOptions
            {
              addr = opt t.str;
              token = opt t.str;
            }
            [
              "addr"
              "token"
            ]
          ) ref;
          go =
            kk: members: fields:
            (use { } kk (reg kk.host members) (toHost fields)).addr;
          want = {
            addr = "A";
            token = "T";
          };
        in
        [
          (go three {
            a = want;
            b = {
              name = "a";
              addr = "other";
              token = throw "READ";
            };
          } (want // { name = "a"; }))
          (go nameless {
            a = want;
            b = {
              addr = "B";
              token = throw "READ";
            };
          } want)
          (go three {
            a = want;
            b = {
              addr = throw "READ";
              _identity.keys = [ "addr" ];
            };
          } (want // { name = "a"; }))
        ];
      expected = lib.replicate 3 "A";
    };
    # outside a registry binding the type's own merge judges a container of references
    test-unbound-containers-are-judged = {
      expr =
        let
          never =
            type: check:
            refined type {
              inherit check;
              message = "m";
            };
          instance =
            type: value:
            (genMerge.evalModuleTree { } [
              {
                options.u = opt (t.attrsOf (genSchema.mkInstanceType { } (kinds tagged type).use));
                config.u.a.host = value;
              }
            ]).config.u.a.host;
          lazy = never (t.lazyAttrsOf ref) (v: v ? a);
        in
        [
          (try (
            builtins.attrNames
              (genMerge.evalModuleTree { } [
                {
                  options.x = opt lazy;
                  config.x.z = "z";
                }
              ]).config.x
          ))
          (try (builtins.attrNames (instance lazy { z = "z"; })))
          (try (
            builtins.length (
              instance (never (t.listOf ref) (v: builtins.length v < 2)) [
                "a"
                "b"
              ]
            )
          ))
          (try (instance (never (t.listOf (t.listOf ref)) (v: v == [ ])) [ [ ] ]))
        ];
      expected = lib.replicate 4 "REFUSED";
    };
    # a saved record that `derive' returns under an attribute set is judged when it is read
    test-derived-records-are-judged = {
      expr =
        let
          rec' = name: saved "host" { inherit name; };
          go =
            opts: type: check: patch:
            let
              kk = kinds tagged (
                refined type {
                  inherit check;
                  message = "m";
                }
              );
              r = reg kk.host {
                a = { };
                b = { };
              };
            in
            use ({ derive = _: { u.host = patch r; }; } // opts r) kk r { host = { }; };
          plain = _: { };
          notBx = v: !(v ? x) || v.x.name != "b";
          aa = t.attrsOf ref;
          ll = t.lazyAttrsOf ref;
          x = type: patch: try (go plain type notBx patch).x.name;
          unread = first: _: {
            x = first;
            z = throw "UNREAD";
          };
        in
        [
          (x aa (_: {
            x = rec' "b";
          }))
          (x ll (_: {
            x = rec' "b";
          }))
          (x aa (unread (rec' "b")))
          (x ll (unread (rec' "b")))
          (x aa (unread (rec' "a")))
          (x ll (unread (rec' "a")))
          (x aa (r: unread r.a r))
          (x aa (r: {
            x = r.b;
          }))
          (try (builtins.attrNames (go plain aa notBx (unread (rec' "b")))))
          (try
            (go plain aa notBx (r: {
              x = rec' "b";
              y = r.a;
            })).y.name
          )
          (try
            (builtins.head
              (go plain (t.attrsOf (t.listOf ref)) (v: builtins.all (h: h.name != "b") (v.x or [ ])) (_: {
                x = [ (rec' "b") ];
              })).x
            ).name
          )
        ];
      expected = [
        "REFUSED"
        "REFUSED"
        "REFUSED"
        "REFUSED"
        "a"
        "a"
        "a"
        "b"
        [
          "x"
          "z"
        ]
        "a"
        "REFUSED"
      ];
    };
    # equal identity in two registries: the bound one answers
    test-bound-registry-decides = {
      expr =
        let
          dev = reg pk.host {
            a = A // {
              tags = [ "dev" ];
            };
          };
        in
        [
          (dev.a.id_hash == pr.a.id_hash)
          (load dev tupleA)
          (load pr tupleA)
        ];
      expected = [
        true
        [ "dev" ]
        [ "prod" ]
      ];
    };
    # the kind moves, the tuple does not: it loads. A new identity key refuses it.
    test-schema-drift = {
      expr =
        let
          port = defaulted t.int 22;
          k2 = kinds (
            pinned
            // {
              options = pinned.options // {
                inherit port;
              };
            }
          ) ref;
          k3 = kinds (withOptions (pinned.options // { inherit port; }) [
            "name"
            "addr"
            "port"
          ]) ref;
          r2 = reg k2.host { a = A; };
        in
        [
          (r2.a.id_hash != pr.a.id_hash)
          (try (use { } k2 r2 (toHost tupleA)).name)
          (try (use { } k3 (reg k3.host { a = A; }) (toHost tupleA)).name)
        ];
      expected = [
        true
        "a"
        "REFUSED"
      ];
    };

    # containers and refinements see the resolved member
    test-containers = {
      expr = [
        (through (t.listOf ref) (r: [
          r.a
          r.b
        ]) names)
        (through (setOf ref) (r: [
          r.a
          r.b
          r.a
        ]) names)
        (through (t.lazyAttrsOf ref) (r: { x = r.a; }) (x: x.x.name))
        (through (t.attrsOf (t.listOf ref)) (r: { x = [ r.b ]; }) (x: names x.x))
        (through (t.nullOr (t.listOf ref)) (r: null) (x: x))
      ];
      expected = [
        [
          "a"
          "b"
        ]
        [
          "a"
          "b"
        ]
        "a"
        [ "b" ]
        null
      ];
    };
    test-refinements-judge-the-member = {
      expr =
        let
          one' = type: r: through type (_: r) (x: x.name or (names x));
          hosts = reg k.host {
            a = { };
            b = { };
          };
          hasNoB = {
            check = l: builtins.all (h: (if builtins.isString h then h else h.name or "") != "b") l;
            message = "no b";
          };
          notEmptyName = {
            check = h: h.name or "" != "";
            message = "named";
          };
        in
        [
          (one' (refined ref notB) hosts.a)
          (one' (refined ref notB) hosts.b)
          (one' (refined (refined ref notB) notEmptyName) hosts.a)
          (one' (refined (refined ref notB) notEmptyName) hosts.b)
          (one' (refined (refined ref notEmptyName) notB) hosts.b)
          (one' (t.listOf (refined ref notB)) [ hosts.a ])
          (one' (t.listOf (refined ref notB)) [ hosts.b ])
          (one' (refined (t.listOf ref) hasNoB) [ hosts.a ])
          (one' (refined (t.listOf ref) hasNoB) [ hosts.b ])
          (one' (t.listOf (refined (t.listOf ref) hasNoB)) [ [ hosts.b ] ])
          (one' (refined (t.nullOr ref) {
            check = h: h == null || h.name or "" == "a";
            message = "only a";
          }) hosts.a)
        ];
      expected = [
        "a"
        "REFUSED"
        "a"
        "REFUSED"
        "REFUSED"
        [ "a" ]
        "REFUSED"
        [ "a" ]
        "REFUSED"
        "REFUSED"
        "a"
      ];
    };
    # nested and mixed values: a saved record is found wherever it sits. Each shape is read twice,
    # under a predicate that holds and one that fails.
    test-refinements-over-nested-containers = {
      expr =
        let
          stored = saved "host" { name = "a"; };
          go =
            holds: type: value: names:
            let
              kk = kinds tagged (
                refined type {
                  check = v: holds && builtins.typeOf v != "null";
                  message = "m";
                }
              );
              r = reg kk.host { a = { }; };
            in
            try (names (use { } kk r { host = value r; }));
          both = type: value: names: [
            (go true type value names)
            (go false type value names)
          ];
          n = x: x.name;
        in
        [
          (both (t.attrsOf ref) (_: { x = stored; }) (v: map n (builtins.attrValues v)))
          (both (t.listOf (t.listOf ref)) (_: [ [ stored ] ]) (v: map (map n) v))
          (both (t.listOf (t.attrsOf ref)) (_: [ { x = stored; } ]) (v: map (x: n x.x) v))
          (both (t.listOf ref) (r: [
            "a"
            r.a
            stored
          ]) (map n))
        ];
      expected = [
        [
          [ "a" ]
          "REFUSED"
        ]
        [
          [ [ "a" ] ]
          "REFUSED"
        ]
        [
          [ "a" ]
          "REFUSED"
        ]
        [
          [
            "a"
            "a"
            "a"
          ]
          "REFUSED"
        ]
      ];
    };
    # a hook is not offered the record, and `derive' answers the member
    # A field declared `coerce = true' holds what the hook answers. No codec saves it by itself, and a record
    # that comes by hand, out of a decoded set or from another kind's codec is a value like any other.
    test-a-hooked-field-holds-the-hooks-answer =
      let
        hk = hookedKinds tagged ref;
        ask = registry: v: try (use { } hk registry { host = v; }).name;
        constant = {
          instances = two;
          coerce = _: _: two.b;
        };
        delegating = {
          instances = two;
          coerce = default: _: default;
        };
        record = saved "host" { name = "a"; };
      in
      {
        expr = {
          written = [
            (ask (hooked two) "a")
            (ask delegating "a")
            (ask delegating two.a)
          ];
          # the codec refuses for the kind, before it reads a file or an instance
          codec = [
            (try (builtins.isAttrs (codec hk)))
            (try (builtins.isAttrs (codec k)))
          ];
          # a standard field takes the record, a hook that reads its value refuses it, one that does not answers
          by-hand = [
            (ask two record)
            (ask delegating record)
            (ask constant record)
          ];
          another-kinds-codec = ask constant (read k (text k two.a)).host;
          out-of-a-refused-set = ask constant (read hk (text k two.a)).host;
        };
        expected = {
          written = [
            "b"
            "a"
            "a"
          ];
          codec = [
            "REFUSED"
            true
          ];
          by-hand = [
            "a"
            "REFUSED"
            "b"
          ];
          another-kinds-codec = "b";
          out-of-a-refused-set = "b";
        };
      };
    # a refinement on the reference itself is asked of what is written, a record included, where the hook reads it
    test-a-refinement-on-a-hooked-reference =
      let
        noRecord = {
          check = v: !(builtins.isAttrs v) || v ? id_hash;
          message = "m";
        };
        ask =
          type: coerce: host:
          (use { } (hookedKinds tagged type) {
            instances = two;
            inherit coerce;
          } { inherit host; });
        record = saved "host" { name = "a"; };
      in
      {
        expr = [
          (try (builtins.isAttrs (ask (refined ref noRecord) (_: v: v) record)))
          (try (
            builtins.length (ask (t.listOf (refined ref noRecord)) (_: v: builtins.seq v [ v ]) [ record ])
          ))
          (ask (refined ref noRecord) (_: _: two.b) record).name
          (ask (refined ref noRecord) (d: _: d) "a").name
          (builtins.isAttrs (ask ref (_: v: v) record))
        ];
        expected = [
          "REFUSED"
          "REFUSED"
          "b"
          "a"
          true
        ];
      };
    # README, "Fields with a hook", over members named like each other's keys: without a hook the exact record
    # brings each back, and with one the field stays out of the file and is asked again
    test-a-hooked-field-in-a-file =
      let
        hk = hookedKinds tagged ref;
        swapped = reg hk.host {
          a = {
            name = "b";
            tags = [ "A" ];
          };
          b = {
            name = "c";
            tags = [ "B" ];
          };
        };
        exact = mkCodec {
          fields.host = {
            encode = host: {
              __reference = 1;
              kind = "host";
              fields = { inherit (host) name; };
            };
            decode = saved: saved;
          };
        } hk.use;
        excluding = mkCodec { excludeFields = [ "host" ]; } hk.use;
        half = mkCodec { fields.host.encode = host: host.name; } hk.use;
        again =
          codec': registry: v:
          codec'.json.deserialize (codec'.json.serialize { host = use { } hk registry { host = v; }; });
        next = {
          instances = swapped;
          coerce = _: v: swapped.${if v == "a" then "b" else "a"};
        };
      in
      {
        expr = [
          (use { } hk swapped (again exact swapped "a")).tags
          (use { } hk swapped (again exact swapped "b")).tags
          (excluding.json.serialize { host = swapped.a; })
          (use { } hk next (again excluding next "a" // { host = "a"; })).tags
          (try (builtins.isAttrs half))
        ];
        expected = [
          [ "A" ]
          [ "B" ]
          "{}"
          [ "B" ]
          "REFUSED"
        ];
      };
    # `coerce = null' in a binding is no hook, on a marked field and on an unmarked one
    test-a-null-hook-is-none =
      let
        none = {
          instances = two;
          coerce = null;
        };
      in
      {
        expr = [
          (use { } k none { host = "a"; }).name
          (use { } k none (read k (text k two.a))).name
          (use { } (hookedKinds tagged ref) none { host = "a"; }).name
        ];
        expected = [
          "a"
          "a"
          "a"
        ];
      };
    # `coerce = false' is the unmarked field, said aloud
    test-the-mark-may-be-false =
      let
        plain = kindsWith { coerce = false; } tagged ref;
      in
      {
        expr = [
          (use { } plain two (read plain (text plain two.a))).name
          (try (use { } plain (hooked two) { host = "a"; }).name)
        ];
        expected = [
          "a"
          "REFUSED"
        ];
      };
    # Inside a group, a submodule or a registry's own modules the mark says nothing, and nothing there is opened
    # to look for one: a kind with no reference pays for no option it does not read
    test-the-mark-counts-on-the-kinds-own-fields =
      let
        kindOf =
          options:
          (evalSchema { } [
            {
              config.schema.host = tagged;
              config.schema.use = { inherit options; };
            }
          ]).use;
        served =
          opts: options: value:
          try
            (genMerge.evalModuleTree { } [
              {
                options.u = mkInstanceRegistry opts (kindOf options);
                config.u.a = value;
              }
            ]).config.u.a.x;
        marked = opt ref // {
          coerce = true;
        };
        plain = opt t.str;
        x = "v";
      in
      {
        expr = [
          (served { } {
            x = plain;
            group.a = plain;
            group.b = throw "GROUP";
          } { inherit x; })
          (served { } {
            x = plain;
            group.host = marked;
          } { inherit x; })
          (served { } {
            x = plain;
            sub = opt (t.submodule { options.host = marked; });
          } { inherit x; })
          (served
            {
              refs.host = hooked two;
              extraModules = [ { options.host = marked; } ];
            }
            {
              x = plain;
              host = opt ref;
            }
            {
              inherit x;
              host = "a";
            }
          )
        ];
        expected = [
          "v"
          "v"
          "v"
          "REFUSED"
        ];
      };
    # Two declarations of one option: silence agrees, a contradiction does not, whichever comes last
    test-marks-agree-across-declarations =
      let
        decl = mark: { options.host = opt ref // mark; };
        yes = {
          coerce = true;
        };
        no = {
          coerce = false;
        };
        marked =
          marks:
          (evalSchema { } (
            [ { config.schema.host = tagged; } ] ++ map (mark: { config.schema.use = decl mark; }) marks
          )).use;
        inherited =
          parent: child:
          (evalSchema { } [
            {
              config.schema.host = tagged;
              config.schema.base = decl parent;
              config.schema.use = {
                inherits = [ "base" ];
              }
              // decl child;
            }
          ]).use;
        answer = kind: try (builtins.seq kind.refs (kind.options.host.coerce or null));
      in
      {
        expr = {
          modules = map (marks: answer (marked marks)) [
            [
              yes
              { }
            ]
            [
              { }
              yes
            ]
            [
              yes
              yes
            ]
            [
              yes
              no
            ]
            [
              no
              yes
            ]
            [
              no
              { }
              yes
            ]
          ];
          inherited = [
            (answer (inherited yes { }))
            (answer (inherited { } yes))
            (answer (inherited yes no))
            (answer (inherited no yes))
          ];
        };
        expected = {
          modules = [
            true
            true
            true
            "REFUSED"
            "REFUSED"
            "REFUSED"
          ];
          inherited = [
            true
            true
            "REFUSED"
            "REFUSED"
          ];
        };
      };
    # What `derive' returns for a hooked field is read already, so a record there is refused; unused, it is not
    test-derive-returns-no-record-for-a-hooked-field =
      let
        hk = kind: hookedKinds tagged kind;
        from =
          type: patch: registry:
          use { derive = _: { u.host = patch; }; } (hk type) registry { host = null; };
        record = saved "host" { name = "a"; };
        n = t.nullOr;
      in
      {
        expr = [
          (try (from (n ref) record (hooked two)).name)
          (try (from (n ref) two.a (hooked two)).name)
          (try (from (n ref) "a" (hooked two)).name)
          (try
            (from (n (t.lazyAttrsOf ref)) {
              x = record;
              y = "a";
            } (hooked two)).y.name
          )
          (try
            (builtins.head (
              from (n (t.listOf ref)) [ record ] {
                instances = two;
                coerce = d: _: d;
              }
            )).name
          )
          (from (n ref) record two).name
        ];
        expected = [
          "REFUSED"
          "a"
          "b"
          "b"
          "REFUSED"
          "a"
        ];
      };
    # a refinement over a container reads no entry it did not read before
    test-refined-lazy-attrs-reads-nothing-else = {
      expr =
        let
          kk = kinds tagged (
            refined (t.lazyAttrsOf ref) {
              check = v: v ? a;
              message = "has a";
            }
          );
          r = reg kk.host { a = { }; };
          go =
            a:
            use { } kk r {
              host = {
                inherit a;
                z = throw "UNREAD";
              };
            };
          stored = saved "host" { name = "a"; };
        in
        map
          (a: [
            (go a).a.name
            (builtins.attrNames (go a))
          ])
          [
            "a"
            stored
          ];
      expected = lib.replicate 2 [
        "a"
        [
          "a"
          "z"
        ]
      ];
    };
    # an empty container, and a `null', are judged by the type, bound or not
    test-refinement-over-an-empty-container = {
      expr =
        let
          full = {
            check = v: v != [ ];
            message = "not empty";
          };
          kk = kinds tagged (refined (t.listOf ref) full);
        in
        [
          (try (names (use { } kk (reg kk.host { a = { }; }) { host = [ ]; })))
          (names (use { } kk (reg kk.host { a = { }; }) { host = [ "a" ]; }))
          (try
            (genMerge.evalModuleTree { } [
              {
                options.u = opt (t.attrsOf (genSchema.mkInstanceType { } kk.use));
                config.u.a.host = [ ];
              }
            ]).config.u.a.host
          )
        ];
      expected = [
        "REFUSED"
        [ "a" ]
        "REFUSED"
      ];
    };
    # what `derive' returns is judged as before: a container it patches is neither read nor newly refused
    test-derive-patches-are-not-newly-judged = {
      expr =
        let
          go =
            type: init: patch:
            let
              kk = kinds tagged (
                refined type {
                  check = v: builtins.length (if builtins.isList v then v else builtins.attrNames v) <= 1;
                  message = "at most one";
                }
              );
              r = reg kk.host {
                a = { };
                b = { };
              };
            in
            use { derive = _: { u.host = patch r; }; } kk r { host = init; };
          unread = r: {
            x = r.a;
            z = throw "UNREAD";
          };
        in
        [
          (map (x: x.name) (
            go (t.listOf ref) [ ] (r: [
              r.a
              r.b
            ])
          ))
          (go (t.attrsOf ref) { } unread).x.name
          (go (t.lazyAttrsOf ref) { } unread).x.name
        ];
      expected = [
        [
          "a"
          "b"
        ]
        "a"
        "a"
      ];
    };
    test-derive-answers-the-member = {
      expr =
        let
          from =
            opts: registry:
            try
              (use (
                {
                  derive = _: { u.host = (read k (text k two.a)).host; };
                }
                // opts
              ) k registry { host = "b"; }).name;
        in
        [
          (from { } two)
        ];
      expected = [ "a" ];
    };
    test-self-referential-registry = {
      expr = [
        (builtins.fromJSON self.written).a.peer
        self.loaded.a.peer.name
      ];
      expected = [
        (saved "host" { name = "b"; })
        "b"
      ];
    };

    # names that are not the registry's plain strings
    test-caller-names = {
      expr =
        let
          o = ty: {
            nameOption = "caller";
            extraModules = [
              (
                { name, ... }:
                {
                  options.name = genMerge.mkOption {
                    type = ty;
                    default = name;
                  };
                }
              )
            ];
          };
          r = regWith (o (t.either t.str t.int)) k.host {
            a.tags = [ "A" ];
            i.name = 3;
          };
          n = "${builtins.toFile "x" "y"}";
          q = reg k.host { a.name = n; };
        in
        [
          (tagsOf r)
          (try (text k r.i))
          ((use { } k q (read k (builtins.unsafeDiscardStringContext (text k q.a)))).name == n)
        ];
      expected = [
        [ "A" ]
        "REFUSED"
        true
      ];
    };

    # the README's explicit pair
    test-readme-pair = {
      expr =
        let
          readme = builtins.readFile ../../README.md;
          fixture = builtins.readFile ../test-fixtures/saved-reference-pair.nix;
          x = pairText "prod" pk pr.a;
          dev = reg pk.host {
            a = A // {
              tags = [ "dev" ];
            };
          };
          excluded = kinds (withOptions pinned.options [
            "name"
            "addr"
            "token"
          ]) ref;
          reflected = kinds { inherit (pinned) options; } ref;
          secret =
            kk:
            (reg kk.host {
              a = A // {
                token = throw "READ";
              };
            }).a;
        in
        [
          (builtins.replaceStrings [ fixture ] [ "" ] readme != readme)
          (builtins.fromJSON x).host
          (pairLoad "prod" pk pr x).tags
          (try (pairLoad "dev" pk dev x).tags)
          # the file never holds the excluded value
          (try (pairText "prod" excluded (secret excluded)))
          (try (pairText "prod" reflected (secret reflected)))
          (lib.hasInfix "token" (pairText "prod" pk (secret pk)))
        ];
      expected = [
        true
        (
          saved "host" tupleA
          // {
            domain = "prod";
          }
        )
        [ "prod" ]
        "REFUSED"
        "REFUSED"
        "REFUSED"
        false
      ];
    };
  };
}
