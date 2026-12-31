# A saved reference in single programs, each of which some construction of its loading once answered wrong: a
# condition skipped or asked of the file's record, an entry read that nobody asked for, a member told by the wrong
# value. `REFUSED' is a refusal that `tryEval' catches; what must not be read throws, or aborts.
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
    refined
    ;
  t = genMerge.types;
  n = lib.types;
  opt = type: genMerge.mkOption { inherit type; };
  ref = declarationOf "host";
  unread = throw "UNREAD";

  kindsOf =
    host: type:
    evalSchema { } [
      {
        config.schema = {
          inherit host;
          use.options.x = opt type;
        };
      }
    ];
  registry =
    options: kind: members:
    (genMerge.evalModuleTree { } [
      {
        options.r = mkInstanceRegistry options kind;
        config.r = members;
      }
    ]).config.r;
  hosts = registry { } (kindsOf { } ref).host {
    a = { };
    b = { };
  };
  # `type' bound to `members', `x' defined once by each of `definitions'
  fieldOf =
    options: members: type: definitions:
    (genMerge.evalModuleTree { } (
      [
        {
          options.u = mkInstanceRegistry ({ refs.x = members; } // options) (kindsOf { } type).use;
          config.u.v = { };
        }
      ]
      ++ map (x: { config.u.v = { inherit x; }; }) definitions
    )).config.u.v.x;
  field = fieldOf { } hosts;
  bound = type: x: field type [ x ];
  derived =
    type: definition: x:
    fieldOf { derive = _: { v = { inherit x; }; }; } hosts type [ definition ];
  redeclared =
    type: again: x:
    fieldOf { extraModules = [ { options.x = opt again; } ]; } hosts type [ x ];

  saved = fields: {
    __reference = 1;
    kind = "host";
    inherit fields;
  };
  a = saved { name = "a"; };
  b = saved { name = "b"; };
  stale = saved { name = "missing"; };

  only =
    check: type:
    refined type {
      inherit check;
      message = "ONLY";
    };
  first = builtins.head;
  try =
    e:
    let
      r = builtins.tryEval (builtins.deepSeq e e);
    in
    if r.success then r.value else "REFUSED";

  lazyLists = t.lazyAttrsOf (t.listOf ref);
  notA = only (m: (m.good.name or "") != "a") (t.lazyAttrsOf (t.nullOr ref));
  goodIsA = only (m: !(m ? good) || (first m.good).name == "a") lazyLists;
  deep = only (m: m == null || !(m ? good) || ((first m.good).name or "") != "a") (
    t.nullOr (t.lazyAttrsOf (t.listOf (t.nullOr ref)))
  );

  secret = throw "TOKEN";
  tokenHosts =
    keys: members:
    registry { }
      (kindsOf {
        options = {
          token = opt t.str;
          addr = opt t.str;
        };
        config._identity.keys = keys;
      } ref).host
      members;
  save = member: (mkCodec { } (kindsOf { } ref).use).json.serialize { x = member; };
  numbered =
    name: wanted:
    (fieldOf { } (registry {
      nameOption = "caller";
      extraModules = [ { options.name = opt (t.either t.int t.float); } ];
    } (kindsOf { } ref).host { a = { inherit name; }; }) ref [ (saved { name = wanted; }) ]).name;
  loaded = type: x: ((mkCodec { } (kindsOf { } type).use).decode { inherit x; }).x;

  cells = {
    # one declaration of several rejects
    another-declaration-rejects = {
      expr = map try [
        (redeclared (only (_: true) ref) (only (_: false) ref) a).name
        (redeclared (only (_: true) ref) (only (v: v.name != "a") ref) a).name
        # read by its size and by its names alone
        (builtins.length (
          redeclared (only (_: true) (t.listOf ref)) (only (_: false) (t.listOf ref)) [ a ]
        ))
        (builtins.attrNames (
          redeclared (only (_: true) (t.lazyAttrsOf ref)) (only (_: false) (t.lazyAttrsOf ref)) { x = a; }
        ))
        (first (redeclared (t.listOf ref) (only (_: false) (t.listOf ref)) [ a ])).name
        (first (redeclared (only (_: false) (t.listOf ref)) (only (_: true) (t.listOf ref)) [ a ])).name
      ];
      expected = builtins.genList (_: "REFUSED") 6;
    };
    another-declaration-accepts = {
      expr =
        let
          isA = n.addCheck (t.listOf ref) (v: (first v).name == "a");
        in
        [
          (first (redeclared isA (t.listOf ref) [ a ])).name
          (first (redeclared isA isA [ a ])).name
        ];
      expected = [
        "a"
        "a"
      ];
    };

    # what `derive' returns is judged by every declaration too, also beside an entry that throws
    another-declaration-rejects-what-derive-returns = {
      expr =
        let
          notB = v: v.x.name != "b";
          returned =
            again: x:
            (fieldOf {
              extraModules = [ { options.x = opt again; } ];
              derive = _: {
                v.x = {
                  inherit x;
                  z = unread;
                };
              };
            } hosts (t.attrsOf ref) [ ]).x.name;
          again = [
            (n.addCheck (t.attrsOf ref) notB)
            (n.addCheck (n.attrsOf ref) notB)
          ];
        in
        [
          (map (type: try (returned type b)) again)
          (map (type: try (returned type a)) again)
        ];
      expected = [
        [
          "REFUSED"
          "REFUSED"
        ]
        [
          "a"
          "a"
        ]
      ];
    };

    # what an added `check' reads is the member: a record has no `name', and asking it would abort
    an-added-check-reads-the-member = {
      expr =
        let
          named = name: v: (first v).name == name;
          lists = t.listOf ref;
        in
        map try [
          (first (bound (n.addCheck lists (named "a")) [ a ])).name
          (bound (n.addCheck lists (named "b")) [ a ])
          (builtins.length (bound (n.addCheck lists (named "b")) [ a ]))
          (first (bound (n.addCheck (n.listOf ref) (named "a")) [ a ])).name
          (first (bound (only (_: true) (n.addCheck lists (named "a"))) [ a ])).name
          (bound (only (_: true) (n.addCheck lists (named "b"))) [ a ])
          (bound (n.addCheck ref (v: v.name == "a")) a).name
          (bound (t.lazyAttrsOf (n.addCheck ref (v: v.name == "b"))) { x = a; }).x.name
        ];
      expected = [
        "a"
        "REFUSED"
        "REFUSED"
        "a"
        "a"
        "REFUSED"
        "a"
        "REFUSED"
      ];
    };
    # a type of the user's own, whose `verify' or `merge' replaces the constructor's
    a-replaced-verify-reads-the-member = {
      expr =
        let
          named =
            name:
            t.listOf ref
            // {
              verify = v: if (first v).name == name then null else "not ${name}";
            };
        in
        [
          (first (bound (named "a") [ a ])).name
          (try (bound (named "b") [ a ]))
        ];
      expected = [
        "a"
        "REFUSED"
      ];
    };

    # properties stay around the entry they stand around
    properties = {
      expr =
        let
          type = only (v: builtins.all (h: h.name != "b") (builtins.attrValues v)) (t.attrsOf ref);
          lists = only (v: (first v).name == "a") (t.listOf ref);
        in
        [
          (builtins.mapAttrs (_: h: h.name) (
            bound type {
              kept = lib.mkIf true a;
              dropped = lib.mkIf false b;
              forced = lib.mkForce a;
              merged = lib.mkMerge [
                (lib.mkDefault b)
                (lib.mkIf false b)
                a
              ];
              ordered = lib.mkBefore a;
              defined = lib.mkDefinition {
                file = "f";
                value = a;
              };
            }
          ))
          (try (bound type { x = lib.mkForce b; }))
          (map (h: h.name) (
            field lists [
              (lib.mkAfter [ b ])
              (lib.mkBefore [ a ])
            ]
          ))
          (map (h: h.name) (
            field lists [
              (lib.mkForce [ a ])
              [ b ]
            ]
          ))
          (map (h: h.name) (
            bound lists [
              (lib.mkIf false b)
              (lib.mkIf true a)
            ]
          ))
          # a property left inside another is the type's to refuse, as for a member given by value
          (map (x: try (bound lists (lib.mkForce (lib.mkIf true [ x ])))) [
            a
            hosts.a
          ])
        ];
      expected = [
        {
          kept = "a";
          forced = "a";
          merged = "a";
          ordered = "a";
          defined = "a";
        }
        "REFUSED"
        [
          "a"
          "b"
        ]
        [ "a" ]
        [ "a" ]
        [
          "REFUSED"
          "REFUSED"
        ]
      ];
    };

    # A field in a registry that a deferred binding resolves in itself.
    deferred = {
      expr =
        let
          type = only (v: builtins.all (h: (h.name or h) != "b") v) (t.listOf ref);
          with' =
            options: x:
            (genMerge.evalModuleTree { } [
              (
                { config, ... }:
                {
                  options.r =
                    mkInstanceRegistry
                      (
                        {
                          refs.x = {
                            instances = config.r;
                            deferred = true;
                          };
                        }
                        // options
                      )
                      (evalSchema { } [
                        {
                          config.schema.host = {
                            options.x = genMerge.mkOption {
                              inherit type;
                              default = [ ];
                            };
                            options.token = genMerge.mkOption {
                              type = t.str;
                              default = "none";
                            };
                            config._identity.keys = [ "name" ];
                          };
                        }
                      ]).host;
                  config.r = {
                    a = { inherit x; };
                    b = { };
                    c = {
                      x = [ a ];
                      token = secret;
                    };
                  };
                }
              )
            ]).config.r;
          r = with' { };
          c = saved { name = "c"; };
          names = map (h: h.name);
          own = builtins.attrNames hosts.a ++ [
            "token"
            "x"
          ];
        in
        [
          # also where the member has a field that its identity leaves out and that cannot be read
          (names (r [ c ]).a.x)
          # the member's own field, read through the reference
          (names (first (r [ c ]).a.x).x)
          (try (r [ b ]).a.x)
          # nothing of the loading stays on an instance
          (builtins.attrNames (r [ "c" ]).a == own)
          (builtins.attrNames (first (r [ c ]).a.x) == own)
          (builtins.attrNames (first (with' { derive = _: { a.x = [ "c" ]; }; } [ ]).a.x) == own)
        ];
      expected = [
        [ "c" ]
        [ "a" ]
        "REFUSED"
        true
        true
        true
      ];
    };

    # a loaded member is not resolved again, which would read what its identity leaves out
    a-loaded-member-is-not-resolved-again = {
      expr =
        (fieldOf { } (tokenHosts [ "name" ] { a.token = secret; }) (only (v: v.name == "a") ref) [ a ])
        .name;
      expected = "a";
    };
    # and passed on by value it is a value like any other, resolved where it arrives
    a-loaded-member-passed-on = {
      expr =
        let
          type = only (_: true) (t.listOf ref);
          loadedOnce = bound type [ a ];
        in
        [
          (map (h: h.name) (bound type loadedOnce))
          (map (h: h.name) (fieldOf { } { b = hosts.a; } type [ loadedOnce ]))
          (first loadedOnce == hosts.a)
          (try (fieldOf { } { b = hosts.b; } type [ loadedOnce ]))
        ];
      expected = [
        [ "a" ]
        [ "a" ]
        true
        "REFUSED"
      ];
    };
    # an instance whose own field is called `__reference' is an instance
    an-instance-is-no-record = {
      expr =
        let
          members = registry { } (kindsOf { options.__reference = opt t.int; } ref).host {
            a.__reference = 1;
          };
        in
        map (type: (first (fieldOf { } members type [ [ members.a ] ])).name) [
          (t.listOf ref)
          (only (_: true) (t.listOf ref))
        ];
      expected = [
        "a"
        "a"
      ];
    };
    # a value of another shape is the type's to refuse
    another-shape = {
      expr = map try [
        (bound (only (_: true) (t.listOf ref)) 5)
        (bound (only (_: true) (t.attrsOf ref)) 5)
        (bound (only (_: true) (t.attrsOf (t.listOf ref))) { x = 5; })
        (bound (only (_: true) (t.listOf (t.attrsOf ref))) [ 5 ])
      ];
      expected = builtins.genList (_: "REFUSED") 4;
    };

    # a union read from a file forces no neighbour, and takes text as text
    a-union-reads-no-neighbour = {
      expr =
        let
          sets = t.either (t.lazyAttrsOf ref) (t.lazyAttrsOf t.str);
          lists = t.either (t.listOf ref) t.int;
        in
        [
          (builtins.attrNames (
            loaded sets {
              good = a;
              z = unread;
            }
          ))
          (builtins.length (
            loaded lists [
              a
              unread
            ]
          ))
          (loaded sets {
            good = "a";
            z = unread;
          }).good
          (loaded (t.either ref t.str) "a")
          (loaded (t.either (t.nullOr (t.listOf ref)) (t.listOf t.str)) [ "a" ])
          (try (loaded lists [ (a // { kind = "vm"; }) ]))
        ];
      expected = [
        [
          "good"
          "z"
        ]
        2
        "a"
        "a"
        [ "a" ]
        "REFUSED"
      ];
    };
    # and where the other branch has a codec of its own, that one reads the text, entry by entry
    a-union-hands-text-to-the-other-codec = {
      expr =
        (
          (mkCodec {
            types.${t.str.name} = {
              encode = v: v;
              decode = v: "<${v}>";
            };
          } (kindsOf { } (t.either (t.listOf ref) (t.listOf t.str))).use).decode
            {
              x = [
                "a"
                "b"
              ];
            }
        ).x;
      expected = [
        "<a>"
        "<b>"
      ];
    };

    a-condition-under-a-null = {
      expr = map try [
        (bound notA { good = a; }).good.name
        (bound notA { good = hosts.a; }).good.name
        (derived notA { } { good = a; }).good.name
        (bound notA { good = b; }).good.name
        (first
          (bound deep {
            good = [
              a
              null
            ];
            cold = unread;
          }).good
        ).name
        (first
          (derived deep { } {
            good = [
              a
              null
            ];
            cold = unread;
          }).good
        ).name
        (first
          (bound deep {
            good = [ b ];
            cold = unread;
          }).good
        ).name
      ];
      expected = [
        "REFUSED"
        "REFUSED"
        "REFUSED"
        "b"
        "REFUSED"
        "REFUSED"
        "b"
      ];
    };
    a-stale-neighbour-stays-unread = {
      expr =
        let
          two = {
            good = [ a ];
            broken = [ stale ];
          };
        in
        [
          (first (derived goodIsA { } two).good).name
          (first (bound lazyLists two).good).name
          (try (bound lazyLists two).broken)
          (builtins.attrNames (fieldOf { } { a = unread; } lazyLists [ two ]))
          (builtins.attrNames (
            derived deep { } {
              good = [ a ];
              cold = unread;
            }
          ))
        ];
      expected = [
        "a"
        "a"
        "REFUSED"
        [
          "broken"
          "good"
        ]
        [
          "cold"
          "good"
        ]
      ];
    };

    an-unsupported-identity-reads-no-value = {
      expr = map try [
        (save
          (tokenHosts [ "token" ] {
            a = {
              name = secret;
              token = secret;
              addr = "A";
            };
          }).a
        )
        (save
          (tokenHosts [ "name" "token" ] {
            a = {
              token = secret;
              addr = "A";
            };
          }).a
        )
      ];
      expected = [
        "REFUSED"
        "REFUSED"
      ];
    };
    other-identities = {
      expr =
        let
          members = {
            a = {
              token = secret;
              addr = "west";
            };
          };
          load = keys: fields: (fieldOf { } (tokenHosts keys members) ref [ (saved fields) ]).name;
        in
        [
          (load [ "addr" ] { addr = "west"; })
          (try (load [ "name" "addr" ] { name = "a"; }))
          (try (
            fieldOf { } {
              x = hosts.a;
              y = hosts.a;
            } ref [ a ]
          ))
          (numbered 2 2.0)
          (numbered 2.0 2)
          (numbered 0 (builtins.fromJSON "-0.0") == 0)
        ];
      expected = [
        "a"
        "REFUSED"
        "REFUSED"
        2
        2.0
        true
      ];
    };

    # A refinement judges the settled value, whole (ADR-0039): one answer, however the value is split.
    a-refinement-judges-the-whole =
      let
        listParts = [
          [
            [ ]
            [
              "a"
              "b"
            ]
          ]
          [
            [
              "a"
              "b"
            ]
            [ ]
          ]
          [
            [ "a" ]
            [ "b" ]
          ]
          [
            [ a ]
            [ b ]
          ]
          [
            [
              "a"
              "b"
            ]
          ]
          # an entry that is switched off is no part of the value
          [
            [
              (lib.mkIf false "a")
              "a"
              "b"
            ]
          ]
        ];
        setParts = [
          [
            { }
            {
              x = "a";
              y = "b";
            }
          ]
          [
            {
              x = "a";
              y = "b";
            }
            { }
          ]
          [
            { x = "a"; }
            { y = "b"; }
          ]
          [
            { x = a; }
            { y = b; }
          ]
          [
            {
              x = "a";
              y = "b";
            }
          ]
          [
            {
              x = "a";
              y = "b";
              z = lib.mkIf false "a";
            }
          ]
        ];
        names =
          v:
          builtins.sort builtins.lessThan (
            map (h: h.name) (if builtins.isList v then v else builtins.attrValues v)
          );
        size = v: builtins.length (if builtins.isList v then v else builtins.attrNames v);
        # outside a registry the reference names its registry itself; it takes no saved reference
        plain =
          type: definitions:
          (genMerge.evalModuleTree { } (
            [ { options.x = opt type; } ] ++ map (x: { config = { inherit x; }; }) definitions
          )).config.x;
        ways = {
          bound-list = {
            parts = listParts;
            of = field;
            type = t.listOf ref;
          };
          bound-nixpkgs-list = {
            parts = listParts;
            of = field;
            type = n.listOf ref;
          };
          bound-attrs = {
            parts = setParts;
            of = field;
            type = t.attrsOf ref;
          };
          bound-lazy-attrs = {
            # a lazy set names an entry without asking whether it is switched on
            parts = lib.init setParts;
            of = field;
            type = t.lazyAttrsOf ref;
          };
          unbound-list = {
            parts = lib.filter (p: p != builtins.elemAt listParts 3) listParts;
            of = plain;
            type = t.listOf (declarationOf hosts);
          };
          unbound-attrs = {
            parts = lib.filter (p: p != builtins.elemAt setParts 3) setParts;
            of = plain;
            type = t.attrsOf (declarationOf hosts);
          };
        };
      in
      {
        expr = builtins.mapAttrs (_: way: {
          needs-two = lib.unique (map (p: try (names (way.of (only (v: size v == 2) way.type) p))) way.parts);
          needs-one = lib.unique (map (p: try (names (way.of (only (v: size v == 1) way.type) p))) way.parts);
        }) ways;
        expected = builtins.mapAttrs (_: _: {
          needs-two = [
            [
              "a"
              "b"
            ]
          ];
          needs-one = [ "REFUSED" ];
        }) ways;
      };
    # one an entry down, and one that a wrapper's `check' joins: that one is nixpkgs', asked of each definition
    a-refinement-of-an-entry-and-an-added-check = {
      expr =
        let
          pair = v: builtins.length v == 2;
          parts = [
            [ "a" ]
            [ "b" ]
          ];
        in
        [
          (builtins.length
            (field (t.attrsOf (only pair (t.listOf ref))) [
              { x = [ ]; }
              {
                x = [
                  "a"
                  "b"
                ];
              }
            ]).x
          )
          (try (field (n.addCheck (t.listOf ref) pair) parts))
          (try (field (only (_: true) (n.addCheck (t.listOf ref) pair)) parts))
        ];
      expected = [
        2
        "REFUSED"
        "REFUSED"
      ];
    };
  };
in
{
  flake.tests.saved-reference-programs = lib.mapAttrs' (name: value: {
    name = "test-${name}";
    inherit value;
  }) cells;
}
