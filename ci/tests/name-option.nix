# WHO DECLARES AN INSTANCE'S `name` OPTION: `nameOption = "schema" | "caller"` on `mkInstanceType` and
# `mkInstanceRegistry`. "schema", the default, keeps Schema's declaration (a string
# defaulting to the attribute key), and an unchanged caller reads what it read before: value, `id_hash`,
# recompute, reference and reflection. "caller" makes Schema declare nothing, so the ordinary nixpkgs
# declaration (`options.name = mkOption { type = str; default = name; }`) composes where it is refused
# beside Schema's. It is an explicit choice, not compatibility: the copied module with no knob is refused
# (A6), lawfully. The wrapper's declaration and the copied one both state a default, and stock nixpkgs refuses
# the same composed set (pinned in `ci/tests-error.nix`, X1). The escape hatch is the knob (B2, 13b).
#
# Every cell runs on both routes, T (`attrsOf (mkInstanceType o kind)`) and R (`mkInstanceRegistry o
# kind`), and the two must agree. `name` stays an identity key in both modes. A caller-owned `name` is
# hashed as the stamp hashes any value, `null` included (it mints `z`), so equal effective identity
# inputs give equal ids (C1). The refusal TEXTS are pinned in `ci/tests-error.nix`
# (`flake.testsError.name-option`); these cells pin values and catchability.
{
  lib,
  genSchema,
  genMerge,
  ...
}:
let
  inherit (genSchema)
    evalSchema
    mkInstanceType
    mkInstanceRegistry
    identityHashForKind
    declarationOf
    mkCodec
    ;
  M = genMerge;
  attempt =
    e:
    let
      r = builtins.tryEval (builtins.deepSeq e e);
    in
    if r.success then { inherit (r) success value; } else { success = false; };
  fails = e: !(attempt e).success;

  schema = evalSchema { } [
    {
      config.schema.host = {
        options.addr = M.mkOption { type = M.types.str; };
      };
      config.schema.service = {
        options.port = M.mkOption {
          type = M.types.int;
          default = 1;
        };
        options.host = M.mkOption { type = declarationOf "host"; };
      };
    }
  ];
  # The kind declaring `name` itself, for B8's kind-module placement.
  schemaNamed = evalSchema { } [
    {
      config.schema.host = {
        options.addr = M.mkOption { type = M.types.str; };
        options.name = M.mkOption { type = M.types.str; };
      };
    }
  ];

  # Unchanged callers' pinned values (row 1 at gen-schema 16ab454, before this option existed).
  id1 = "host:2a443535e3f87f58ced056a772e413fe5c93f6dbddebe4fb64f5a6ca3d04597d";

  # ── consumer modules, written with nixpkgs `lib` as a consumer's module file has them ──
  nm =
    { name, ... }:
    {
      options.name = lib.mkOption {
        type = lib.types.str;
        default = name;
        description = "The instance name (from the attrset key).";
      };
    };
  declOf = type: extra: {
    options.name = lib.mkOption ({ inherit type; } // extra);
  };
  nullable = declOf (lib.types.nullOr lib.types.str) { default = null; };

  caller = extra: {
    nameOption = "caller";
    extraModules = extra;
  };
  plain = extra: { extraModules = extra; };

  hostsOption =
    route: kindValue: o:
    if route == "T" then
      M.mkOption {
        type = M.types.attrsOf (mkInstanceType o kindValue);
        default = { };
      }
    else
      mkInstanceRegistry o kindValue;
  evalHostsOf =
    kindValue: route: o: defs:
    M.evalModuleTree { } [
      {
        options.hosts = hostsOption route kindValue o;
        config.hosts = defs;
      }
    ];
  evalHosts = evalHostsOf schema.host;
  hosts =
    route: o: defs:
    (evalHosts route o defs).config.hosts;
  two = {
    h1.addr = "a";
    h2.addr = "a";
  };
  recompute = identityHashForKind schema.host;
  nameRefl =
    route: o:
    let
      opt = ((evalHosts route o two).options.hosts.type.getSubOptions [ "hosts" ]).name;
    in
    {
      type = opt.type.name;
      description = opt.description or null;
      readOnly = opt.readOnly or false;
      default = opt.default or null;
      hasApply = opt ? apply;
      internal = opt.internal or false;
    };
  # A service reaching h1 by reference, through the bound route.
  refEval = refEvalOf schema;
  # `addr' outside the identity: `name' alone identifies a host, so a codec saves a reference itself.
  schemaByName = evalSchema { } [
    {
      config.schema.host.options.addr = M.mkOption { type = M.types.str; } // {
        identity = false;
      };
      config.schema.service.options.host = M.mkOption { type = declarationOf "host"; };
    }
  ];
  refEvalOf =
    schema: route: o: hostDefs: target:
    let
      ev = M.evalModuleTree { } [
        {
          options.hosts = hostsOption route schema.host o;
          options.services = mkInstanceRegistry { refs.host = ev.config.hosts; } schema.service;
          config.hosts = hostDefs;
          config.services.s1.host = target;
        }
      ];
    in
    ev.config;
  row1 =
    route: o:
    let
      hs = hosts route o two;
      r = refEval route o two "h1";
    in
    {
      h1 = hs.h1.id_hash;
      h2 = hs.h2.id_hash;
      recompute = recompute hs.h1 == hs.h1.id_hash;
      refName = r.services.s1.host.name;
      refSame = r.services.s1.host.id_hash == hs.h1.id_hash;
    };
  digest = t: t.__mint.minted;
  instanceType =
    route: o:
    if route == "T" then
      mkInstanceType o schema.host
    else
      (mkInstanceRegistry o schema.host).type.nestedTypes.elemType;
  codec = mkCodec { } schema.service;

  cellsFor = route: {
    # A1 · an unchanged caller: value, ids, recompute, reference and Schema's declaration as reflected.
    "test-a1-unchanged-caller-${route}" = {
      expr = row1 route { } // {
        refl = nameRefl route { };
        h1name = (hosts route { } two).h1.name;
      };
      expected = {
        h1 = id1;
        h2 = "host:69147abf7073f7d3ca122c006cd1b650b2e1e41f8abfcfb532eeb62cf0f7a438";
        recompute = true;
        refName = "h1";
        refSame = true;
        h1name = "h1";
        refl = {
          type = "string";
          description = null;
          readOnly = false;
          default = "‹name›";
          hasApply = false;
          internal = false;
        };
      };
    };
    # A2 · "schema" written out is the option omitted: the same values and the same instance type, which
    # is the type an unchanged caller minted before this option existed (`unchangedType`), while
    # "caller" mints another type.
    "test-a2-schema-is-omission-${route}" = {
      expr = {
        values = row1 route { nameOption = "schema"; } == row1 route { };
        refl = nameRefl route { nameOption = "schema"; } == nameRefl route { };
        sameType =
          digest (instanceType route { nameOption = "schema"; }) == digest (instanceType route { });
        callerType =
          digest (instanceType route { nameOption = "caller"; }) != digest (instanceType route { });
        unchangedType = digest (instanceType route { });
      };
      expected = {
        values = true;
        refl = true;
        sameType = true;
        callerType = true;
        unchangedType = "type:f89a4af5deb550d8e8e38ab805abbc881bda2b8a07479b60bb42fe6cd1ab4fac";
      };
    };
    # A3 · row 4, two explicit equal names: one id, the equal-explicit-name preimage unchanged.
    "test-a3-equal-explicit-names-collide-${route}" = {
      expr =
        let
          hs = hosts route { } {
            h1 = {
              addr = "a";
              name = "x";
            };
            h2 = {
              addr = "a";
              name = "x";
            };
          };
        in
        {
          collide = hs.h1.id_hash == hs.h2.id_hash;
          h1 = hs.h1.id_hash;
        };
      expected = {
        collide = true;
        h1 = "host:657e2fdac8856ef2b779f64f8edc77d53285c751664e233c00354c7477c73cea";
      };
    };
    # A4 · definitions and type-only declarations beside Schema's declaration.
    "test-a4-beside-schema-${route}" = {
      expr = {
        typeOnly = (hosts route (plain [ (declOf lib.types.str { }) ]) two).h1.id_hash;
        eqOptionDefault =
          (hosts route (plain [ ({ name, ... }: { config.name = lib.mkOptionDefault name; }) ]) two)
          .h1.id_hash;
        divOptionDefault =
          fails
            (hosts route (plain [ { config.name = lib.mkOptionDefault "x"; } ]) two).h1.id_hash;
        applyNoDefault =
          (hosts route (plain [ (declOf lib.types.str { apply = s: "n-" + s; }) ]) two).h1.name;
      };
      expected = {
        typeOnly = id1;
        eqOptionDefault = id1;
        divOptionDefault = true;
        applyNoDefault = "n-h1";
      };
    };
    # A5 · row 8: reading h1 forces no field of h2 or h3, strict and lazy.
    "test-a5-siblings-unforced-${route}" = {
      expr =
        let
          spy = {
            h1.addr = "a";
            h2.addr = throw "SPY-h2-addr";
            h3.addr = throw "SPY-h3-addr";
          };
          read = s: (hosts route { strict = s; } spy).h1.id_hash;
        in
        {
          strict = read true;
          lazy = read false;
          ctl = fails (hosts route { } spy).h2.id_hash;
        };
      expected = {
        strict = id1;
        lazy = id1;
        ctl = true;
      };
    };
    # A6 · 13a, the copied nixpkgs module in an unchanged wrapper: REFUSED. Two declarations state a
    # default, and stock nixpkgs refuses the same composed set; the refusal's text and the stock
    # comparison are X1 in `ci/tests-error.nix`. B2 is the escape hatch serving the same module (13b).
    # Scoped to this case: no other generated key or copied module is decided here.
    "test-a6-copied-module-unchanged-wrapper-refused-${route}" = {
      expr = fails (hosts route (plain [ nm ]) two).h1.id_hash;
      expected = true;
    };

    # B1 · the knob and the nixpkgs declaration: ids, recompute and reference are A1's; the reflected
    # declaration is the caller's.
    "test-b1-caller-declaration-${route}" = {
      expr = row1 route (caller [ nm ]) // {
        refl = nameRefl route (caller [ nm ]);
        h1name = (hosts route (caller [ nm ]) two).h1.name;
      };
      expected = (cellsFor route)."test-a1-unchanged-caller-${route}".expected // {
        refl = {
          type = "str";
          description = "The instance name (from the attrset key).";
          readOnly = false;
          default = "‹name›";
          hasApply = false;
          internal = false;
        };
      };
    };
    # B2 · 13b, the copied module with one knob: served, at the unchanged id.
    "test-b2-copied-module-with-knob-${route}" = {
      expr = (hosts route (caller [ nm ]) two).h1.id_hash;
      expected = id1;
    };
    # B3 · two caller declarations both stating `default`, equal or not: refused, as nixpkgs refuses.
    "test-b3-two-caller-defaults-refused-${route}" = {
      expr = {
        equal =
          fails
            (hosts route (caller [
              nm
              nm
            ]) two).h1.id_hash;
        divergent =
          fails
            (hosts route (caller [
              nm
              (declOf lib.types.str { default = "x"; })
            ]) two).h1.id_hash;
      };
      expected = {
        equal = true;
        divergent = true;
      };
    };
    # B4 · a caller declaration beside a type-only declaration and beside mkOptionDefault definitions.
    "test-b4-caller-declaration-merges-${route}" = {
      expr = {
        typeOnly =
          (hosts route (caller [
            nm
            (declOf lib.types.str { })
          ]) two).h1.id_hash;
        eqOptionDefault =
          (hosts route (caller [
            nm
            ({ name, ... }: { config.name = lib.mkOptionDefault name; })
          ]) two).h1.id_hash;
        divOptionDefault =
          fails
            (hosts route (caller [
              nm
              { config.name = lib.mkOptionDefault "x"; }
            ]) two).h1.id_hash;
      };
      expected = {
        typeOnly = id1;
        eqOptionDefault = id1;
        divOptionDefault = true;
      };
    };
    # B5 · the caller's readOnly and apply are the caller's.
    "test-b5-caller-readonly-apply-${route}" = {
      expr = {
        readOnly =
          (hosts route (caller [
            (
              { name, ... }:
              declOf lib.types.str {
                readOnly = true;
                default = name;
              }
            )
          ]) two).h1.id_hash;
        readOnlyDefined =
          fails
            (hosts route
              (caller [
                (
                  { name, ... }:
                  declOf lib.types.str {
                    readOnly = true;
                    default = name;
                  }
                )
              ])
              {
                h1 = {
                  addr = "a";
                  name = "x";
                };
              }
            ).h1.name;
        apply =
          (hosts route (caller [
            (
              { name, ... }:
              declOf lib.types.str {
                apply = s: "n-" + s;
                default = name;
              }
            )
          ]) two).h1.name;
      };
      expected = {
        readOnly = id1;
        readOnlyDefined = true;
        apply = "n-h1";
      };
    };
    # B6 · the knob and no declaration: `id_hash` refused by name, catchably; the rest of the instance
    # reads, and `name` is absent, as in nixpkgs.
    "test-b6-caller-no-declaration-${route}" = {
      expr =
        let
          h1 = (hosts route (caller [ ]) two).h1;
        in
        {
          idRefused = fails h1.id_hash;
          addr = h1.addr;
          hasName = h1 ? name;
        };
      expected = {
        idRefused = true;
        addr = "a";
        hasName = false;
      };
    };
    # B7 · B6 with `_identity.keys = [ "addr" ]`: mints over `addr` alone, the id a schema-owned instance
    # pinning the same keys mints, so `name` is never read.
    "test-b7-caller-no-declaration-explicit-keys-${route}" = {
      expr =
        let
          pin = {
            h1 = {
              addr = "a";
              _identity.keys = [ "addr" ];
            };
            h2 = {
              addr = "a";
              _identity.keys = [ "addr" ];
            };
          };
          hs = hosts route (caller [ ]) pin;
        in
        {
          sameAsSchema = hs.h1.id_hash == (hosts route { } pin).h1.id_hash;
          collide = hs.h1.id_hash == hs.h2.id_hash;
          notRow1 = hs.h1.id_hash != id1;
        };
      expected = {
        sameAsSchema = true;
        collide = true;
        notRow1 = true;
      };
    };
    # B8 · the caller's declaration may sit in the kind, in `extraModules`, or in one instance's own
    # definition module (a function module: an attrset definition is config shorthand, as in nixpkgs).
    # Each is the only declaration. Two comparisons hold for the kind placement: (i) the same kind
    # gives the same id in both ownership modes (`kindId`); (ii) a kind that adds a `name` declaration
    # is another kind (its declarations are in its mark), so it gets an expected different id
    # (`kindIsAnotherKind`, and the literal `kindPlacedId`). The original prediction, id = row 1's
    # (2a44…) for the kind placement, FAILED and stays recorded as failed.
    "test-b8-declaration-placements-${route}" = {
      expr =
        let
          kindPlaced =
            (evalHostsOf schemaNamed.host route (caller [
              ({ name, ... }: { config.name = lib.mkDefault name; })
            ]) two).config.hosts.h1;
        in
        {
          kindName = kindPlaced.name;
          kindId = kindPlaced.id_hash == (evalHostsOf schemaNamed.host route { } two).config.hosts.h1.id_hash;
          kindIsAnotherKind = kindPlaced.id_hash != id1;
          kindPlacedId = kindPlaced.id_hash;
          extraModules = (hosts route (caller [ nm ]) two).h1.id_hash;
          definition =
            (hosts route (caller [ ]) {
              h1 =
                { ... }:
                {
                  imports = [ nm ];
                  config.addr = "a";
                };
            }).h1.id_hash;
        };
      expected = {
        kindName = "h1";
        kindId = true;
        kindIsAnotherKind = true;
        kindPlacedId = "host:5f39f7fdea2f48d14392078d624548fa6d039a39cfb18ca9bf3eea1ecdab89f1";
        extraModules = id1;
        definition = id1;
      };
    };
    # B9 · an unknown value is refused at the options step, catchably, the kind never supplied; the
    # control answers.
    "test-b9-unknown-value-refused-${route}" = {
      expr =
        let
          door = if route == "T" then mkInstanceType else mkInstanceRegistry;
        in
        {
          capitalised = fails (door {
            nameOption = "Caller";
          });
          bool = fails (door {
            nameOption = true;
          });
          caller =
            builtins.isFunction (door {
              nameOption = "caller";
            })
            || builtins.isAttrs (door {
              nameOption = "caller";
            });
          schema =
            builtins.isFunction (door {
              nameOption = "schema";
            })
            || builtins.isAttrs (door {
              nameOption = "schema";
            });
        };
      expected = {
        capitalised = true;
        bool = true;
        caller = true;
        schema = true;
      };
    };

    # C1 · a caller `name` typed `nullOr str`, defaulting to null: it reads null and mints (`z`), and two
    # such instances with equal keys share one id, the row-4 class. Documented, not refused.
    "test-c1-null-name-mints-and-collides-${route}" = {
      expr =
        let
          hs = hosts route (caller [ nullable ]) two;
        in
        {
          name = hs.h1.name;
          collide = hs.h1.id_hash == hs.h2.id_hash;
          notRow1 = hs.h1.id_hash != id1;
          h1 = hs.h1.id_hash;
        };
      expected = {
        name = null;
        collide = true;
        notRow1 = true;
        h1 = "host:4b032fc37a1aed74fb63ef04951ef00a9740d20fffba41484b126a217372f04e";
      };
    };
    # C2 · the recompute agrees with C1's stamp.
    "test-c2-null-name-recompute-${route}" = {
      expr =
        let
          h1 = (hosts route (caller [ nullable ]) two).h1;
        in
        recompute h1 == h1.id_hash;
      expected = true;
    };
    # C3 · C1's h1 given BY VALUE to a reference: refused by the resolver's locate rule (a declaration
    # carries a string `name`), catchably; the control, a string-named value, resolves.
    "test-c3-null-name-by-value-refused-${route}" = {
      expr = {
        refused =
          fails
            (refEval route (caller [ nullable ]) two (hosts route (caller [ nullable ]) two).h1)
            .services.s1.host.addr;
        control = (refEval route { } two (hosts route { } two).h1).services.s1.host.name;
      };
      expected = {
        refused = true;
        control = "h1";
      };
    };
    # C4 · C1's h1 named BY IDENTIFIER: served, and the referent's stamp is C1's.
    "test-c4-null-name-by-identifier-${route}" = {
      expr =
        let
          r = refEval route (caller [ nullable ]) two "h1";
        in
        r.services.s1.host.id_hash == r.hosts.h1.id_hash && r.services.s1.host.name == null;
      expected = true;
    };
    # C5 · C1 pinning `_identity.keys = [ "addr" ]`: mints over `addr`, and a throwing `name` definition
    # is never forced.
    "test-c5-null-name-explicit-keys-unforced-${route}" = {
      expr =
        let
          hs = hosts route (caller [ nullable ]) {
            h1 = {
              addr = "a";
              name = throw "SPY-name";
              _identity.keys = [ "addr" ];
            };
          };
        in
        hs.h1.id_hash == (hosts route { } {
          h1 = {
            addr = "a";
            _identity.keys = [ "addr" ];
          };
        }).h1.id_hash;
      expected = true;
    };
    # C7 · the recompute on B6's instance (no `name`) answers null, "not this kind", unchanged.
    "test-c7-recompute-absent-name-is-null-${route}" = {
      expr = recompute (hosts route (caller [ ]) two).h1;
      expected = null;
    };

    # D1 · a caller type admitting ints: `1` and `"1"` mint two ids; two `1` collide.
    "test-d1-int-and-string-names-differ-${route}" = {
      expr =
        let
          hs = hosts route (caller [ (declOf (lib.types.either lib.types.str lib.types.int) { }) ]) {
            h1 = {
              addr = "a";
              name = 1;
            };
            h2 = {
              addr = "a";
              name = "1";
            };
            h3 = {
              addr = "a";
              name = 1;
            };
          };
        in
        {
          differ = hs.h1.id_hash != hs.h2.id_hash;
          collide = hs.h1.id_hash == hs.h3.id_hash;
          recompute = recompute hs.h1 == hs.h1.id_hash;
        };
      expected = {
        differ = true;
        collide = true;
        recompute = true;
      };
    };
    # D2 · an attrset `name` mints; equal sets collide.
    "test-d2-attrset-name-mints-${route}" = {
      expr =
        let
          hs = hosts route (caller [ (declOf lib.types.attrs { }) ]) {
            h1 = {
              addr = "a";
              name = {
                a = 1;
              };
            };
            h2 = {
              addr = "a";
              name = {
                a = 1;
              };
            };
          };
        in
        {
          collide = hs.h1.id_hash == hs.h2.id_hash;
          recompute = recompute hs.h1 == hs.h1.id_hash;
        };
      expected = {
        collide = true;
        recompute = true;
      };
    };
    # D3 · a `name` holding a function is refused, catchably, at the stamp and at the recompute (the
    # mint's own refusal; its text is pinned in tests-error).
    "test-d3-function-name-refused-${route}" = {
      expr =
        let
          h1 =
            (hosts route (caller [ (declOf lib.types.anything { }) ]) {
              h1 = {
                addr = "a";
                name = {
                  f = x: x;
                };
              };
            }).h1;
        in
        {
          stamp = fails h1.id_hash;
          recompute = fails (recompute h1);
        };
      expected = {
        stamp = true;
        recompute = true;
      };
    };
    # D4 · an int-named instance BY VALUE in a reference: refused by the locate rule, catchably.
    "test-d4-int-name-by-value-refused-${route}" = {
      expr =
        let
          o = caller [ (declOf (lib.types.either lib.types.str lib.types.int) { }) ];
          defs = {
            h1 = {
              addr = "a";
              name = 1;
            };
          };
        in
        fails (refEval route o defs (hosts route o defs).h1).services.s1.host.addr;
      expected = true;
    };
    # D5 · `name` declared with no default and never defined: refused at the stamp and the recompute
    # (gen-merge's own "used but not defined"); Schema supplies no hidden value.
    "test-d5-declared-undefined-refused-${route}" = {
      expr =
        let
          h1 = (hosts route (caller [ (declOf lib.types.str { }) ]) two).h1;
        in
        {
          stamp = fails h1.id_hash;
          recompute = fails (recompute h1);
          addr = h1.addr;
        };
      expected = {
        stamp = true;
        recompute = true;
        addr = "a";
      };
    };

    # E2 · a reference to a caller-mode instance with a string `name` is saved under that string.
    "test-e2-codec-caller-string-name-${route}" = {
      expr =
        ((mkCodec { } schemaByName.service).encode
          (refEvalOf schemaByName route (caller [ nm ]) two "h1").services.s1
        ).host.fields;
      expected.name = "h1";
    };
    # E3/E4 · a referent whose `name` is not a string, or absent, is refused at encode, catchably.
    "test-e3-codec-non-string-name-refused-${route}" = {
      expr = {
        null = fails (codec.encode (refEval route (caller [ nullable ]) two "h1").services.s1);
        absent = fails (codec.encode (refEval route (caller [ ]) two "h1").services.s1);
      };
      expected = {
        null = true;
        absent = true;
      };
    };
    # E5 · serialising a caller-mode instance omits `name`, as for a schema-owned one, including where
    # the caller declares `name` in the kind itself (a kind option, excluded as a built-in internal).
    "test-e5-codec-omits-name-${route}" = {
      expr =
        let
          hc = mkCodec { } schema.host;
          kindPlaced =
            (evalHostsOf schemaNamed.host route (caller [
              ({ name, ... }: { config.name = lib.mkDefault name; })
            ]) two).config.hosts.h1;
        in
        {
          caller = (hc.encode (hosts route (caller [ nm ]) two).h1) ? name;
          schema = (hc.encode (hosts route { } two).h1) ? name;
          kindPlaced = ((mkCodec { } schemaNamed.host).encode kindPlaced) ? name;
          kindPlacedAddr = ((mkCodec { } schemaNamed.host).encode kindPlaced).addr;
        };
      expected = {
        caller = false;
        schema = false;
        kindPlaced = false;
        kindPlacedAddr = "a";
      };
    };
  };
in
{
  flake.tests.name-option =
    cellsFor "T"
    // cellsFor "R"
    // {
      # C6 · a DIRECT `mkIdentityModule` caller declaring `name` as `nullOr str`, null: mints (`z`), the id
      # it minted before this option existed, which is C1's.
      test-c6-direct-null-name-mints = {
        expr =
          (M.evalModuleTree { } [
            (genSchema.mkIdentityModule schema.host (genSchema.identityKeysForKind { } schema.host))
            {
              options.name = lib.mkOption {
                type = lib.types.nullOr lib.types.str;
                default = null;
              };
              options.addr = M.mkOption {
                type = M.types.str;
                default = "a";
              };
            }
          ]).config.id_hash;
        expected = "host:4b032fc37a1aed74fb63ef04951ef00a9740d20fffba41484b126a217372f04e";
      };
    };
}
