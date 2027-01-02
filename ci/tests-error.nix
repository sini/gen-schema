# THE SECOND TEST OUTPUT — cells whose subject is WHICH refusal fired, not that one did.
#
# `builtins.tryEval` answers `{ success = false; value = false; }` and discards the message, so every
# `.success == false` cell under ./tests pins that a refusal happened and nothing about what it said.
# Both cells below exist because a message that misdiagnoses passes such a cell perfectly: the
# `_identity.keys` refusal spent this build's first round telling a caller that a declared option was
# undeclared, and the Q4 cell that covers that input stayed green throughout.
#
# ★ WHY A SECOND OUTPUT RATHER THAN A SECOND SUITE. `gen-harness.lib.mkCi` builds `checks.default`
# from an asserter that evaluates `t.expr == t.expected` UNCONDITIONALLY and quantifies over
# `config.flake.tests` and nothing else. A cell with no `expected` and a throwing `expr` therefore
# CRASHES that batch gate rather than failing it. Hosting these on `flake.testsError` puts them
# outside the asserter's quantifier while keeping them live on the nix-unit path — the wiring
# gen-merge and gen-memo already carry, reached through `mkCi`'s `extraModules`.
#
#   nix-unit --flake ./ci#tests        # the suites
#   nix-unit --flake ./ci#testsError   # these cells
{
  lib,
  genSchema,
  genMerge,
  genAlgebra,
  genIdentity,
  genGraph,
  genTypes,
  prelude,
  ...
}:
let
  # gen-prelude's refusal text, composed with this library's own literal door, field and accepted
  # set: every assertion kept, none of gen-prelude's wording copied.
  inherit (prelude) refusals escapeRegex;
  inherit (genSchema)
    mkIdentityModule
    identityKeysForKind
    evalSchema
    mkSchemaOption
    mkSchemaEntryType
    mkFieldValidator
    mkMixin
    mkInstanceRegistry
    ;

  # An `mkType` whose result publishes no collections and whose functor ignores `self`.
  bareMkType =
    { defs, ... }:
    {
      __functor =
        _:
        { ... }:
        {
          imports = map (d: d.value) defs;
        };
    };
  # A plain tree: the schema option declared in the caller's own module pass (den v1's shape).
  plainTreeWith =
    schemaOption: modules:
    (genMerge.evalModuleTree { } ([ { options.schema = schemaOption; } ] ++ modules)).config.schema;
  plainTree = plainTreeWith (mkSchemaOption { });
  # A kind graph, name -> parents, each kind declaring its own option `o_<name>`: the parents
  # declared, or written as kind values in `imports`, which is refused.
  declaredKinds = g: [
    {
      config.schema = builtins.mapAttrs (n: ps: {
        inherits = ps;
        options."o_${n}" = genMerge.mkOption { type = genMerge.types.str; };
      }) g;
    }
  ];
  spelledKinds = g: [
    (
      { config, ... }:
      {
        config.schema = builtins.mapAttrs (n: ps: {
          imports = map (p: config.schema.${p}) ps;
          options."o_${n}" = genMerge.mkOption { type = genMerge.types.str; };
        }) g;
      }
    )
  ];
  # `a` declares `b`; `b` holds `a`'s kind value in `imports`
  mixedCycle = [
    (
      { config, ... }:
      {
        config.schema.a.inherits = [ "b" ];
        config.schema.b.imports = [ config.schema.a ];
      }
    )
  ];

  # The door table door-checks.nix also reads, for the doors' own valid fixtures — the message
  # goldens below apply the same rows' violations, so a row edited there cannot drift from what is
  # pinned here.
  doors = import ./doors.nix { inherit genSchema genMerge; };

  # A kind value the way a caller actually gets one, for the kind-mark cells below.
  markedHostKind =
    (genMerge.evalModuleTree { } [
      { options.schema = mkSchemaOption { }; }
      { config.schema.host.options.role = genMerge.mkOption { type = genMerge.types.str; }; }
    ]).config.schema.host;

  # A kind declaring one primitive identity key and one option that is DECLARED but not an identity
  # key. `tags` is the input P3 was measured on: it is declared, so "is not declared" was a lie.
  hostModules = [
    {
      options.name = genMerge.mkOption { type = genMerge.types.str; };
      options.role = genMerge.mkOption { type = genMerge.types.str; };
      options.tags = genMerge.mkOption {
        type = genMerge.types.listOf genMerge.types.str;
        default = [ ];
      };
    }
    {
      config.name = "igloo";
      config.role = "web";
    }
  ];

  # The door takes the KIND DECLARATION: the head of `hostModules` is declared as the kind `host`
  # through `evalSchema`, and the tail is the instance's definitions (ci/tests/identity-hash.nix).
  kindOfModules = decl: (evalSchema { } [ { config.schema.host = decl; } ]).host;
  identityEval =
    modules: extra:
    let
      kindValue = kindOfModules (builtins.head modules);
    in
    genMerge.evalModuleTree { } (
      [ (mkIdentityModule kindValue (identityKeysForKind { } kindValue)) ] ++ modules ++ extra
    );

  keysNaming = k: (identityEval hostModules [ { config._identity.keys = [ k ]; } ]).config.id_hash;

  # The same door handed a NAME. `stamp` forces `id_hash`; `keys` reads only `_identity.keys`,
  # which never reaches the stamp — the shape on which a door refusing only at the stamp would
  # admit the name silently.
  byName =
    (genMerge.evalModuleTree { } ([ (mkIdentityModule "host" [ "name" ]) ] ++ hostModules)).config;

  # A kind reached through `mkSchemaOption`'s own construction, for the declaration-key cells below.
  # Going through the published option is what makes those cells measure the guard's PLACEMENT
  # inside `mkSchemaEntryType`'s merge rather than a predicate a test wrapped from outside.
  kindOf =
    args: decl:
    (genMerge.evalModuleTree { } [
      { options.schema = mkSchemaOption args; }
      { config.schema.host = decl; }
    ]).config.schema.host;

  strOpt = genMerge.mkOption {
    type = genMerge.types.str;
    default = "none";
  };

  # The collection-key collision needs an INSTANCE plane as well as a kind plane:
  # its severe half is that the shadow MOVES `id_hash` — a different node under ADR-0016 ruling 5 —
  # and only a minted instance shows that.
  instanceOf =
    args: decl:
    (genMerge.evalModuleTree { } [
      {
        options.hosts = mkInstanceRegistry { } (kindOf args decl);
        config.hosts.h1 = {
          name = "h1";
        };
      }
    ]).config.hosts.h1;

  # A control forced WHOLE inside its own `tryEval`. `tryEval` alone stops at WHNF, so a list whose
  # ELEMENT throws escapes the wrapper and the throw then lands outside the `assert` — where the
  # cell's `expectedError` pattern can match it and a refuse-everything implementation scores green.
  forced = v: builtins.tryEval (builtins.deepSeq v v);

  # A refined port option, and one instance's `myPort` under a kind declared as
  # `decl` — the instance plane is where a refinement contract is enforced or silently is not.
  portOpt = genMerge.mkOption {
    type = genSchema.refined genMerge.types.int genSchema.refinements.tcpPort;
  };
  portOf =
    decl: port:
    (genMerge.evalModuleTree { } [
      { options.hosts = mkInstanceRegistry { } (kindOf { } decl); }
      { config.hosts.a.myPort = port; }
    ]).config.hosts.a.myPort;
  boundEntry =
    name: loc:
    "The bound '${name}' was declared at `${loc}'. Bind the registry that declares it or write the key \"${name}\" to select the bound entry";
  editedMember =
    door: name: loc:
    "${door}: declaration '${name}' declared at `${loc}' is not a member of the registry. "
    + "It was declared there, but an identity field is not the entry's: the value was edited, or `derive` changed the entry. Write the key ${builtins.toJSON name} to select the bound entry";
  misplaced =
    door: name: from: to:
    "${door}: declaration '${name}' declared at `${from}' is not a member of the registry. ${boundEntry name to}";
  missingPlace =
    door: name: loc: keys:
    refusals.unregisteredDeclaration (
      "${door}: missing declaration place for '${name}'. "
      + (
        if loc == null then
          "Bind the registry that declares it or write an available key (available: ${builtins.concatStringsSep ", " keys})"
        else
          boundEntry name loc
      )
    ) name keys;

in
{
  flake.testsError.deferred-target =
    let
      inherit (import ./test-fixtures/deferred-target.nix { inherit genSchema genMerge; }) read;
      wrong = opts: {
        expr = (read opts).outside;
        expectedError = {
          type = "ThrownError";
          msg =
            "^"
            + escapeRegex "gen-schema: ref field 'x' on kind 'a' refers to kind 'b': ownRefs.x resolves in the registry itself; bind the other registry directly: refs.x = <registry>";
        };
      };
    in
    {
      test-key = wrong { };
      test-value = wrong { form = "value"; };
      test-saved = wrong { form = "saved"; };
      test-before-hook = wrong { hooked = true; };
      # the old spelling is refused, with the two bindings it stood for, before the registry it names is read
      test-old-spelling = {
        expr =
          (read {
            old = true;
            supply = _: throw "UNREAD";
          }).outside;
        expectedError = {
          type = "ThrownError";
          msg =
            "^"
            + escapeRegex "gen-schema: mkInstanceRegistry: refs.x is bound with `deferred = true', which is not a binding. If the field refers to this registry itself: ownRefs.x = { } (with its `coerce', if it has one). If it refers to another registry: refs.x = <registry>, or { instances = <registry>; coerce = default: value: …; }";
        };
      };
    };

  # What `ownRefs` says where it refuses. ./tests/own-refs.nix holds that each refusal is catchable.
  flake.testsError.own-refs =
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
      says = o: msg: {
        expr =
          (genMerge.evalModuleTree { } [
            {
              options.r = genSchema.mkInstanceRegistry o kind;
              config.r.m.peer = null;
            }
          ]).config.r.m.peer;
        expectedError = {
          type = "ThrownError";
          msg = "^" + escapeRegex "gen-schema: mkInstanceRegistry: ${msg}" + "$";
        };
      };
      onlyHook = "ownRefs.peer resolves in this registry itself and takes only a `coerce' hook: ownRefs.peer = { }. Bind another registry directly: refs.peer = <registry>";
    in
    {
      test-not-a-set =
        says
          {
            ownRefs = null;
          }
          "`ownRefs' is of type `null', not a set of the fields that refer to this registry itself: ownRefs.<field> = { }";
      test-a-registry-is-no-own-reference = says { ownRefs.peer.m = { }; } onlyHook;
      test-a-misspelt-key = says { ownRefs.peer.corce = x: x; } onlyHook;
      test-a-hook-that-is-none =
        says { ownRefs.peer.coerce = 3; }
          "ownRefs.peer.coerce is a value of type `int', not a hook. Bind another registry directly: refs.peer = <registry>";
      test-one-field-in-both =
        says
          {
            ownRefs.peer = { };
            refs.peer = { };
          }
          "'peer' is bound in `refs' and in `ownRefs'; a field refers to this registry itself (`ownRefs') or to another (`refs')";
      test-no-such-field = says {
        ownRefs = {
          peer = { };
          pier = { };
        };
      } "ownRefs.pier does not match any ref field on kind 'node'";
    };

  # evalSchema's refusals. They are here rather
  # than under ./tests for the same reason the identity cells are: `tryEval` discards the message,
  # and WHICH refusal fired is the subject.
  flake.testsError.schema-inheritance-refusals = {
    # An inheritance cycle refuses by NAME, where HEAD's `imports` idiom diverges into an
    # uncatchable `stack overflow; max-call-depth exceeded`. A kind may inherit only kinds strictly
    # earlier in the name graph (ruling 7 by analogy), and the substrate refuses by name.
    test-cycle-refuses-by-name = {
      expr = evalSchema { } [
        {
          config.schema.a.inherits = [ "b" ];
          config.schema.b.inherits = [ "a" ];
        }
      ];
      expectedError = {
        type = "ThrownError";
        msg = "^gen-schema: inheritance cycle among kinds \\[a b\\] — a kind may inherit only kinds resolved in a strictly earlier pass$";
      };
    };

    # On a plain tree a declared `inherits` desugars onto the import of the parent's
    # applied functor, so a parent nothing declares has nothing to import and is refused by
    # `evalSchema`'s own words, where the parent's options would be read and on the edge view.
    test-plain-undeclared-parent-refuses-by-name = {
      expr = (plainTree [ { config.schema.derived.inherits = [ "nosuch" ]; } ]).derived.options;
      expectedError = {
        type = "ThrownError";
        msg = "^gen-schema: kind 'derived' inherits 'nosuch' which is not a declared kind$";
      };
    };
    test-plain-undeclared-parent-refuses-the-edge-view = {
      expr = (plainTree [ { config.schema.derived.inherits = [ "nosuch" ]; } ])._edges;
      expectedError = {
        type = "ThrownError";
        msg = "^gen-schema: kind 'derived' inherits 'nosuch' which is not a declared kind$";
      };
    };

    # An entry type built OUTSIDE a kind tree has no tree to read a declared parent off, so the
    # parent is refused by name rather than dropped.
    test-treeless-entry-refuses-by-name = {
      expr =
        (genMerge.evalModuleTree { } [
          {
            options.kinds = genMerge.mkOption {
              type = genMerge.types.lazyAttrsOf (mkSchemaEntryType { });
            };
            config.kinds.base = { };
            config.kinds.derived.inherits = [ "base" ];
          }
        ]).config.kinds.derived.options;
      expectedError = {
        type = "ThrownError";
        msg = "^gen-schema: kind 'derived' inherits 'base', but nothing resolved it: this entry type was built outside a kind tree, so there is no parent to read. Declare the kind through `mkSchemaOption` or `evalSchema`$";
      };
    };

    # An `mkType` kind whose result publishes no collections still carries its
    # `parent`, so an undeclared one is refused by the topology instead of reading as no parent.
    test-mktype-undeclared-parent-refuses-by-name = {
      expr =
        (genMerge.evalModuleTree { } [
          {
            options.schema = mkSchemaOption { mkType = bareMkType; };
            config.schema.user.parent = "nosuch";
          }
        ]).config.schema._topology.user;
      expectedError = {
        type = "ThrownError";
        msg = "^gen-schema: kind 'user' declares parent 'nosuch' which is not a declared kind$";
      };
    };

    # A parent name nothing declares refuses by name too, and names both ends of the edge.
    test-unknown-parent-refuses-by-name = {
      expr = evalSchema { } [ { config.schema.derived.inherits = [ "nosuch" ]; } ];
      expectedError = {
        type = "ThrownError";
        msg = "^gen-schema: kind 'derived' inherits 'nosuch' which is not a declared kind$";
      };
    };

    # C10's GREEN arm. At HEAD a consumer's own config knob selects which options a kind declares
    # (both arms driven in ci/tests/schema-inheritance.nix, so the capability is shown to have
    # existed). In the pass the consumer's option set is not in the tree at all, so the read has
    # nothing to resolve — the knob is not refused, it is INEXPRESSIBLE.
    test-consumer-config-cannot-decide-a-kind = {
      expr =
        (evalSchema { } [
          (
            { config, ... }:
            {
              config.schema.base =
                if config.knob then
                  { options.hem = genMerge.mkOption { type = genMerge.types.str; }; }
                else
                  { options.selvage = genMerge.mkOption { type = genMerge.types.str; }; };
            }
          )
        ]).base;
      expectedError = {
        type = "EvalError";
        msg = "attribute 'knob' missing";
      };
    };
  };

  # A KIND VALUE IN A KIND ENTRY'S `imports` IS REFUSED BY NAME: a kind names its
  # parents in `inherits`. The walk reaches a kind value at any depth of attrset modules and through
  # imported files; the refusal fires where `inherits` is read and at every composed read, so a cycle
  # written that way meets it before any recursion. Each cell's control is the same tree with the
  # parent declared in `inherits`, which composes.
  flake.testsError.kind-value-in-imports-refusals =
    let
      refuses = kind: values: {
        type = "ThrownError";
        msg = "^gen-schema: kind '${kind}': its `imports` carries the kind value ${values}, and a kind names its parents in `inherits`: declare the parent there \\(its name for a kind of this tree, the kind value for one of another\\), never in `imports`$";
      };
      composes =
        t:
        let
          r = builtins.tryEval (builtins.attrNames t.derived.options);
        in
        r.success
        &&
          r.value == [
            "o_base"
            "o_derived"
          ];
      base.config.schema.base.options.o_base = genMerge.mkOption { type = genMerge.types.str; };
      derivedWith = up: {
        config.schema.derived = up // {
          options.o_derived = genMerge.mkOption { type = genMerge.types.str; };
        };
      };
      declared = plainTree [
        base
        (derivedWith { inherits = [ "base" ]; })
      ];
      spelled = plainTree [
        base
        ({ config, ... }: derivedWith { imports = [ config.schema.base ]; })
      ];
      foreign = (plainTree [ base ]).base;
      viaFiles = files: (plainTree [ { config.schema.derived.imports = files; } ]).derived.options;
    in
    {
      test-a-same-tree-kind-value-is-refused-at-its-options = {
        expr =
          assert composes declared;
          spelled.derived.options;
        expectedError = refuses "derived" "'base'";
      };
      test-a-same-tree-kind-value-is-refused-where-inherits-is-read = {
        expr =
          assert composes declared;
          spelled.derived.inherits;
        expectedError = refuses "derived" "'base'";
      };
      test-a-same-tree-kind-value-is-refused-at-its-mark = {
        expr =
          assert composes declared;
          spelled.derived.__mint.minted;
        expectedError = refuses "derived" "'base'";
      };
      test-a-same-tree-kind-value-is-refused-under-evalSchema = {
        expr =
          assert composes (
            evalSchema { } [
              base
              (derivedWith { inherits = [ "base" ]; })
            ]
          );
          evalSchema { } [
            base
            ({ config, ... }: derivedWith { imports = [ config.schema.base ]; })
          ];
        expectedError = refuses "derived" "'base'";
      };
      test-a-foreign-kind-value-is-refused = {
        expr =
          assert composes (plainTree [ (derivedWith { inherits = [ foreign ]; }) ]);
          (plainTree [ (derivedWith { imports = [ foreign ]; }) ]).derived.options;
        expectedError = refuses "derived" "'base'";
      };
      # the walk: a nested attrset module, a kind two files down, a path member, a diamond of files
      test-a-kind-value-in-a-nested-module-is-refused = {
        expr =
          (plainTree [
            base
            ({ config, ... }: derivedWith { imports = [ { imports = [ config.schema.base ]; } ]; })
          ]).derived.options;
        expectedError = refuses "derived" "'base'";
      };
      test-a-kind-value-two-files-down-is-refused = {
        expr = viaFiles [ ./test-fixtures/kind-value-imports/nested-kind-top.nix ];
        expectedError = refuses "derived" "'base'";
      };
      test-a-kind-value-as-a-path-member-is-refused = {
        expr = viaFiles [ (builtins.toFile "kind-path.nix" ''{ kind = "base"; __mint.minted = "m"; }'') ];
        expectedError = refuses "derived" "'base'";
      };
      test-a-diamond-of-files-names-the-kind-once = {
        expr = viaFiles [
          ./test-fixtures/kind-value-imports/diamond-left.nix
          ./test-fixtures/kind-value-imports/diamond-right.nix
        ];
        expectedError = refuses "derived" "'base'";
      };
      # a cycle written as kind values in `imports` meets the refusal, never a recursion
      test-a-spelled-2-cycle-is-refused = {
        expr =
          (plainTree (spelledKinds {
            a = [ "b" ];
            b = [ "a" ];
          })).a.options;
        expectedError = refuses "a" "'b'";
      };
      test-a-spelled-self-cycle-is-refused = {
        expr =
          (plainTree (spelledKinds {
            a = [ "a" ];
          })).a.options;
        expectedError = refuses "a" "'a'";
      };
      test-a-spelled-3-cycle-is-refused = {
        expr =
          (plainTree (spelledKinds {
            a = [ "b" ];
            b = [ "c" ];
            c = [ "a" ];
          })).a.options;
        expectedError = refuses "a" "'b'";
      };
      test-a-spelled-cycle-is-refused-under-evalSchema = {
        expr = evalSchema { } (spelledKinds {
          a = [ "b" ];
          b = [ "a" ];
        });
        expectedError = refuses "a" "'b'";
      };
      # one edge declared, one in `imports`, read from either end: the `imports` end is named
      test-a-mixed-cycle-from-the-declaring-end-is-refused = {
        expr = (plainTree mixedCycle).a.options;
        expectedError = refuses "b" "'a'";
      };
      test-a-mixed-cycle-from-the-imports-end-is-refused = {
        expr = (plainTree mixedCycle).b.options;
        expectedError = refuses "b" "'a'";
      };
    };

  # THE INHERITANCE-CYCLE REFUSAL ON A PLAIN TREE (ruled 2026-09-30): a kind that
  # reaches itself through its declared parents (`inherits`, desugared onto the import) is refused by
  # name in `evalSchema`'s wording, where the module system would otherwise recurse uncatchably. The members are named in
  # sorted order (`evalSchema`'s bracket, whichever member is read), with the path from the kind read.
  flake.testsError.plain-inheritance-cycle-refusals =
    let
      msg =
        members: path: kind:
        "^gen-schema: kind '${kind}' reaches a kind with its own content witness through its parents \\(${path}\\), among kinds \\[${members}\\]: either it inherits itself, an inheritance cycle, and a kind may inherit only kinds resolved in a strictly earlier pass; or two kinds named '${kind}' were declared from one source with the same parent names and the same directly declared option names, which the witness does not tell apart before composition, and giving each such module its own `_file` separates them \\(a module imported by path is named by the `_file` its own content sets, else by its path; an importing module's `_file` does not reach it\\)$";
      refuses = members: path: kind: {
        type = "ThrownError";
        msg = msg members path kind;
      };
    in
    {
      test-declared-2-cycle = {
        expr =
          (plainTree (declaredKinds {
            a = [ "b" ];
            b = [ "a" ];
          })).a.options;
        expectedError = refuses "a b" "a -> b -> a" "a";
      };
      test-declared-self-cycle = {
        expr =
          (plainTree (declaredKinds {
            a = [ "a" ];
          })).a.options;
        expectedError = refuses "a" "a -> a" "a";
      };
      test-declared-3-cycle = {
        expr =
          (plainTree (declaredKinds {
            a = [ "b" ];
            b = [ "c" ];
            c = [ "a" ];
          })).a.options;
        expectedError = refuses "a b c" "a -> b -> c -> a" "a";
      };
      # the declared 2-cycle read from `b`: the bracket is sorted, so it is `evalSchema`'s `[a b]`
      # from either end, and only the path starts where the read did
      test-declared-2-cycle-from-the-other-end = {
        expr =
          (plainTree (declaredKinds {
            a = [ "b" ];
            b = [ "a" ];
          })).b.options;
        expectedError = refuses "a b" "b -> a -> b" "b";
      };
      # a kind that reaches a cycle without being on it composes the cycle's first member, which
      # refuses: the cycle is named, never the kind that merely reached it
      test-a-kind-reaching-a-cycle-names-the-cycle = {
        expr =
          (plainTree (declaredKinds {
            x = [ "a" ];
            a = [ "b" ];
            b = [ "a" ];
          })).x.options;
        expectedError = refuses "a b" "a -> b -> a" "a";
      };
      # the same refusal on the `mkType` branch, read through the caller's functor
      test-declared-2-cycle-mktype =
        let
          k =
            (plainTreeWith (mkSchemaOption { mkType = bareMkType; }) (declaredKinds {
              a = [ "b" ];
              b = [ "a" ];
            })).a;
        in
        {
          expr = builtins.attrNames (genMerge.evalModuleTree { } [ (k.__functor k) ]).options;
          expectedError = refuses "a b" "a -> b -> a" "a";
        };
    };

  # `identity` on a collection is a bool, and a built-in collection cannot leave the
  # kind's identity, since each decides what the kind composes, validates or nests under.
  flake.testsError.collection-identity-false-refusals =
    let
      hostWith =
        collections:
        (genMerge.evalModuleTree { } [
          { options.schema = mkSchemaOption { inherit collections; }; }
          { config.schema.host = { }; }
        ]).config.schema.host.kind;
    in
    {
      # C2: a `mkType` result receives every collection and is what an instance imports, so ADR-0034's exclusion
      # argument cannot be made there and the declaration is refused by name.
      test-mkType-schema-declares-none = {
        expr =
          (genMerge.evalModuleTree { } [
            {
              options.schema = mkSchemaOption {
                collections.tags = {
                  default = [ ];
                  identity = false;
                };
                mkType =
                  { kind, ... }:
                  {
                    __functor = _: { ... }: { };
                    inherit kind;
                  };
              };
            }
            { config.schema.host = { }; }
          ]).config.schema.host.kind;
        expectedError = {
          type = "ThrownError";
          msg = "^gen-schema: collection 'tags' cannot be declared `identity = false` on a schema built with `mkType`";
        };
      };
      test-identity-is-a-bool = {
        expr = hostWith {
          tags = {
            default = [ ];
            identity = "no";
          };
        };
        expectedError = {
          type = "ThrownError";
          msg = "^gen-schema: collection 'tags': `identity` must be a bool";
        };
      };
    }
    // builtins.listToAttrs (
      map
        (n: {
          name = "test-builtin-${n}-keeps-its-identity";
          value = {
            expr = hostWith {
              ${n} = {
                default = [ ];
                identity = false;
              };
            };
            expectedError = {
              type = "ThrownError";
              msg = "^gen-schema: collection '${n}' is built in and decides what the kind composes, validates or nests under";
            };
          };
        })
        [
          "inherits"
          "methods"
          "parent"
          "validators"
        ]
    );

  # A SAME-TREE CYCLE IN THE VALUE SPELLING: `inherits = [ config.schema.b ]` is the
  # name `b` (F4), and telling it from a foreign value forces both marks, so a walk over the
  # CLASSIFIED parents would need the cycle's own composition and recurse uncatchably. The walk reads
  # every kind's parents as written (`__kindCycleParents`), so each shape refuses by name, on a plain
  # tree and under `evalSchema` (whose names read reads `inherits`, so the partner's guard fires first).
  flake.testsError.same-tree-value-cycle-refusals =
    let
      refuses = members: path: kind: {
        type = "ThrownError";
        msg = "^gen-schema: kind '${kind}' reaches a kind with its own content witness through its parents \\(${path}\\), among kinds \\[${members}\\]: either it inherits itself, an inheritance cycle, and a kind may inherit only kinds resolved in a strictly earlier pass; or two kinds named '${kind}' were declared from one source with the same parent names and the same directly declared option names, which the witness does not tell apart before composition, and giving each such module its own `_file` separates them \\(a module imported by path is named by the `_file` its own content sets, else by its path; an importing module's `_file` does not reach it\\)$";
      };
      written = f: [ ({ config, ... }: { config.schema = f config.schema; }) ];
      val2 = s: {
        a.inherits = [ s.b ];
        b.inherits = [ s.a ];
      };
      valself = s: { a.inherits = [ s.a ]; };
      # a value and a name
      valname = s: {
        a.inherits = [ s.b ];
        b.inherits = [ "a" ];
      };
      plain = f: builtins.attrNames (plainTree (written f)).a.options;
      staged = f: evalSchema { } (written f);
    in
    {
      test-plain-value-2-cycle = {
        expr = plain val2;
        expectedError = refuses "a b" "a -> b -> a" "a";
      };
      test-plain-value-self-cycle = {
        expr = plain valself;
        expectedError = refuses "a" "a -> a" "a";
      };
      test-plain-value-and-name-cycle = {
        expr = plain valname;
        expectedError = refuses "a b" "a -> b -> a" "a";
      };
      test-evalSchema-value-2-cycle = {
        expr = staged val2;
        expectedError = refuses "a b" "a -> b -> a" "a";
      };
      test-evalSchema-value-self-cycle = {
        expr = staged valself;
        expectedError = refuses "a" "a -> a" "a";
      };
      test-evalSchema-value-and-name-cycle = {
        expr = staged valname;
        expectedError = refuses "a b" "a -> b -> a" "a";
      };
    };

  # `inherits` VALUE ENTRIES, the refused half. A foreign value sharing the mark of
  # the tree's same-named kind is decided by `kindEq`, and an open-content twin is refused by
  # `kindEq`'s own words; the type-only twin is admitted as the name
  # (ci/tests/inherits-value-entries.nix). A value that is not a kind is refused by name.
  flake.testsError.inherits-value-entry-refusals =
    let
      openInt = genMerge.mkOption {
        type = genMerge.types.int;
        default = 0;
      };
      foreignO = (plainTree [ { config.schema.baseO.options.b = openInt; } ]).baseO;
      openTwin =
        spelled:
        (plainTree [
          { config.schema.baseO.options.b = openInt; }
          {
            config.schema.sub = spelled // {
              options.extra = genMerge.mkOption { type = genMerge.types.int; };
            };
          }
        ]).sub.inherits;
      twinRefused = {
        type = "ThrownError";
        msg = "^gen-schema: kindEq: two declarations of 'baseO' mint one identity and are unequal only at sealed component\\(s\\) 'open\\.options\\.b\\.default': ";
      };
    in
    {
      test-inherits-open-twin-is-refused = {
        expr = openTwin { inherits = [ foreignO ]; };
        expectedError = twinRefused;
      };
      # a SELF-NAMED subkind over a `//` copy of a foreign kind: decided by witness (the tree's entry
      # at that name is the declaring kind), and the copy's stamp is still read
      test-self-named-swap-is-refused = {
        expr =
          builtins.attrNames
            (plainTree [
              {
                config.schema.baseO = {
                  inherits = [ (foreignO // { options = { }; }) ];
                  options.extra = genMerge.mkOption { type = genMerge.types.int; };
                };
              }
            ]).baseO.options;
        expectedError = {
          type = "ThrownError";
          msg = "^gen-schema: kind 'baseO' inherits: the kind value 'baseO' is not the value its schema built: ";
        };
      };
      # A WITNESS COLLISION. Three self-named layers from one generator (one source
      # position, the same parent and option names) carry equal witnesses, so the cycle walk meets the
      # tip's witness on the middle layer. The refusal names both readings and the remedy, since no
      # reading before composition tells this acyclic chain from a cycle (`witness-collision-refusals`
      # below). A layer with another option name composes (`ci/tests/inherits-value-entries.nix`,
      # `test-self-named-chain-of-three-composes`).
      test-witness-collision-refuses-an-acyclic-chain =
        let
          layer = parent: o: {
            config.schema.baseO = {
              inherits = [ parent ];
              options.${o} = genMerge.mkOption { type = genMerge.types.int; };
            };
          };
          t1 = plainTree [ (layer foreignO "x") ];
          t2 = plainTree [ (layer t1.baseO "x") ];
        in
        {
          expr = builtins.attrNames t2.baseO.options;
          expectedError = {
            type = "ThrownError";
            msg = "^gen-schema: kind 'baseO' reaches a kind with its own content witness through its parents \\(baseO -> baseO\\), among kinds \\[baseO\\]: either it inherits itself, an inheritance cycle, .*; or two kinds named 'baseO' were declared from one source ";
          };
        };
      # The control forces each entry only as far as the kind/not-a-kind decision (its WHNF), never
      # the kind value whole: a kind carries published option records, and a deep force reaches the
      # evaluated keys gen-merge refuses by name there, as nixpkgs' own `value` throws for an
      # undefined option.
      test-inherits-entry-that-is-not-a-kind-is-refused = {
        expr =
          assert
            (builtins.tryEval (
              builtins.foldl' (ok: e: builtins.seq e ok) true
                (plainTree [ { config.schema.sub.inherits = [ foreignO ]; } ]).sub.inherits
            )).success;
          (plainTree [ { config.schema.sub.inherits = [ { kind = "baseO"; } ]; } ]).sub.inherits;
        expectedError = {
          type = "ThrownError";
          msg = "^gen-schema: kind 'sub' inherits an attrset with no mark: an `inherits` entry is a kind name or a kind value \\(`kind` and a mint-backed mark `__mint.minted`\\)$";
        };
      };
    };

  # THE COMPLETION STAMP, the refused half: a `//` copy of a kind value is refused
  # by name at every door that decides by mark — `kindEq`, the `inherits` value door, the ancestor
  # fold, and an instance's kind import. Each cell is pinned by message, so a refusal from anywhere
  # else cannot pass for it. The controls are `ci/tests/kind-value-swap.nix`.
  flake.testsError.kind-value-swap-refusals =
    let
      inherit (genSchema) kindEq mkInstanceType;
      T = genMerge.types;
      intOpt = genMerge.mkOption { type = T.int; };
      hostOf =
        port:
        (plainTree [
          {
            config.schema.host.options.port = genMerge.mkOption {
              type = T.int;
              default = port;
            };
          }
        ]).host;
      k80 = hostOf 80;
      typeOnly = (plainTree [ { config.schema.host.options.port = intOpt; } ]).host;
      swapped = k80 // {
        options = { };
      };
      viaAnything =
        v:
        (genMerge.evalModuleTree { } [
          { options.v = genMerge.mkOption { type = T.anything; }; }
          { config.v = v; }
        ]).config.v;
      kindWith =
        computed:
        (genMerge.evalModuleTree { } [
          { options.schema = mkSchemaOption { inherit computed; }; }
          { config.schema.host.options.port = intOpt; }
        ]).config.schema.host;
      boomy = kindWith (_: _: { boom = throw "boom"; });
      kMeta = kindWith (
        _: _: {
          meta = {
            boom = throw "meta-boom";
            ok = 1;
          };
        }
      );
      kList = kindWith (
        _: _: {
          l = [
            (x: x)
            (throw "list-boom")
          ];
        }
      );
      # a foreign kind, from a tree of its own
      foreign = (plainTree [ { config.schema.base.options.b = intOpt; } ]).base;
      foreignSwapped = foreign // {
        options = { };
      };
      sub =
        parents:
        (plainTree [
          {
            config.schema.sub = {
              inherits = parents;
              options.extra = intOpt;
            };
          }
        ]).sub;
      mid =
        (plainTree [
          {
            config.schema.mid = {
              inherits = [ foreignSwapped ];
              options.m = intOpt;
            };
          }
        ]).mid;
      opts = k: builtins.attrNames k.options;
      instanceOf =
        kind:
        (genMerge.evalModuleTree { } [
          { options.h = genMerge.mkOption { type = mkInstanceType { } kind; }; }
          { config.h.name = "a"; }
        ]).config.h;
      notBuilt = site: kind: {
        type = "ThrownError";
        msg = "^${site}: the kind value '${kind}' is not the value its schema built: a `//` over a kind value keeps its mark while changing what the mark stands for; declare the change in the kind entry, or pass the kind value the schema published$";
      };
      kindEqRefuses = notBuilt "gen-schema: kindEq" "host";
    in
    {
      # S1–S6: the swap, either operand order, carried through `anything`, on a type-only kind, a
      # same-shape swap, and an added key
      test-swapped-options-refused = {
        expr = kindEq k80 swapped;
        expectedError = kindEqRefuses;
      };
      test-swapped-options-refused-in-either-order = {
        expr = kindEq swapped k80;
        expectedError = kindEqRefuses;
      };
      test-swapped-options-refused-through-anything = {
        expr = kindEq k80 (viaAnything swapped);
        expectedError = kindEqRefuses;
      };
      test-type-only-swap-refused = {
        expr = kindEq typeOnly (typeOnly // { options = { }; });
        expectedError = kindEqRefuses;
      };
      test-same-shape-swap-refused = {
        expr = kindEq k80 (k80 // { inherit (hostOf 443) options; });
        expectedError = kindEqRefuses;
      };
      test-added-key-refused = {
        expr = kindEq k80 (k80 // { extra = 1; });
        expectedError = kindEqRefuses;
      };
      # S9 and C2: a throwing slot replaced by a value, and an inner slot rebound unequal
      test-throwing-slot-replaced-refused = {
        expr = kindEq boomy (boomy // { boom = 1; });
        expectedError = kindEqRefuses;
      };
      test-inner-throwing-attrset-rebound-unequal-refused = {
        expr = kindEq kMeta (
          kMeta
          // {
            meta = kMeta.meta // {
              ok = 2;
            };
          }
        );
        expectedError = kindEqRefuses;
      };
      test-inner-throwing-list-rebound-unequal-refused = {
        expr = kindEq kList (
          kList
          // {
            l = [
              (builtins.head kList.l)
              2
            ];
          }
        );
        expectedError = kindEqRefuses;
      };
      # P2 and P6: a kind value short of the stamp, or of its sealed subjects, is refused naming what
      # it lacks, never with the `//` message or the no-mark one
      test-stampless-kind-refused-by-its-own-name = {
        expr = kindEq k80 (builtins.removeAttrs k80 [ "__kindSelf" ]);
        expectedError = {
          type = "ThrownError";
          msg = "^gen-schema: kindEq: the kind value 'host' carries a mark but no completion stamp \\(`__kindSelf`\\), so nothing ties the mark to this value; take the kind from a gen-schema that stamps it$";
        };
      };
      test-unsealed-kind-refused-by-its-own-name = {
        expr = kindEq k80 (builtins.removeAttrs k80 [ "__sealed" ]);
        expectedError = {
          type = "ThrownError";
          msg = "^gen-schema: kindEq: the kind value 'host' carries a mark but no sealed subjects \\(`__sealed`\\), so it cannot be compared by its mark; take the kind from a gen-schema that publishes both$";
        };
      };
      # S7: a same-tree value is the NAME, decided by `kindEq`
      test-same-tree-swapped-value-refused = {
        expr =
          opts
            (plainTree [
              { config.schema.host.options.port = intOpt; }
              (
                { config, ... }:
                {
                  config.schema.sub = {
                    inherits = [ (config.schema.host // { options = { }; }) ];
                    options.x = intOpt;
                  };
                }
              )
            ]).sub;
        expectedError = kindEqRefuses;
      };
      # S7′ (gate C1): a FOREIGN value decides by no `kindEq`; `formOf` reads its stamp
      test-foreign-swapped-value-refused = {
        expr = opts (sub [ foreignSwapped ]);
        expectedError = notBuilt "gen-schema: kind 'sub' inherits" "base";
      };
      test-foreign-added-key-value-refused = {
        expr = opts (sub [ (foreign // { extra2 = 1; }) ]);
        expectedError = notBuilt "gen-schema: kind 'sub' inherits" "base";
      };
      test-foreign-swapped-value-refused-where-inherits-is-read = {
        expr = (sub [ foreignSwapped ]).inherits;
        expectedError = notBuilt "gen-schema: kind 'sub' inherits" "base";
      };
      # a swapped grandparent: `mid`'s `inherits` reads its stamp on entry
      test-foreign-swapped-grandparent-refused = {
        expr = opts (sub [ mid ]);
        expectedError = notBuilt "gen-schema: kind 'mid' inherits" "base";
      };
      # gate C3: an instance of a swapped kind, refused at the kind's import
      test-instance-of-swapped-kind-refused = {
        expr = (instanceOf swapped).port;
        expectedError = notBuilt "gen-schema: mkInstanceType" "host";
      };
    };

  flake.testsError.identity-refusals = {
    # R1. The door takes the kind DECLARATION and refuses a NAME by name: the stamp's preimage
    # carries the kind's minted identity, which a name does not have. Before this door a name was
    # the tag and the preimage alike, so two different declarations sharing a name minted one
    # identity. The control is the same door handed the kind value, which mints.
    test-kind-name-refused-at-the-stamp = {
      expr =
        assert
          let
            control = forced (keysNaming "name");
          in
          control.success && builtins.match "host:[0-9a-f]{64}" control.value != null;
        byName.id_hash;
      expectedError = {
        type = "ThrownError";
        msg = "^gen-schema: mkIdentityModule: a kind name is a reference, and this door takes the kind declaration \\(a kind value carrying `__mint\\.minted`\\); got the string 'host'$";
      };
    };
    # R1b. The refusal is EAGER: it fires when the module is applied, so a read that never forces
    # the stamp is refused too. A door judging its operand only at `id_hash` admits the name here.
    test-kind-name-refused-without-forcing-the-stamp = {
      expr = byName._identity.keys;
      expectedError = {
        type = "ThrownError";
        msg = "^gen-schema: mkIdentityModule: a kind name is a reference, and this door takes the kind declaration \\(a kind value carrying `__mint\\.minted`\\); got the string 'host'$";
      };
    };
    # An attrset that is not a kind value is refused with the admission wording `kindEq` and
    # `mkInstanceType` use.
    test-unmarked-attrset-refused = {
      expr =
        (genMerge.evalModuleTree { } (
          [
            (mkIdentityModule {
              kind = "host";
              options = { };
            } [ "name" ])
          ]
          ++ hostModules
        )).config.id_hash;
      expectedError = {
        type = "ThrownError";
        msg = "^gen-schema: mkIdentityModule: expected a kind value carrying a mint-backed mark \\(`__mint\\.minted`\\); got an attrset with no mark$";
      };
    };
    # The recompute takes the same operand and refuses a name the same way; without the guard it
    # reached `.__mint.minted` on a string and aborted uncatchably.
    test-recompute-refuses-a-kind-name = {
      expr = genSchema.identityHashForKind "host" { name = "igloo"; };
      expectedError = {
        type = "ThrownError";
        msg = "^gen-schema: identityHashForKind: a kind name is a reference, and this door takes the kind declaration \\(a kind value carrying `__mint\\.minted`\\); got the string 'host'$";
      };
    };

    # P3, on the input that made the predecessor false. `tags` IS declared on this kind, so the
    # message may not say it is not; it names membership and prints the set instead.
    test-explicit-key-declared-but-not-an-identity-key-names-membership = {
      expr = keysNaming "tags";
      expectedError = {
        type = "ThrownError";
        msg = "^_identity\\.keys: 'tags' is not an identity key of kind 'host' \\(identity keys: name, role\\)$";
      };
    };

    # The same wording on a name nothing declares. One message, both arms — which is the whole point
    # of naming membership rather than a cause.
    test-explicit-key-undeclared-names-the-same-membership = {
      expr = keysNaming "nosuchoption";
      expectedError = {
        type = "ThrownError";
        msg = "^_identity\\.keys: 'nosuchoption' is not an identity key of kind 'host' \\(identity keys: name, role\\)$";
      };
    };

    # P1. `name` is RESERVED, not declared: the key set prepends it unconditionally, and
    # `mkInstanceType` declares it unless its `nameOption = "caller"` leaves the declaration to the
    # caller. A caller reaching `mkIdentityModule` directly can hand over an instance without it, and it
    # used to die on a raw `attribute 'name' missing` naming a line in `lib/id-hash.nix`. The reserved
    # clause, and the knob that moves the declaration, are printed for `name` alone.
    test-reserved-name-undeclared-refuses-by-name = {
      expr =
        let
          noName = [
            {
              options.load = genMerge.mkOption {
                type = genMerge.types.str;
                default = "x";
              };
            }
          ];
        in
        (identityEval noName [ ]).config.id_hash;
      expectedError = {
        type = "ThrownError";
        msg = "^gen-schema: mkIdentityModule: kind 'host' identifies instances by 'name', which this instance does not declare \\(identity keys: load, name\\); 'name' is reserved and is declared by mkInstanceType unless the instance type is built with nameOption = \"caller\", when the caller's modules declare `options\\.name'$";
      };
    };
  };

  # THE PROVENANCE MARK's refusals (ADR-0034). All three are message cells: what changed at this
  # seam is precisely WHICH property the message names, so a cell reading only `.success == false`
  # would have passed at HEAD, where the same input was ADMITTED and the same message was a claim
  # about a predicate that did not check it.
  flake.testsError.kind-mark-refusals = {
    # O5. The stand-in the retired `? kind && ? options` guard admitted — a hand-written attrset
    # with a kind name and an empty option set. At HEAD this built a registry; the message names the
    # mark, and the mark is now what is read.
    test-mkInstanceRegistry-refuses-an-unmarked-kind = {
      expr =
        # ★ LIVE CONTROL, in the same cell and the same run, and the `tryEval` is load-bearing
        # rather than defensive. Written bare — `assert (mkInstanceRegistry markedHostKind
        # { }).description == "host instances";` — it does NOT discriminate: when the control
        # refuses, its throw IS `_guardMsg`, which is exactly what `expectedError` pins, so a guard
        # that refused everything passes. Measured on the sibling cell in gen-select with the
        # predicate seeded `&& false`: 4/4 green. `tryEval` turns the control's refusal into an
        # `assertion failed`, which matches neither the type nor the message below.
        assert
          let
            control = builtins.tryEval (mkInstanceRegistry { } markedHostKind).description;
          in
          control.success && control.value == "host instances";
        (mkInstanceRegistry { } {
          kind = "host";
          options = { };
        }).description;
      expectedError = {
        type = "ThrownError";
        msg = "^gen-schema: mkInstanceRegistry: expected a kind value carrying a mint-backed mark \\(`__mint.minted`\\); got an attrset with no mark$";
      };
    };

    # The mark is applied LAST, so a collection named `__mint` would be overwritten silently — the
    # class this substrate refuses by name everywhere else. Sibling of the `__functor` and `kind`
    # refusals in the same derivation.
    test-mint-is-a-reserved-collection-key = {
      expr =
        (genMerge.evalModuleTree { } [
          {
            options.schema = mkSchemaOption {
              collections.__mint = {
                default = [ ];
              };
            };
          }
          { config.schema.host = { }; }
        ]).config.schema.host.kind;
      expectedError = {
        type = "ThrownError";
        msg = "^gen-schema: collection '__mint' is reserved — cannot be used as a collection key$";
      };
    };

    # The same door on the OTHER key source that is merged before the stamp. Computed fields win
    # over collections, so a guard on collections alone leaves this half open.
    test-mint-is-a-reserved-computed-field = {
      expr =
        (genMerge.evalModuleTree { } [
          {
            options.schema = mkSchemaOption {
              computed = _: _: {
                __mint = "forged";
              };
            };
          }
          { config.schema.host = { }; }
        ]).config.schema.host.__mint;
      expectedError = {
        type = "ThrownError";
        msg = "^gen-schema: computed field '__mint' is reserved — the provenance mark is minted by mkSchemaEntryType$";
      };
    };
  };

  # `ancestorsForKind`'s door: a kind NAME is refused as a reference, in
  # `identityKeysForKind`'s words, and every other operand passes `kindSubject`, so a mark-carrying
  # value that is not the schema's own is refused by name rather than walked. The catchability of
  # each is pinned in `kind-ancestors-in-order.test-refusals-are-catchable`.
  flake.testsError.ancestors-for-kind-refusals =
    let
      inherit (genSchema) ancestorsForKind;
      intOpt = genMerge.mkOption { type = genMerge.types.int; };
      t = plainTree [
        {
          config.schema = {
            a.options.oa = intOpt;
            b = {
              inherits = [ "a" ];
              options.ob = intOpt;
            };
            c = {
              inherits = [ "b" ];
              options.oc = intOpt;
            };
          };
        }
      ];
      refused = msg: {
        type = "ThrownError";
        msg = "^gen-schema: ancestorsForKind: ${msg}$";
      };
      notBuilt =
        kind:
        refused "the kind value '${kind}' is not the value its schema built: a `//` over a kind value keeps its mark while changing what the mark stands for; declare the change in the kind entry, or pass the kind value the schema published";
    in
    {
      test-a-kind-name-is-refused-as-a-reference = {
        expr = ancestorsForKind "a";
        expectedError = refused "a kind name is a reference, and this door takes the kind declaration \\(a kind value carrying `__mint.minted`\\); got the string 'a'";
      };
      test-an-unmarked-attrset-is-refused = {
        expr = ancestorsForKind { kind = "a"; };
        expectedError = refused "expected a kind value carrying a mint-backed mark \\(`__mint.minted`\\); got an attrset with no mark";
      };
      test-a-hand-built-mark-is-refused = {
        expr = ancestorsForKind {
          kind = "a";
          __mint.minted = "m0";
        };
        expectedError = refused "the kind value 'a' carries a mark but no sealed subjects \\(`__sealed`\\), so it cannot be compared by its mark; take the kind from a gen-schema that publishes both";
      };
      test-a-copy-with-other-imports-is-refused = {
        expr = ancestorsForKind (t.c // { __kindImports = [ ]; });
        expectedError = notBuilt "c";
      };
      test-a-copy-with-another-ancestor-map-is-refused = {
        expr = ancestorsForKind (t.c // { __kindAncestors = { }; });
        expectedError = notBuilt "c";
      };
    };

  # ★★ THE TWIN COST OF THE CARRY, STATED. gen-merge's `anything` carries a `__mint` carrier whole
  # through its leaf fold, which compares definitions with `==`. Two INDEPENDENT constructions of one
  # type-only kind are one identity (the control: `kindEq` answers `true`), but their closures are
  # distinct, so defined twice through `anything` the whole value is refused. A rebuild handed back a
  # value `kindEq` decided `true` against either construction: this cell's red.
  flake.testsError.kind-transport = {
    test-twin-kind-constructions-defined-twice-through-anything-refused =
      let
        kindOf =
          decl:
          (genMerge.evalModuleTree { } [
            { options.schema = mkSchemaOption { }; }
            { config.schema.host = decl; }
          ]).config.schema.host;
        typeOnly = _: kindOf { options.port = genMerge.mkOption { type = genMerge.types.int; }; };
        k1 = typeOnly 1;
        k2 = typeOnly 2;
        carried =
          (genMerge.evalModuleTree { } [
            { options.k = genMerge.mkOption { type = genMerge.types.anything; }; }
            {
              _file = "A";
              config.k = k1;
            }
            {
              _file = "B";
              config.k = k2;
            }
          ]).config.k;
      in
      {
        expr =
          assert
            let
              control = builtins.tryEval (genSchema.kindEq k1 k2);
            in
            control.success && control.value;
          genSchema.kindEq k1 carried;
        expectedError = {
          type = "ThrownError";
          msg = "^gen-merge: the option `k' has conflicting definitions:";
        };
      };
  };

  # (ADR-0025) The computed fields are splatted OVER the record mkSchemaEntryType
  # writes, on both branches, so a computed `options` or `refs` replaced the published plane with no
  # signal. Measured at a90bc54: `(kind with computed options = "COMPUTED").options` ⇒ "COMPUTED" on
  # both arms. The class cell over every `kindResultKeys` name is `ci/tests/computed-field-keys.nix`.
  flake.testsError.computed-field-shadow-refusals = {
    # The default branch, with the live control inside the cell: a computed field with a free name is
    # still accepted, so a door that refused every computed field cannot score this green.
    test-computed-options-is-refused-by-name = {
      expr =
        assert
          let
            control =
              forced
                (kindOf { computed = _: _: { freeName = 1; }; } { options.role = strOpt; }).freeName;
          in
          control.success && control.value == 1;
        (kindOf { computed = _: _: { options = "COMPUTED"; }; } { options.role = strOpt; }).options;
      expectedError = {
        type = "ThrownError";
        msg = "^gen-schema: computed field 'options' is reserved — it is part of the kind-value contract; reserved computed-field names: __functor, kind, mixins, strict, keySemantics, options, refs, refinements, __mint, __okAt, __sealed, __kindImports, __kindWitness, __moduleKey, __kindAncestors, __kindCycleParents, __kindSelf, __witness, __kindContextFree, __kindLineage$";
      };
    };

    # The `mkType` branch, where the computed fields are applied over the `mkType` result too.
    test-computed-refs-is-refused-on-the-mkType-arm = {
      expr =
        let
          mkType =
            { ... }:
            {
              options.role = strOpt;
            };
        in
        assert
          let
            control =
              forced
                (kindOf {
                  inherit mkType;
                  computed = _: _: { freeName = 1; };
                } { }).freeName;
          in
          control.success && control.value == 1;
        (kindOf {
          inherit mkType;
          computed = _: _: { refs = "COMPUTED"; };
        } { }).refs;
      expectedError = {
        type = "ThrownError";
        msg = "^gen-schema: computed field 'refs' is reserved — it is part of the kind-value contract; reserved computed-field names: __functor, kind, mixins, strict, keySemantics, options, refs, refinements, __mint, __okAt, __sealed, __kindImports, __kindWitness, __moduleKey, __kindAncestors, __kindCycleParents, __kindSelf, __witness, __kindContextFree, __kindLineage$";
      };
    };
  };

  # THE KIND-DECLARATION KEY SPACE. A key on a structured kind declaration that no
  # reader consumes was discarded unread, and the discard was invisible to every instrument this
  # library owns — a typo'd key produced an instance byte-identical to one declared without it,
  # `id_hash` included. Owner-ruled 2026-08-19: `mkSchemaOption` aborts on an unknown kind key, by
  # name. These cells are here rather than under ./tests because `tryEval` discards the message and
  # WHICH key was named is the whole subject: a refusal that misdiagnoses passes a `.success` cell
  # perfectly. The keys the guard must NOT refuse are in `ci/tests/declaration-keys.nix`.
  # `_module` in a schema: the engine's keys there are not a kind, and anything
  # else under `_module` refuses by name, where a filter would have dropped it in silence. The `_x`
  # cell is the control: the `_` reservation still refuses a kind so named.
  flake.testsError.schema-module-namespace =
    let
      kindsOf =
        extra:
        (genMerge.evalModuleTree { } [
          {
            options.schema = genSchema.mkSchemaOption { };
            config.schema.host.options.addr = genMerge.mkOption { type = genMerge.types.str; };
          }
          extra
        ]).config.schema._kindNames;
      stray = {
        type = "ThrownError";
        msg = "^gen-schema: `_module' is the module engine's namespace and declares no kind; a schema module wrote something under it other than the engine's own `args', `check', `freeformType', `specialArgs' \\(a kind body there is read as a kind named `_module', and the `_' prefix is reserved\\)$";
      };
    in
    {
      test-an-unread-module-key-refuses-by-name = {
        expr = kindsOf { config.schema._module.foo = 1; };
        expectedError = stray;
      };
      test-a-kind-body-under-module-refuses-by-name = {
        expr = kindsOf {
          config.schema._module.options.addr = genMerge.mkOption { type = genMerge.types.str; };
        };
        expectedError = stray;
      };
      test-control-an-underscore-kind-still-refuses = {
        expr = kindsOf {
          config.schema._x.options.addr = genMerge.mkOption { type = genMerge.types.str; };
        };
        expectedError = {
          type = "ThrownError";
          msg = "^gen-schema: kind name '_x' is reserved — names starting with '_' are internal use only \\(_kindNames, _topology, etc\\.\\)$";
        };
      };
    };

  flake.testsError.declaration-key-refusals = {
    # O1. The key no reader consumes, named — and the live control in the same cell is what makes
    # the green mean something: a guard that refused EVERY declaration would satisfy the
    # `expectedError` below on its own. `tryEval` is load-bearing rather than defensive, because a
    # bare control's own refusal would throw a message this cell's pattern could match.
    test-structured-surplus-key-refuses-by-name = {
      expr =
        assert
          let
            control = builtins.tryEval (builtins.attrNames (kindOf { } { options.role = strOpt; }).options);
          in
          control.success && control.value == [ "role" ];
        builtins.attrNames
          (kindOf { } {
            options.role = strOpt;
            roel = "web";
          }).options;
      expectedError = {
        type = "ThrownError";
        msg = "^gen-schema: kind 'host': unrecognised declaration key 'roel'";
      };
    };

    # O1d · PLACEMENT. The guard sits on the merge RESULT, so forcing ANY field of the kind meets
    # it — here `parent`, a read that never touches `.options`. A guard sited on the options
    # introspection instead would leave this cell green on the wrong grounds while O1 still passed.
    test-refusal-fires-without-touching-options = {
      expr =
        (kindOf { } {
          options.role = strOpt;
          parent = "env";
          roel = "web";
        }).parent;
      expectedError = {
        type = "ThrownError";
        msg = "^gen-schema: kind 'host': unrecognised declaration key 'roel'";
      };
    };

    # Every offending key is named, not just the first: a three-typo migration is otherwise three
    # round trips. The plural form is a different code path from O1's singular one.
    test-every-offending-key-is-named = {
      expr =
        builtins.attrNames
          (kindOf { } {
            options.role = strOpt;
            roel = "web";
            hsot = "a";
          }).options;
      expectedError = {
        type = "ThrownError";
        msg = "^gen-schema: kind 'host': unrecognised declaration keys 'hsot', 'roel'";
      };
    };

    # A top-level `mkOption` on a structured kind is no option declaration: neither
    # module engine collects one, so it is an unread key and refuses by name. The control is the
    # module-style twin, which must land `myPort` — without it a refuse-everything guard satisfies
    # the pattern.
    test-flat-option-on-structured-kind-refuses-by-name = {
      expr =
        assert
          let
            control = forced (builtins.attrNames (kindOf { } { options.myPort = portOpt; }).options);
          in
          control.success && control.value == [ "myPort" ];
        builtins.attrNames
          (kindOf { } {
            imports = [ { } ];
            myPort = portOpt;
          }).options;
      expectedError = {
        type = "ThrownError";
        msg = "^gen-schema: kind 'host': unrecognised declaration key 'myPort'";
      };
    };

    # The same key under `freeformType`, the one flat shape that evaluated end to end before: the
    # option record sat on the freeform plane as a VALUE while the refinement reader read it as a
    # declaration.
    test-flat-option-under-freeform-refuses-by-name = {
      expr =
        assert
          let
            control = forced (builtins.attrNames (kindOf { } { options.myPort = portOpt; }).options);
          in
          control.success && control.value == [ "myPort" ];
        builtins.attrNames
          (kindOf { } {
            freeformType = genMerge.types.lazyAttrsOf genMerge.types.anything;
            myPort = portOpt;
          }).options;
      expectedError = {
        type = "ThrownError";
        msg = "^gen-schema: kind 'host': unrecognised declaration key 'myPort'";
      };
    };
  };

  # The REVERSE half-read, by name. An option the engine collects through `imports`
  # keeps its refined type, so an out-of-contract value is refused as the refinement, naming the
  # field. The control is the in-contract value on the same shape.
  flake.testsError.reverse-half-read-refusals = {
    test-imported-refined-option-is-enforced = {
      expr =
        assert
          let
            control = forced (portOf { imports = [ { options.myPort = portOpt; } ]; } 8080);
          in
          control.success && control.value == 8080;
        portOf { imports = [ { options.myPort = portOpt; } ]; } 70000;
      expectedError = {
        type = "ThrownError";
        msg = "^gen-merge: a definition for option `hosts[.]a[.]myPort' is not of the expected type: must be a valid TCP port [(]1-65535[)]";
      };
    };

    # A bare `int` declared FIRST and the refined type SECOND must not merge down to `int` and drop
    # the contract: the refinement plane is read off the engine's merged type, so a
    # swallow there would accept 70000. The control is the refined-first order, refused the same way.
    test-bare-first-refined-second-does-not-swallow = {
      expr =
        assert
          !(forced (
            portOf {
              imports = [
                { options.myPort = portOpt; }
                { options.myPort = genMerge.mkOption { type = genMerge.types.int; }; }
              ];
            } 70000
          )).success;
        portOf {
          imports = [
            { options.myPort = genMerge.mkOption { type = genMerge.types.int; }; }
            { options.myPort = portOpt; }
          ];
        } 70000;
      expectedError = {
        type = "ThrownError";
        msg = "^gen-merge: a definition for option `hosts[.]a[.]myPort' is not of the expected type: must be a valid TCP port [(]1-65535[)]";
      };
    };
  };

  # ★ THE RESERVED DECLARATION KEYS. These two are the exception to the `_` prefix rule, and they
  # are an exception because they are the names gen-schema writes onto the kind value ITSELF — the
  # opposite of the consumer-private metadata the prefix admits. The population is read off the
  # merge result's own key set: `__functor` and `__mint` on the default branch, `__mint` alone on
  # the `mkType` branch, which declares no functor. Measured before the guard existed: a declared
  # `__mint` did not survive and the kind's own mark was byte-identical with and without it, while
  # a declared `__functor` was applied by gen-merge's module classifier and DELETED the rest of the
  # declaration. Same class, same strength and same shape as the three reserved COLLECTION keys
  # `mkAllCollections` already refuses.
  flake.testsError.reserved-declaration-key-refusals = {
    test-mint-is-a-reserved-declaration-key = {
      expr =
        assert
          let
            control = builtins.tryEval (builtins.attrNames (kindOf { } { options.role = strOpt; }).options);
          in
          control.success && control.value == [ "role" ];
        builtins.attrNames
          (kindOf { } {
            options.role = strOpt;
            __mint = "forged";
          }).options;
      expectedError = {
        type = "ThrownError";
        msg = "^gen-schema: kind 'host': declaration key '__mint' is reserved — gen-schema writes it onto every kind value and a declared one is discarded unread$";
      };
    };

    # The `mkType` branch mints too, so the reserved door is live there even though clause A stands
    # the unknown-key predicate down for a caller-supplied function. The control is the same schema
    # WITHOUT the reserved key: its caller-owned surplus key must still come through untouched,
    # which is what proves the door is reserved-name-specific rather than a second unknown-key guard.
    # The inheritance-cycle walk's two fields are written onto every kind value on both branches
    # (ruled 2026-09-30), so a SHORTHAND declaration of either, which the module engine
    # would otherwise read as no module syntax and discard, is refused by name. The control is the
    # same tree with the parent declared in `inherits`: it composes, so the refusal is the name's.
    test-kind-imports-is-a-reserved-declaration-key = {
      expr =
        assert
          let
            control = builtins.tryEval (
              builtins.attrNames
                (plainTree (declaredKinds {
                  a = [ "b" ];
                  b = [ ];
                })).a.options
            );
          in
          control.success
          &&
            control.value == [
              "o_a"
              "o_b"
            ];
        builtins.attrNames
          (plainTree [
            (
              { config, ... }:
              {
                config.schema.b.options.o_b = strOpt;
                config.schema.a.__kindImports = [ config.schema.b ];
              }
            )
          ]).a.options;
      expectedError = {
        type = "ThrownError";
        msg = "^gen-schema: kind 'a': declaration key '__kindImports' is reserved — gen-schema writes it onto every kind value and a declared one is discarded unread$";
      };
    };
    test-kind-witness-is-a-reserved-declaration-key = {
      expr =
        assert
          let
            control = builtins.tryEval (builtins.attrNames (kindOf { } { options.role = strOpt; }).options);
          in
          control.success && control.value == [ "role" ];
        builtins.attrNames (kindOf { } { __kindWitness = "forged"; }).options;
      expectedError = {
        type = "ThrownError";
        msg = "^gen-schema: kind 'host': declaration key '__kindWitness' is reserved — gen-schema writes it onto every kind value and a declared one is discarded unread$";
      };
    };
    # `__kindAncestors` is `_`-prefixed, so the construction-formal door's `publishedEntryKeys` (which
    # drops every `_`-prefixed name of `kindResultKeys`) leaves it to this door, as it leaves its two
    # siblings: refused here, with this door's text and not the published-name text.
    test-kind-ancestors-is-a-reserved-declaration-key = {
      expr =
        assert
          let
            control = builtins.tryEval (builtins.attrNames (kindOf { } { options.role = strOpt; }).options);
          in
          control.success && control.value == [ "role" ];
        builtins.attrNames (kindOf { } { __kindAncestors = { }; }).options;
      expectedError = {
        type = "ThrownError";
        msg = "^gen-schema: kind 'host': declaration key '__kindAncestors' is reserved — gen-schema writes it onto every kind value and a declared one is discarded unread$";
      };
    };
    # `__kindCycleParents`, the parents as written, is reserved by the same door for the same reason.
    test-kind-cycle-parents-is-a-reserved-declaration-key = {
      expr =
        assert
          let
            control = builtins.tryEval (builtins.attrNames (kindOf { } { options.role = strOpt; }).options);
          in
          control.success && control.value == [ "role" ];
        builtins.attrNames (kindOf { } { __kindCycleParents = [ ]; }).options;
      expectedError = {
        type = "ThrownError";
        msg = "^gen-schema: kind 'host': declaration key '__kindCycleParents' is reserved — gen-schema writes it onto every kind value and a declared one is discarded unread$";
      };
    };

    test-mint-is-reserved-on-the-mkType-branch-too = {
      expr =
        let
          args = {
            mkType =
              { kind, ... }:
              {
                inherit kind;
                custom = true;
              };
          };
        in
        assert
          let
            control =
              builtins.tryEval
                (kindOf args {
                  options.role = strOpt;
                  unreadByGenSchema = "kept";
                }).custom;
          in
          control.success && control.value;
        (kindOf args {
          options.role = strOpt;
          __mint = "forged";
        }).custom;
      expectedError = {
        type = "ThrownError";
        msg = "^gen-schema: kind 'host': declaration key '__mint' is reserved — gen-schema writes it onto every kind value and a declared one is discarded unread$";
      };
    };

    # `__functor` is the second member of the population, and its failure mode is worse than a
    # silent overwrite: gen-merge's module classifier APPLIES a declared one, so the rest of the
    # declaration is deleted. The control below is the same declaration without it, whose option
    # does land — the two arms of that deletion, in one cell.
    test-functor-is-a-reserved-declaration-key = {
      expr =
        assert
          let
            control = builtins.tryEval (builtins.attrNames (kindOf { } { options.role = strOpt; }).options);
          in
          control.success && control.value == [ "role" ];
        builtins.attrNames
          (kindOf { } {
            options.role = strOpt;
            __functor = _: _: { };
          }).options;
      expectedError = {
        type = "ThrownError";
        msg = "^gen-schema: kind 'host': declaration key '__functor' is reserved — gen-schema writes it onto every kind value and a declared one is discarded unread$";
      };
    };
  };

  # ★ THE COLLECTION KEY SPACE COLLIDING WITH gen-schema's OWN VOCABULARY. The
  # mirror image of the group above: that door guards a DECLARATION against the vocabulary, this one
  # guards the VOCABULARY against the constructor argument. They cannot cover for each other —
  # `surplusDeclarationKeys`' predicate has `collectionKeys` as a term of its own ALLOW-list, so no
  # collection key can ever be surplus, and the declaration door is blind to every input here.
  #
  # ★ WHY EVERY CELL BELOW SITS ON THE MINT OR THE INSTANCE AND NOT ON `kind.options`. Measured
  # before the door existed: with `collections.options` declared, `attrNames kind.options` reads
  # `[ "role" ]` and `attrNames kind.options.role` reads `[ "_type" "default" "type" ]` — on BOTH
  # arms. The collection value has replaced the introspection and carries the same names and the
  # same shape, so the kind ADVERTISES an option its instances do not have and a cell written on
  # that read passes UNCHANGED through the defect. The two reads that separate the arms are the
  # kind's `__mint` and the instance.
  #
  # ★ AND WHY THE FIXTURES DIFFER BETWEEN CELLS, which is not tidiness. A collision arm is live only
  # if the FIXTURE CARRIES THE COLLIDING KEY — `strippedDefs` can only remove a key a def HAS — so
  # O3's fixture must declare `config`. But that same fat fixture converts O1/O2's subject from a
  # SILENT failure into a LOUD one: with `options` stripped, a declared `config.role` is undeclared
  # and strict mode refuses it on its own. The headline silent arms REQUIRE the lean fixture.
  flake.testsError.collection-key-collision-refusals = {
    # O8 · `__okAt` is written beside `__mint`, after `// finalCollections`, so a
    # collection of that name would be silently overwritten by the kind's type-identity index.
    test-okat-collection-refuses-by-name = {
      expr =
        (kindOf {
          collections.__okAt = {
            default = { };
          };
        } { options.role = strOpt; }).__mint.minted;
      expectedError = {
        type = "ThrownError";
        msg = "^gen-schema: collection '__okAt' is reserved — cannot be used as a collection key$";
      };
    };
    # O1 · the shadow at its cheapest plane. LEAN fixture. Before the door this returned
    # `"schemakind:608c5bba…"` against the clean twin's `"schemakind:9b67e15b…"`, with no throw and
    # no warning: `markOf`'s preimage takes `attrNames introspect.options`, and `introspect` is an
    # `evalModuleTree` over defs the collection key has already been stripped from.
    test-marker-collection-refuses-by-name = {
      expr =
        assert
          let
            control = forced (builtins.attrNames (kindOf { } { options.role = strOpt; }).options);
          in
          control.success && control.value == [ "role" ];
        (kindOf {
          collections.options = {
            default = { };
          };
        } { options.role = strOpt; }).__mint.minted;
      expectedError = {
        type = "ThrownError";
        msg = "^gen-schema: collection 'options' is reserved — cannot be used as a collection key$";
      };
    };

    # O2 · THE SEVERE HALF — the shadow moved an INSTANCE IDENTITY. LEAN fixture. Before the door
    # this returned `"host:0da58b39…"` where the clean twin mints `"host:6405e005…"`, and under
    # ADR-0016 ruling 5 that is a different node, propagating into every binding that references it.
    #
    # ★ BOTH CONTROL CONJUNCTS ARE LOAD-BEARING. The digest alone stays satisfied if the mint stops
    # reflecting options at all; `_identityKeys` is the reflected set and is the thing that moved,
    # measured `[ "name" "role" ]` ⇒ `[ "name" ]`.
    test-marker-collection-cannot-move-an-instance-identity = {
      expr =
        assert
          let
            clean = instanceOf { } { options.role = strOpt; };
            id = forced clean.id_hash;
            keys = forced clean._identityKeys;
          in
          id.success
          && id.value == "host:8ffec047abcae261304d1b9cc9301b0ae1e0292b400bb64997321239e0528e04"
          && keys.success
          &&
            keys.value == [
              "name"
              "role"
            ];
        (instanceOf {
          collections.options = {
            default = { };
          };
        } { options.role = strOpt; }).id_hash;
      expectedError = {
        type = "ThrownError";
        msg = "^gen-schema: collection 'options' is reserved — cannot be used as a collection key$";
      };
    };

    # O3 · THE CUT IS BY CLASS, NOT BY NAME. `config` is a different member of the same collision and
    # its failure is worse than a moved identity: the strip removes the declaration's `config` block,
    # so a declared value silently reverts to its default. Measured before the door — this returned
    # `"host:6405e005…"`, BYTE-IDENTICAL to an instance of a declaration that never carried `config`
    # at all, while the clean twin mints `"host:5c5feebf…"` and reads `role = "web"`. A door cut at
    # `options` alone passes O1 and O2 and leaves this live.
    test-marker-collection-class-config-refuses-by-name = {
      expr =
        assert
          let
            clean = instanceOf { } {
              options.role = strOpt;
              config.role = "web";
            };
            id = forced clean.id_hash;
            role = forced clean.role;
          in
          id.success
          && id.value == "host:7eff5c5badf6b586e36b0ffd2d13f8acb9b90f6dc75800a682dc992947dd1567"
          && role.success
          && role.value == "web";
        (instanceOf
          {
            collections.config = {
              default = { };
            };
          }
          {
            options.role = strOpt;
            config.role = "web";
          }
        ).id_hash;
      expectedError = {
        type = "ThrownError";
        msg = "^gen-schema: collection 'config' is reserved — cannot be used as a collection key$";
      };
    };
  };

  # ── `evalSchema`'s two-channel collision ──────────────────────────────────────────────────────
  # A caller-supplied `schemaOption` has ALREADY been built, and its entry type has already closed
  # over whatever base module args it was given. `specialArgs` stated beside it would therefore be
  # threaded nowhere and the kind tree would diverge exactly as if none had been supplied — the
  # failure this channel exists to remove, reappearing at the one call that states both. Refused
  # where the caller states it, and the message names the place to state it instead; a `tryEval`
  # cell could only say that something threw.
  flake.testsError.schema-special-args = {
    test-evalSchema-refuses-schemaOption-and-specialArgs-together = {
      expr =
        evalSchema
          {
            schemaOption = mkSchemaOption { };
            specialArgs = {
              argand = {
                inletTag = "CALLER";
              };
            };
          }
          [
            { config.schema.fleet.options.hostName = genMerge.mkOption { type = genMerge.types.str; }; }
          ];
      expectedError = {
        type = "ThrownError";
        msg = "^gen-schema: `evalSchema' was given both `schemaOption' and `specialArgs'\\. The schema option supplied here is already built, so those args would reach no kind tree; state them where it is constructed instead — `mkSchemaOption \\{ specialArgs = …; \\}'$";
      };
    };
    # LIVE CONTROL, same run: each channel ALONE is admitted, so the cell above is about the
    # collision and not about a surface that refuses either one.
    test-either-channel-alone-is-admitted-control = {
      expr =
        let
          viaArgs =
            (evalSchema
              {
                specialArgs = {
                  argand = {
                    inletTag = "CALLER";
                  };
                };
              }
              [
                {
                  config.schema.fleet.imports = [
                    (
                      { argand, ... }:
                      {
                        options.hostName = genMerge.mkOption {
                          type = genMerge.types.str;
                          default = argand.inletTag;
                        };
                      }
                    )
                  ];
                }
              ]
            ).fleet.options.hostName.default;
          viaOption =
            (evalSchema { schemaOption = mkSchemaOption { }; } [
              {
                config.schema.fleet.options.hostName = genMerge.mkOption {
                  type = genMerge.types.str;
                  default = "plain";
                };
              }
            ]).fleet.options.hostName.default;
        in
        "${viaArgs}/${viaOption}";
      expected = "CALLER/plain";
    };
  };

  # A refined type's identity refusals, and the merge refusal's wording. All three are here for this
  # file's own reason: `tryEval` discards the message, and WHICH refusal fired is the subject.
  flake.testsError.refined-identity-refusals = {
    # Demanding the identity (gen-types `idOf`) of a refined type over a NULLARY base reaches gen-types' refusal for a type
    # with a SEALED component — the refinement's `check` is a caller lambda, carried in `__sealed`
    # beside the mark. The identity is gen-types' construction (`mkIdentity`), so this message is
    # that library's and not a paraphrase this one keeps in step by hand. `idOf` names the record by
    # its own `name`, which a refined type keeps from its base.
    test-id-of-a-refined-type-refuses-by-name = {
      expr = genTypes.idOf (genSchema.refined genMerge.types.int [ genSchema.refinements.tcpPort ]);
      expectedError = {
        type = "ThrownError";
        msg = "^gen-types: idOf: type 'refined<int>' has sealed component\\(s\\) 'refinements[.]0'";
      };
    };

    # A refined type over a PARAMETRIC base names the check alone: gen-merge's structural types mint
    # per component, so the base is a component of the mark and not a sealed one (before it minted,
    # the base entered sealed as `members.0` beside the check).
    test-id-of-a-refined-parametric-type-names-only-the-check = {
      expr = genTypes.idOf (
        genSchema.refined (genMerge.types.listOf genMerge.types.str) [ genSchema.refinements.nonEmpty ]
      );
      expectedError = {
        type = "ThrownError";
        msg = "^gen-types: idOf: type 'refined<listOf>' has sealed component\\(s\\) 'refinements[.]0'";
      };
    };

    # TWO REFINEMENTS OF ONE BASE MEET at the merge door, so no same-base refusal wording is left
    # to pin (the earlier non-discriminating string is gone with the refusal): the relation
    # answers the base refined by both, in this operand's order, and a partner already holding a
    # refinement adds nothing. The answer-and-survivors tables in `ci/tests/refined-identity.nix`
    # carry the same reading through the declaration fold.
    test-two-refinements-of-one-base-meet-at-the-merge-door = {
      expr =
        let
          port = genSchema.refined genMerge.types.int [ genSchema.refinements.tcpPort ];
          positive = genSchema.refined genMerge.types.int [ genSchema.refinements.positive ];
          both = genSchema.refined genMerge.types.int [
            genSchema.refinements.tcpPort
            genSchema.refinements.positive
          ];
          msgs = r: map (x: x.message) r.merged.__schema.refinements;
        in
        {
          positive = msgs (port.typeMergeRel positive);
          both = msgs (port.typeMergeRel both);
        };
      expected = {
        positive = [
          "must be a valid TCP port (1-65535)"
          "must be positive"
        ];
        both = [
          "must be a valid TCP port (1-65535)"
          "must be positive"
        ];
      };
    };

    # The control for the cell above, and the reason it is not vacuous: a pair whose bases do not
    # join still refuses, named by the type names and the two functor names, so the meet is the
    # relation's answer and not a door that merges everything.
    test-control-the-merge-refusal-discriminates-different-bases = {
      expr =
        let
          port = genSchema.refined genMerge.types.int [ genSchema.refinements.tcpPort ];
          other = genSchema.refined genMerge.types.str [ genSchema.refinements.positive ];
          positive = genSchema.refined genMerge.types.int [ genSchema.refinements.positive ];
          b = (port.typeMergeRel other).refused;
        in
        builtins.isString b && (port.typeMergeRel positive) ? merged;
      expected = true;
    };

    # a refinement chain past the type-identity bound refuses with gen-types' own named refusal,
    # single-sourced, where it used to overflow the stack
    test-refined-chain-past-the-bound-names-it = {
      expr =
        let
          chain =
            n:
            if n == 0 then genSchema.refined genMerge.types.int [ ] else genSchema.refined (chain (n - 1)) [ ];
        in
        genTypes.idOf (chain 1500);
      expectedError = {
        type = "ThrownError";
        msg = "^gen-types: idOf: type '.*' has no identity to demand: a type nests deeper than the type-identity depth bound \\(128 levels\\)";
      };
    };
  };

  # `mkStrictModule`'s refusal names the undeclared KEY — never the instance, which
  # is all the freeform site's `path` can name — lists the keys the level does declare, and gives a
  # remedy that names NO path: where a kind's declaration is writable depends on its mount, which the
  # refusal cannot see (den-hoag-nmgj5; the M cells below pin it at five mounts). Each control
  # declares the missing option on the kind and reads the value back, so the remedy works.
  # Self-labelling names: KINDNAME, INSTANCENAME, OFFENDINGKEY, DECLAREDOPTION, GROUPNAME,
  # DECLAREDINNER.
  flake.testsError.strict-mode-refusals =
    let
      opt = genMerge.mkOption { type = genMerge.types.anything; };
      kindWith =
        decls:
        (genMerge.evalModuleTree { } (
          [
            { options.schema = mkSchemaOption { }; }
          ]
          ++ map (d: { config.schema.KINDNAME = d; }) decls
        )).config.schema.KINDNAME;
      strictInstance =
        decls: insts:
        (genMerge.evalModuleTree { } (
          [
            { options.registry = mkInstanceRegistry { } (kindWith decls); }
          ]
          ++ map (i: { config.registry.INSTANCENAME = i; }) insts
        )).config.registry.INSTANCENAME;
      instanceOf = decls: inst: strictInstance decls [ inst ];
      flat = [ { options.DECLAREDOPTION = opt; } ];
      grouped = [ { options.GROUPNAME.DECLAREDINNER = opt; } ];
      # The two lines after the header: the declared keys, then the path-free remedy.
      tailLines = keys: [
        "Declared keys on KINDNAME: ${keys}."
        "Fix: declare the missing option on KINDNAME's schema if you own it, or use one of the declared keys."
      ];
      tailRe = keys: escapeRegex (builtins.concatStringsSep "\n" (tailLines keys));
      # The refusal's exact text, anchored, from its literal lines.
      refusal = lines: "^${prelude.escapeRegex (builtins.concatStringsSep "\n" lines)}$";
      # A kind declared through `mkSchemaOption` mounted at `mount`, read back from that mount.
      kindAt =
        mount:
        builtins.foldl' (v: n: v.${n})
          (genMerge.evalModuleTree { } [
            { options = prelude.setAttrByPath mount (mkSchemaOption { }); }
            { config = prelude.setAttrByPath (mount ++ [ "KINDNAME" ]) { options.DECLAREDOPTION = opt; }; }
          ]).config
          (mount ++ [ "KINDNAME" ]);
      instanceOfKind =
        kind: inst:
        (genMerge.evalModuleTree { } [
          { options.registry = mkInstanceRegistry { } kind; }
          { config.registry.INSTANCENAME = inst; }
        ]).config.registry.INSTANCENAME;
      mountCell = kind: {
        expr =
          assert (forced (instanceOfKind kind { DECLAREDOPTION = 1; })).success;
          builtins.deepSeq (instanceOfKind kind {
            DECLAREDOPTION = 1;
            OFFENDINGKEY = 2;
          }) null;
        expectedError = {
          type = "ThrownError";
          msg = refusal (
            [
              "STRICT MODE: \"OFFENDINGKEY\" is not declared on KINDNAME (instance at registry.INSTANCENAME, defined in <unknown-file>)."
            ]
            ++ tailLines "DECLAREDOPTION, _identity, name"
          );
        };
      };
      # The strict type itself, for the arms no module evaluation reaches: its `merge` handed defs
      # directly, under a level whose options declare DECLAREDOPTION.
      strictMerge =
        (genSchema.mkStrictModule "KINDNAME" {
          options.DECLAREDOPTION = opt;
        }).config._module.freeformType.content.merge
          [
            "registry"
            "INSTANCENAME"
          ];
    in
    {
      # S1. One undeclared key at depth 1: the refusal names the KEY and the instance's location, and
      # lists the declared keys. The control is the same kind with the KEY declared, which must
      # evaluate and carry the value — so declaring the missing option is shown to be a remedy.
      test-strict-names-the-key-not-the-instance = {
        expr =
          assert
            let
              c = forced (
                instanceOf (flat ++ [ { options.OFFENDINGKEY = opt; } ]) {
                  DECLAREDOPTION = 1;
                  OFFENDINGKEY = 2;
                }
              );
            in
            c.success && c.value.OFFENDINGKEY == 2;
          builtins.deepSeq (instanceOf flat {
            DECLAREDOPTION = 1;
            OFFENDINGKEY = 2;
          }) null;
        expectedError = {
          type = "ThrownError";
          msg = "^STRICT MODE: \"OFFENDINGKEY\" is not declared on KINDNAME \\(instance at registry\\.INSTANCENAME, defined in <unknown-file>\\)\\.\n${tailRe "DECLAREDOPTION, _identity, name"}$";
        };
      };
      # S2. An undeclared key UNDER a declared group: the blamed name is the capture path, not the
      # group, and the remedy extends the group (the control applies it) rather than colliding with it.
      test-strict-names-the-capture-path-under-a-group = {
        expr =
          assert
            let
              c = forced (
                instanceOf (grouped ++ [ { options.GROUPNAME.OFFENDINGKEY = opt; } ]) {
                  GROUPNAME = {
                    DECLAREDINNER = 1;
                    OFFENDINGKEY = 2;
                  };
                }
              );
            in
            c.success && c.value.GROUPNAME.OFFENDINGKEY == 2;
          builtins.deepSeq (instanceOf grouped {
            GROUPNAME = {
              DECLAREDINNER = 1;
              OFFENDINGKEY = 2;
            };
          }) null;
        expectedError = {
          type = "ThrownError";
          msg = "^STRICT MODE: \"GROUPNAME\\.OFFENDINGKEY\" is not declared on KINDNAME \\(instance at registry\\.INSTANCENAME, defined in <unknown-file>\\)\\.\n${tailRe "GROUPNAME.DECLAREDINNER, _identity, name"}$";
        };
      };
      # S3. Two undeclared keys: both named, one keys list and one remedy.
      test-strict-names-every-undeclared-key = {
        expr = builtins.deepSeq (instanceOf flat {
          DECLAREDOPTION = 1;
          OFFENDINGKEYA = 2;
          OFFENDINGKEYB = 3;
        }) null;
        expectedError = {
          type = "ThrownError";
          msg = "^STRICT MODE: \"OFFENDINGKEYA\", \"OFFENDINGKEYB\" are not declared on KINDNAME \\(instance at registry\\.INSTANCENAME, defined in <unknown-file>\\)\\.\n${tailRe "DECLAREDOPTION, _identity, name"}$";
        };
      };
      # S4. mkStrictModule at a ROOT evaluation (prefix = [ ]), `ci/tests/strict-module.nix`'s shape:
      # the refusal is the strict one, not an unrelated failure of the blame read itself.
      test-strict-at-a-root-evaluation = {
        expr =
          builtins.deepSeq
            (genMerge.evalModuleTree { } [
              (genSchema.mkStrictModule "KINDNAME")
              { options.DECLAREDOPTION = opt; }
              {
                config.DECLAREDOPTION = 1;
                config.OFFENDINGKEY = 2;
              }
            ]).config
            null;
        expectedError = {
          type = "ThrownError";
          msg = "^STRICT MODE: \"OFFENDINGKEY\" is not declared on KINDNAME \\(defined in <unknown-file>\\)\\.\n${tailRe "DECLAREDOPTION"}$";
        };
      };
      # S4b. A PATH module's definition is attributed to the `_file` its own content sets, else its
      # path; the control is the same evaluation with the offending key removed.
      test-strict-names-the-path-modules-own-file = {
        expr =
          assert
            (genMerge.evalModuleTree { } [
              (genSchema.mkStrictModule "KINDNAME")
              { options.DECLAREDOPTION = opt; }
              { config.DECLAREDOPTION = 1; }
            ]).config.DECLAREDOPTION == 1;
          builtins.deepSeq
            (genMerge.evalModuleTree { } [
              (genSchema.mkStrictModule "KINDNAME")
              { options.DECLAREDOPTION = opt; }
              ./test-fixtures/strict-own-file.nix
            ]).config
            null;
        expectedError = {
          type = "ThrownError";
          msg = "^STRICT MODE: \"OFFENDINGKEY\" is not declared on KINDNAME \\(defined in /real/ST\\.nix\\)\\.\n${tailRe "DECLAREDOPTION"}$";
        };
      };
      # S5. The same undeclared key defined by two modules is ONE key: named once, one remedy. Two
      # copies of the remedy would not parse (`attribute already defined`).
      test-strict-names-a-key-defined-twice-once = {
        expr = builtins.deepSeq (strictInstance flat [
          {
            DECLAREDOPTION = 1;
            OFFENDINGKEY = 2;
          }
          { OFFENDINGKEY = 2; }
        ]) null;
        expectedError = {
          type = "ThrownError";
          msg = refusal (
            [
              "STRICT MODE: \"OFFENDINGKEY\" is not declared on KINDNAME (instance at registry.INSTANCENAME, defined in <unknown-file>)."
            ]
            ++ tailLines "DECLAREDOPTION, _identity, name"
          );
        };
      };
      # S6. Keys that are not bare Nix identifiers — a dot, a quote, a leading digit — print QUOTED, so
      # each names one key rather than a nested path. The control declares exactly the printed
      # attribute paths and reads every value back.
      test-strict-quotes-a-key-that-is-not-an-identifier = {
        expr =
          assert
            let
              c = forced (
                instanceOf
                  (
                    flat
                    ++ [
                      {
                        options."1DIGITKEY" = opt;
                        options."KEY\"QUOTE" = opt;
                        options."KEY.WITH.DOT" = opt;
                      }
                    ]
                  )
                  {
                    DECLAREDOPTION = 1;
                    "1DIGITKEY" = 2;
                    "KEY\"QUOTE" = 3;
                    "KEY.WITH.DOT" = 4;
                  }
              );
            in
            c.success && c.value."1DIGITKEY" == 2 && c.value."KEY\"QUOTE" == 3 && c.value."KEY.WITH.DOT" == 4;
          builtins.deepSeq (instanceOf flat {
            DECLAREDOPTION = 1;
            "1DIGITKEY" = 2;
            "KEY\"QUOTE" = 3;
            "KEY.WITH.DOT" = 4;
          }) null;
        expectedError = {
          type = "ThrownError";
          msg = refusal (
            [
              "STRICT MODE: \"\"1DIGITKEY\"\", \"\"KEY\\\"QUOTE\"\", \"\"KEY.WITH.DOT\"\" are not declared on KINDNAME (instance at registry.INSTANCENAME, defined in <unknown-file>)."
            ]
            ++ tailLines "DECLAREDOPTION, _identity, name"
          );
        };
      };
      # S7. The fallback no module evaluation reaches: defs whose names the walk finds all declared
      # still refuse by naming their top-level names, never with an empty list.
      test-strict-falls-back-to-top-level-names = {
        expr = strictMerge [
          {
            file = "FILENAME";
            value.DECLAREDOPTION = 1;
          }
        ];
        expectedError = {
          type = "ThrownError";
          msg = refusal (
            [
              "STRICT MODE: \"DECLAREDOPTION\" is not declared on KINDNAME (instance at registry.INSTANCENAME, defined in FILENAME)."
            ]
            ++ tailLines "DECLAREDOPTION"
          );
        };
      };
      # S8. And with no name at all, the refusal still reads as a sentence.
      test-strict-with-no-name-still-refuses-in-words = {
        expr = strictMerge [
          {
            file = "FILENAME";
            value = { };
          }
        ];
        expectedError = {
          type = "ThrownError";
          msg = refusal (
            [
              "STRICT MODE: a definition is not declared on KINDNAME (instance at registry.INSTANCENAME, defined in FILENAME)."
            ]
            ++ tailLines "DECLAREDOPTION"
          );
        };
      };

      # M1-M5. One refusal text at every mount (den-hoag-nmgj5). The refusal's inputs are the same
      # whether the kind sits at `schema`, under a caller's `mkSchemaOption` at `fw.schema` or
      # `den.schema`, inside a framework's private `evalSchema`, or under a parent kind, so a remedy
      # naming a path is wrong at all but one of them. Each cell is anchored, so a `Fix:` line naming
      # any path fails it; each carries a control that the same instance with only declared keys
      # evaluates, so the refusal is the offending key's and not a broken fixture's.
      test-strict-mount-default-schema-names-no-path = mountCell (kindAt [ "schema" ]);
      test-strict-mount-fw-schema-names-no-path = mountCell (kindAt [
        "fw"
        "schema"
      ]);
      test-strict-mount-den-schema-names-no-path = mountCell (kindAt [
        "den"
        "schema"
      ]);
      test-strict-mount-private-evalschema-names-no-path = mountCell (
        (evalSchema { } [ { config.schema.KINDNAME.options.DECLAREDOPTION = opt; } ]).KINDNAME
      );
      # K1. The keys list is every SETTABLE option leaf. A user option declared `internal = true` is
      # declared and settable (`internal` only hides it from docs), so it is listed, and the control
      # sets it; a `readOnly` option with a default takes no definition, so it is not listed — the
      # same rule that keeps `id_hash` and `_identityKeys` out of every list above.
      test-strict-lists-a-user-internal-option-not-a-readonly-one = {
        expr =
          let
            kind =
              (evalSchema { } [
                {
                  config.schema.KINDNAME.options = {
                    DECLAREDOPTION = opt;
                    INTERNALOPTION = genMerge.mkOption {
                      internal = true;
                      type = genMerge.types.anything;
                    };
                    READONLYOPTION = genMerge.mkOption {
                      readOnly = true;
                      default = 1;
                      type = genMerge.types.anything;
                    };
                  };
                }
              ]).KINDNAME;
          in
          assert
            let
              c = forced (
                instanceOfKind kind {
                  DECLAREDOPTION = 1;
                  INTERNALOPTION = 2;
                }
              );
            in
            c.success && c.value.INTERNALOPTION == 2;
          builtins.deepSeq (instanceOfKind kind {
            DECLAREDOPTION = 1;
            OFFENDINGKEY = 2;
          }) null;
        expectedError = {
          type = "ThrownError";
          msg = refusal (
            [
              "STRICT MODE: \"OFFENDINGKEY\" is not declared on KINDNAME (instance at registry.INSTANCENAME, defined in <unknown-file>)."
            ]
            ++ tailLines "DECLAREDOPTION, INTERNALOPTION, _identity, name"
          );
        };
      };
      test-strict-mount-nested-kind-names-no-path = mountCell (
        (evalSchema { } [
          { config.schema.PARENTKIND.options.PARENTOPTION = opt; }
          {
            config.schema.KINDNAME = {
              parent = "PARENTKIND";
              options.DECLAREDOPTION = opt;
            };
          }
        ]).KINDNAME
      );
    };

  # Containment is well-founded and a parent is a kind NAME. Each
  # refusal was an interpreter abort or a silent drop; `type = "ThrownError"` is what pins that it is
  # now a `throw`, which `tryEval` catches, and `msg` pins which one.
  flake.testsError.schema-containment-refusals =
    let
      schemaOf =
        modules:
        (genMerge.evalModuleTree { } ([ { options.schema = mkSchemaOption { }; } ] ++ modules))
        .config.schema;
      cycleMsg = "^gen-schema: containment cycle among kinds \\[a b\\] — a kind may not be its own ancestor$";
      looped = schemaOf [
        {
          config.schema = {
            a.parent = "b";
            b.parent = "a";
            c = { };
          };
        }
      ];
    in
    {
      # a <-> b admitted silently: both kinds were in neither `_roots` nor `_leaves`
      test-parent-cycle-refuses-by-name = {
        expr = looped._roots;
        expectedError = {
          type = "ThrownError";
          msg = cycleMsg;
        };
      };
      test-self-parent-refuses-by-name = {
        expr =
          (schemaOf [
            {
              config.schema = {
                a.parent = "a";
                b = { };
              };
            }
          ])._leaves;
        expectedError = {
          type = "ThrownError";
          msg = "^gen-schema: containment cycle among kinds \\[a\\] — a kind may not be its own ancestor$";
        };
      };
      # Every containment read refuses, not only `_roots`/`_leaves`: an unrelated kind's topology
      # entry, and the unified edge view whose parent edges are read through it.
      test-parent-cycle-refuses-an-unrelated-topology-read = {
        expr = looped._topology.c.parent;
        expectedError = {
          type = "ThrownError";
          msg = cycleMsg;
        };
      };
      test-parent-cycle-refuses-the-edge-view = {
        expr = looped._edges;
        expectedError = {
          type = "ThrownError";
          msg = cycleMsg;
        };
      };
      # the collection is untyped: an integer parent was indexed as a name and aborted uncatchably
      test-non-string-parent-refuses-by-name = {
        expr =
          (schemaOf [
            {
              config.schema = {
                a.parent = 5;
                b = { };
              };
            }
          ])._topology;
        expectedError = {
          type = "ThrownError";
          msg = "^gen-schema: kind 'a' declares a parent of type int, not a kind name$";
        };
      };
      # a string with store context cannot index the kind set; it aborted uncatchably
      test-context-parent-refuses-by-name = {
        expr =
          (schemaOf [
            {
              config.schema = {
                a.parent = "${builtins.toFile "b" "b"}";
                b = { };
              };
            }
          ])._roots;
        expectedError = {
          type = "ThrownError";
          msg = "^gen-schema: kind 'a' declares a parent carrying string context, not a kind name$";
        };
      };
      # The guard's answer is gen-graph's: built with a `cycles` that returns a sentinel on a forest,
      # the refusal names the sentinel. A cycle detector computed here instead answers `[ ]` and reads
      # a value.
      test-cycle-guard-delegates-to-gen-graph =
        let
          stubbed = import ../lib {
            inherit prelude;
            merge = genMerge;
            algebra = genAlgebra;
            identity = genIdentity;
            graph = genGraph // {
              cycles = _: [ "CYCLE-SENTINEL" ];
            };
          };
        in
        {
          expr =
            (genMerge.evalModuleTree { } [
              { options.schema = stubbed.mkSchemaOption { }; }
              {
                config.schema = {
                  a = { };
                  b.parent = "a";
                };
              }
            ]).config.schema._roots;
          expectedError = {
            type = "ThrownError";
            msg = "^gen-schema: containment cycle among kinds \\[CYCLE-SENTINEL\\] — a kind may not be its own ancestor$";
          };
        };
      # the conflict refusal interpolated both sides, so a non-string side aborted in the act of refusing
      test-conflicting-non-string-parent-refuses-by-name = {
        expr =
          (schemaOf [
            { config.schema.a.parent = 5; }
            { config.schema.a.parent = "b"; }
            { config.schema.b = { }; }
          ]).a.parent;
        expectedError = {
          type = "ThrownError";
          msg = "^gen-schema: conflicting parent declarations: <a int> vs 'b'$";
        };
      };
      # one priority, two values: still refused, and naming its subjects, because the module system
      # resolves the `mkDefault`s before the fold; the raw override records refused as `<a set> vs <a set>`
      test-two-mkdefault-parents-refuse-by-name = {
        expr =
          (schemaOf [
            { config.schema.k.parent = genMerge.mkDefault "a"; }
            { config.schema.k.parent = genMerge.mkDefault "b"; }
          ]).k.parent;
        expectedError = {
          type = "ThrownError";
          msg = "^gen-schema: conflicting parent declarations: 'a' vs 'b'$";
        };
      };
    };

  # ── a declaration value that is not a member ────────────────────────────────
  # The refusal names the door, the declaration and the registry's identifiers; ./tests pins only
  # THAT the value is refused. The key-override idiom (`member // { addr = …; }`) is the case: it
  # keeps the member's stamp, so a message naming a cause other than membership would misdiagnose.
  flake.testsError.member-place =
    let
      engines = import ./test-fixtures/member-place.nix { inherit lib genSchema genMerge; };
      door = "gen-schema: ref field 'host' on kind 'link'";
      test = expr: msg: {
        inherit expr;
        expectedError = {
          type = "ThrownError";
          msg = "^" + escapeRegex msg + "$";
        };
      };
      cases = engine: c: {
        "test-${engine}-immediate" = test c.immediate.foreign.host.tag (
          misplaced door "web" "staging.web" "prod.web"
        );
        "test-${engine}-direct" = test c.direct.tag (misplaced "direct" "web" "staging.web" "prod.web");
        "test-${engine}-deferred" = test c.deferred.api.peer.name (
          misplaced "gen-schema: ref field 'peer' on kind 'node'" "web" "other.web" "deferred.web"
        );
        "test-${engine}-copy" = test c.view.copy.host.tag (misplaced door "s1" "staging.s1" "all.s1");
        "test-${engine}-missing" = test c.immediate.missing.host.tag (
          missingPlace door "web" "prod.web" [
            "other"
            "web"
          ]
        );
        "test-${engine}-absent" =
          test c.immediate.absent.host.tag "${door}: declaration 's1' declared at `staging.s1' is not a member of the registry. Bind the registry that declares it or write an available key (available: other, web)";
        "test-${engine}-ambiguous" =
          test c.ambiguous.api.host.tag "${door}: declaration 'web' at `prod.web' is ambiguous. Write one of the matching keys: x, y";
        "test-${engine}-saved" =
          test c.mixed.saved.host.tag "${door}: the saved reference to host (fields addr, name) matches 2 entries (staging-web, web). Remove one, or make an identity value differ, and save again.";
      };
    in
    cases "gen" engines.gen // cases "nixpkgs" engines.nixpkgs;

  flake.testsError.declaration-membership-refusals =
    let
      at =
        extra:
        (genMerge.evalModuleTree { } [
          (
            { config, ... }:
            let
              kinds = genSchema.evalSchema { } [
                {
                  config.schema.host.options.addr = genMerge.mkOption { type = genMerge.types.str; };
                  config.schema.link.options.label = genMerge.mkOption { type = genMerge.types.str; };
                  config.schema.service.options.host = genMerge.mkOption {
                    type = genSchema.declarationOf "host";
                  };
                  config.schema.node = {
                    options.addr = genMerge.mkOption { type = genMerge.types.str; };
                    options.parent = genMerge.mkOption {
                      type = genMerge.types.nullOr (genSchema.declarationOf "node");
                      default = null;
                    };
                  };
                }
              ];
            in
            {
              options.hosts = genSchema.mkInstanceRegistry { } kinds.host;
              options.spares = genSchema.mkInstanceRegistry { } kinds.host;
              options.links = genSchema.mkInstanceRegistry {
                extraModules = [
                  { options.target = genMerge.mkOption { type = genSchema.declarationOf config.hosts; }; }
                ];
              } kinds.link;
              options.handLinks = genSchema.mkInstanceRegistry {
                extraModules = [
                  { options.target = genMerge.mkOption { type = genSchema.declarationOf hand; }; }
                ];
              } kinds.link;
              options.services = genSchema.mkInstanceRegistry { refs.host = config.hosts; } kinds.service;
              # `derive` overwrites an identity key after the stamp is minted, so the post-derive
              # record carries a stamp its own fields no longer produce.
              options.drift = genSchema.mkInstanceRegistry {
                ownRefs.parent = { };
                derive = _: { n0.addr = "derived"; };
              } kinds.node;
              config.hosts.igloo.addr = "10.0.0.1";
              config.spares.igloo.addr = "10.9.9.9";
              config.links.main.label = "l";
              config.handLinks.main.label = "l";
              config.drift.n0.addr = "n0";
            }
          )
          extra
        ]).config;
      fixture = extra: (at extra).links.main.target;
      hand.a = {
        name = "a";
        id_hash = "hand:1";
        addr = "x";
      };
    in
    {
      test-key-override-refused-as-non-member = {
        expr = fixture (
          { config, ... }: {
            config.links.main.target = config.hosts.igloo // {
              addr = "evil";
            };
          }
        );
        expectedError = {
          type = "ThrownError";
          msg = ("^" + escapeRegex (editedMember "links.main.target" "igloo" "hosts.igloo") + "$");
        };
      };
      # Gate v1 C1: a hinted STAMPLESS value naming a REAL member — no stamp at all, unlike the
      # override above (which keeps the stamp and moves a key). Without the `or null` guard on the
      # stamp read in `isCanonicalOf`, this aborts uncatchably (`attribute 'id_hash' missing`)
      # instead of refusing by name. A missing place now fails before the stamp read.
      test-stampless-real-member-refused-as-non-member = {
        expr = fixture {
          config.links.main.target = {
            name = "igloo";
          };
        };
        expectedError = {
          type = "ThrownError";
          msg = (
            "^" + escapeRegex (missingPlace "links.main.target" "igloo" "hosts.igloo" [ "igloo" ]) + "$"
          );
        };
      };
      test-non-instance-refused-by-form = {
        expr = fixture {
          config.links.main.target = {
            name = "ghost";
          };
        };
        expectedError = {
          type = "ThrownError";
          msg = ("^" + escapeRegex (missingPlace "links.main.target" "ghost" null [ "igloo" ]) + "$");
        };
      };
      # A ref-field door (immediate): the prefix names the field and the kind, as the identifier arm's.
      test-foreign-refused-at-a-ref-field = {
        expr = (at ({ config, ... }: { config.services.s.host = config.spares.igloo; })).services.s.host;
        expectedError = {
          type = "ThrownError";
          msg = (
            "^"
            + escapeRegex (
              misplaced "gen-schema: ref field 'host' on kind 'service'" "igloo" "spares.igloo" "hosts.igloo"
            )
            + "$"
          );
        };
      };
      # Gate v1 (P1) C1, exercised at an IMMEDIATE ref-field door: the same hinted, stampless value
      # naming a real member as the direct-door cell above, routed through `mkCoerceChain` instead of
      # `mkCoercingRefType`. Both call `isCanonicalOf`, so one guard covers both, but only a cell at
      # each door measures that rather than assuming it.
      test-stampless-real-member-refused-at-a-ref-field = {
        expr =
          (at (
            { config, ... }: {
              config.services.s.host = {
                name = "igloo";
              };
            }
          )).services.s.host;
        expectedError = {
          type = "ThrownError";
          msg = (
            "^"
            + escapeRegex (
              missingPlace "gen-schema: ref field 'host' on kind 'service'" "igloo" "hosts.igloo" [ "igloo" ]
            )
            + "$"
          );
        };
      };
      # A registry whose members are not gen-schema instances has no identity-key datum to compare.
      # This is the one refusal in the suite that does NOT name the door: it throws from
      # `isCanonicalOf` (lib/ref.nix), which `prelude.identifierOf` binds registry-first so the by-hint
      # index is shared across every option location — the calling door is not yet known there, so
      # the message names the library instead.
      test-member-without-identity-keys-refused = {
        expr =
          (at {
            config.handLinks.main.target = hand.a // {
              addr = "evil";
            };
          }).handLinks.main.target;
        expectedError = {
          type = "ThrownError";
          msg = "^gen-schema: registry member 'a' carries no _identityKeys; a declaration value resolves only against gen-schema instances \\(use the identifier 'a'\\)$";
        };
      };
      # The registry's own member, after a `derive` overwrote an identity key: its stamp is stale
      # against its fields, so it is not the entry it claims to be. At HEAD this served "derived"
      # while the identifier "n0" served "n0"; now the value form is loud.
      test-derive-overlaid-member-refused = {
        expr =
          (at (
            { config, ... }:
            {
              config.drift.n1 = {
                addr = "n1";
                parent = config.drift.n0;
              };
            }
          )).drift.n1.parent.addr;
        expectedError = {
          type = "ThrownError";
          msg = (
            "^"
            + escapeRegex (editedMember "gen-schema: ref field 'parent' on kind 'node'" "n0" "drift.n0")
            + "$"
          );
        };
      };
      # Gate v1 (P1) C1, exercised at a DEFERRED ref-field door (`mkInstanceRegistry`'s
      # `ownRefs.<field> = { }`): same hinted, stampless real-member
      # value, third door onto the shared `isCanonicalOf` guard.
      test-stampless-real-member-refused-in-deferred-ref = {
        expr =
          (at (
            { config, ... }:
            {
              config.drift.n1 = {
                addr = "n1";
                parent = {
                  name = "n0";
                };
              };
            }
          )).drift.n1.parent;
        expectedError = {
          type = "ThrownError";
          msg = (
            "^"
            + escapeRegex (
              missingPlace "gen-schema: ref field 'parent' on kind 'node'" "n0" "drift.n0" [
                "n0"
                "n1"
              ]
            )
            + "$"
          );
        };
      };
    };

  # ── the kind-tree channel's reserved keys ─────────────
  # `evalSchema`, `mkSchemaOption` and `identityKeysForKind` forward `specialArgs` verbatim into
  # `merge.evalModuleTree`'s own `baseArgs` (S2/S3/S4 in the spec's channel census). gen-merge serves a
  # caller's `config`/`options`/`prefix` there as nixpkgs serves them, so a kind
  # module reading one of them reads the caller's value. Each cell reads that VALUE, not merely the
  # absence of a refusal.
  flake.testsError.kind-tree-reserved-args =
    let
      # One pattern-formal kind per key, publishing what it was handed as its `tag` default.
      configKind =
        { config, ... }:
        {
          options.tag = genMerge.mkOption {
            type = genMerge.types.raw;
            default = config;
          };
        };
      optionsKind =
        { options, ... }:
        {
          options.tag = genMerge.mkOption {
            type = genMerge.types.raw;
            default = options;
          };
        };
      prefixKind =
        { prefix, ... }:
        {
          options.tag = genMerge.mkOption {
            type = genMerge.types.raw;
            default = prefix;
          };
        };
      viaEvalSchema =
        mod: sa:
        (evalSchema { specialArgs = sa; } [ { config.schema.fleet.imports = [ mod ]; } ])
        .fleet.options.tag.default;
      viaMkSchemaOption =
        mod: sa:
        (evalSchema { schemaOption = mkSchemaOption { specialArgs = sa; }; } [
          { config.schema.fleet.imports = [ mod ]; }
        ]).fleet.options.tag.default;
      one = k: { ${k} = "CALLER"; };

      # ── G6: the value plane, which must NOT flip ────────────────────────────────────────────
      # `argand` (an ordinary caller key) and `name` (admitted here because Q1 = A, defaulted: the
      # kind-tree channel refuses only E = {config, options, prefix}) both still deliver the
      # caller's literal VALUE, on every channel — not merely "did not throw".
      argandTagModule =
        { argand, ... }:
        {
          options.tag = genMerge.mkOption {
            type = genMerge.types.str;
            default = argand;
          };
        };
      nameTagModule =
        { name, ... }:
        {
          options.tag = genMerge.mkOption {
            type = genMerge.types.str;
            default = name;
          };
        };
      # `identityKeysForKind` returns option NAMES, not values (S4 note), so its probe is a
      # conditional option: the key set carries `marker` only when the caller's value is exactly
      # `"CALLER"`, and the returned key list is the observation.
      argandGatedModule =
        { argand, ... }:
        if argand == "CALLER" then
          {
            options.marker = genMerge.mkOption {
              type = genMerge.types.str;
              default = "hit";
            };
          }
        else
          { };
      nameGatedModule =
        { name, ... }:
        if name == "CALLER" then
          {
            options.marker = genMerge.mkOption {
              type = genMerge.types.str;
              default = "hit";
            };
          }
        else
          { };
      viaIdentityKeysForKindGated =
        mod: sa: builtins.elem "marker" (identityKeysForKind { specialArgs = sa; } (kindOfModules mod));
    in
    {
      test-evalSchema-serves-a-caller-config = {
        expr = viaEvalSchema configKind (one "config");
        expected = "CALLER";
      };
      test-evalSchema-serves-a-caller-options = {
        expr = viaEvalSchema optionsKind (one "options");
        expected = "CALLER";
      };
      test-evalSchema-serves-a-caller-prefix = {
        expr = viaEvalSchema prefixKind (one "prefix");
        expected = "CALLER";
      };
      test-mkSchemaOption-serves-a-caller-config = {
        expr = viaMkSchemaOption configKind (one "config");
        expected = "CALLER";
      };
      test-mkSchemaOption-serves-a-caller-options = {
        expr = viaMkSchemaOption optionsKind (one "options");
        expected = "CALLER";
      };
      test-mkSchemaOption-serves-a-caller-prefix = {
        expr = viaMkSchemaOption prefixKind (one "prefix");
        expected = "CALLER";
      };
      test-identityKeysForKind-serves-a-caller-prefix = {
        expr = viaIdentityKeysForKindGated (
          { prefix, ... }:
          if prefix == "CALLER" then
            {
              options.marker = genMerge.mkOption {
                type = genMerge.types.str;
                default = "hit";
              };
            }
          else
            { }
        ) (one "prefix");
        expected = true;
      };
      test-kind-tree-channels-agree-argand-and-name-survive-control = {
        expr = {
          evalSchema = {
            argand = viaEvalSchema argandTagModule (one "argand");
            name = viaEvalSchema nameTagModule (one "name");
          };
          mkSchemaOption = {
            argand = viaMkSchemaOption argandTagModule (one "argand");
            name = viaMkSchemaOption nameTagModule (one "name");
          };
          identityKeysForKind = {
            argand = viaIdentityKeysForKindGated argandGatedModule (one "argand");
            name = viaIdentityKeysForKindGated nameGatedModule (one "name");
          };
        };
        expected = {
          evalSchema = {
            argand = "CALLER";
            name = "CALLER";
          };
          mkSchemaOption = {
            argand = "CALLER";
            name = "CALLER";
          };
          identityKeysForKind = {
            argand = true;
            name = true;
          };
        };
      };
    };

  # ── a caller's base module arguments reaching an instance's own evaluation ──────────
  # gen-merge serves a caller's `config`, `options` and `prefix` as nixpkgs serves them, and an instance's
  # own modules read `config` to bind the kind argument and the identity. The instance type is a
  # `refusingSubmodule` stating `config` and `options` (gen-merge supplies no `prefix`, so a caller's is
  # served, on every route, as the no-key control's third row reads), so gen-merge refuses each by name, on presence, on every
  # route a caller's args join the instance: the type's `withArgs`, a derivation's lifted `withArgs`, and a
  # redeclaration's union in either order. The constructor's door refuses `config` first, in this
  # library's words. `configInst` (another instance's evaluated `config`) is the value a read-site check
  # cannot tell from the instance's own; presence refuses it as it refuses a marker. Beside a nixpkgs
  # `submoduleWith` stating the caller's args, gen-merge's foreign join refuses in its union
  # words where gen's relation decides; where nixpkgs' relation joins over gen's published functor, the
  # instance's own evaluation refuses in this library's words; nixpkgs' relation asking gen's exported
  # `typeMerge` reads its refusal as `already declared'. Each cell reads the TEXT; `tryEval` alone passes on
  # any refusal.
  flake.testsError.instance-caller-config =
    let
      routeHost =
        (evalSchema { } [
          {
            config.schema.host = {
              imports = [
                (
                  { host, ... }:
                  {
                    options.selfAddr = genMerge.mkOption {
                      type = genMerge.types.raw;
                      default = host.addr or "<host has no addr>";
                    };
                  }
                )
              ];
              options.addr = genMerge.mkOption { type = genMerge.types.str; };
            };
          }
        ]).host;
      plainTy = genSchema.mkInstanceType { } routeHost;
      one =
        ty:
        (genMerge.evalModuleTree { } [
          {
            options.h1 = genMerge.mkOption {
              type = ty;
              default = { };
            };
            config.h1.addr = "10.0.1.2";
          }
        ]).config.h1;
      redecl =
        first: second:
        (genMerge.evalModuleTree { } [
          { options.h1 = genMerge.mkOption { type = first; }; }
          {
            options.h1 = genMerge.mkOption {
              type = second;
              default = { };
            };
            config.h1.addr = "10.0.1.2";
          }
        ]).config.h1;
      # a nixpkgs `submoduleWith` stating the caller's args, and the same pair under nixpkgs' engine
      nsw =
        sa:
        lib.types.submoduleWith {
          modules = [ ];
          specialArgs = sa;
          shorthandOnlyDefinesConfig = true;
        };
      npRedecl =
        first: second:
        (lib.evalModules {
          modules = [
            { options.h1 = lib.mkOption { type = first; }; }
            {
              options.h1 = lib.mkOption {
                type = second;
                default = { };
              };
              config.h1.addr = "10.0.1.2";
            }
          ];
        }).config.h1;
      # another host's own evaluated `config`
      other =
        (genMerge.evalModuleTree { } [
          {
            options.h0 = genMerge.mkOption {
              type = plainTy;
              default = { };
            };
            config.h0.addr = "10.9.9.9";
          }
        ]).config.h0;
      routes = sa: {
        door = one (genSchema.mkInstanceType { specialArgs = sa; } routeHost);
        reg =
          (genMerge.evalModuleTree { } [
            {
              options.hosts = mkInstanceRegistry { specialArgs = sa; } routeHost;
              config.hosts.h1.addr = "10.0.1.2";
            }
          ]).config.hosts.h1;
        wa = one (plainTy.withArgs sa);
        derive = one ((genMerge.deriveType { } "hostD" plainTy).withArgs sa);
        redecl = redecl plainTy ((genMerge.types.submodule [ ]).withArgs sa);
        redeclr = redecl ((genMerge.types.submodule [ ]).withArgs sa) plainTy;
        foreign = redecl plainTy (nsw sa);
        foreignr = redecl (nsw sa) plainTy;
        npforeign = npRedecl plainTy (nsw sa);
        npforeignr = npRedecl (nsw sa) plainTy;
        npforeignlift =
          (lib.evalModules {
            modules = [
              { options.hs = lib.mkOption { type = genMerge.types.attrsOf plainTy; }; }
              {
                options.hs = lib.mkOption { type = lib.types.attrsOf (nsw sa); };
                config.hs.h1.addr = "10.0.1.2";
              }
            ];
          }).config.hs.h1;
        chain =
          (genMerge.evalModuleTree { } [
            { options.h1 = genMerge.mkOption { type = nsw sa; }; }
            { options.h1 = genMerge.mkOption { type = nsw { }; }; }
            {
              options.h1 = genMerge.mkOption {
                type = plainTy;
                default = { };
              };
              config.h1.addr = "10.0.1.2";
            }
          ]).config.h1;
        npchain =
          (lib.evalModules {
            modules = [
              { options.h1 = lib.mkOption { type = nsw sa; }; }
              { options.h1 = lib.mkOption { type = nsw { }; }; }
              {
                options.h1 = lib.mkOption {
                  type = plainTy;
                  default = { };
                };
                config.h1.addr = "10.0.1.2";
              }
            ];
          }).config.h1;
      };
      args = {
        config.config.marker = "CALLER";
        configInst.config = other;
        options.options.marker = "CALLER";
        # a forwarded argument set: the caller's set carries its own `specialArgs`
        fwd = {
          config = other;
          specialArgs = { };
        };
      };
      keyOf = k: if k == "configInst" then "config" else k;
      reason =
        via: k:
        "${via} supplies the base module argument `${keyOf k}' to a `submodule' that refuses it from a caller (`refusingSubmodule'): the type states it as an argument its own evaluation supplies, so a caller's value would replace the evaluation's own";
      exact = m: {
        type = "ThrownError";
        msg = "^" + escapeRegex m + "$";
      };
      door = exact "gen-schema: mkInstanceType: `specialArgs' cannot supply `config' to kind 'host': the instance's own module reads its `config' to bind the kind argument `host' and its identity, so a caller's value would replace the instance's own";
      withArgsRefusal = k: exact ("gen-merge: " + reason "`withArgs'" k);
      unionRefusal =
        k:
        exact "gen-merge: option `h1' is declared with types that do not merge (${reason "a redeclaration" k}); declared in <unknown-file>, <unknown-file>";
      instanceRefusal =
        k:
        exact "gen-schema: an instance of kind 'host' is evaluated with a caller's `${keyOf k}': the instance type states `config' and `options' as arguments its own evaluation supplies (`refusingSubmodule'), so a caller's value would replace the instance's own";
      # nixpkgs' relation asks gen's exported `typeMerge`, whose refusal it reads as no merge
      npAlreadyDeclared = exact "The option `h1' in `<unknown-file>' is already declared in `<unknown-file>'.";
      # the joined record keeps the stated keys, so the second join refuses before the instance is evaluated: gen's
      # engine names the pair, nixpkgs' the declarations
      chainRefusal = exact "gen-merge: option `h1' is declared with types that do not merge (`submodule' and `submodule'); declared in <unknown-file>, <unknown-file>, <unknown-file>";
      npChainAlreadyDeclared = exact "The option `h1' in `<unknown-file>' is already declared in `<unknown-file>' and `<unknown-file>'.";
      # route -> key -> the refusal that names it
      expect = {
        door = {
          config = door;
          options = withArgsRefusal "options";
        };
        reg = expect.door;
        wa = {
          config = withArgsRefusal "config";
          configInst = withArgsRefusal "configInst";
          options = withArgsRefusal "options";
        };
        derive = expect.wa;
        redecl = builtins.mapAttrs (k: _: unionRefusal k) expect.wa;
        redeclr = expect.redecl;
        foreign = expect.redecl;
        foreignr = expect.redecl;
        npforeign = builtins.mapAttrs (k: _: instanceRefusal k) expect.wa;
        npforeignr = builtins.mapAttrs (_: _: npAlreadyDeclared) expect.wa;
        npforeignlift = expect.npforeign;
        chain = builtins.mapAttrs (_: _: chainRefusal) (expect.wa // { fwd = null; });
        npchain = builtins.mapAttrs (_: _: npChainAlreadyDeclared) expect.chain;
      };
      served =
        sa:
        builtins.mapAttrs (_: i: [
          i.selfAddr
          (builtins.match "host:[0-9a-f]{64}" i.id_hash != null)
          (i.id_hash != other.id_hash)
        ]) (routes sa);
    in
    builtins.listToAttrs (
      builtins.concatLists (
        builtins.attrValues (
          builtins.mapAttrs (
            route: keys:
            builtins.attrValues (
              builtins.mapAttrs (k: e: {
                name = "test-${route}-refuses-a-caller-${k}-by-name";
                value = {
                  expr = ((routes args.${k}).${route}).selfAddr;
                  expectedError = e;
                };
              }) keys
            )
          ) expect
        )
      )
    )
    // {
      test-control-no-key-and-a-fresh-key-serve-the-instance-own-values-on-every-route = {
        expr = map served [
          { }
          { argand = "CALLER"; }
          { prefix.marker = "CALLER"; }
        ];
        expected =
          let
            own = [
              "10.0.1.2"
              true
              true
            ];
            all = builtins.mapAttrs (_: _: own) expect;
          in
          [
            all
            all
            all
          ];
      };
    };

  # `_identity` is a closed `lazyAttrsOf (listOf str)` leaf; the refusals it
  # owns, by message. ci/tests/identity-leaf.nix pins that each one fires, and this group pins WHICH
  # one: a foreign key names the closed record, on a strict kind, on a lax one and under `mkIf false`,
  # and a module-shaped definition refuses at the leaf's domain.
  flake.testsError.identity-leaf-refusals =
    let
      leafHost =
        (evalSchema { } [

          {
            config.schema.host.options.addr = genMerge.mkOption { type = genMerge.types.str; };
            config.schema.host.options.role = genMerge.mkOption { type = genMerge.types.str; };
          }

        ]).host;
      identityOf =
        regOpts: v:
        (genMerge.evalModuleTree { } [

          {
            options.hosts = mkInstanceRegistry regOpts leafHost;
            config.hosts.h = {
              addr = "10.0.0.1";
              role = "web";
            }
            // v;
          }

        ]).config.hosts.h.id_hash;
    in

    {
      test-foreign-key-names-the-closed-record = {
        expr = identityOf { } { _identity.bogus = [ "x" ]; };
        expectedError = {
          type = "ThrownError";
          msg = "^gen-schema: `_identity' declares only `keys'; it does not declare `bogus'$";
        };
      };
      test-foreign-key-on-a-lax-kind-names-the-closed-record = {
        expr = identityOf { strict = false; } { _identity.bogus = [ "x" ]; };
        expectedError = {
          type = "ThrownError";
          msg = "^gen-schema: `_identity' declares only `keys'; it does not declare `bogus'$";
        };
      };
      test-conditioned-away-foreign-key-names-the-closed-record = {
        expr = identityOf { } {
          _identity = {
            keys = [ "addr" ];
            bogus = genMerge.mkIf false [ "x" ];
          };
        };
        expectedError = {
          type = "ThrownError";
          msg = "^gen-schema: `_identity' declares only `keys'; it does not declare `bogus'$";
        };
      };
      test-function-definition-refuses-at-the-domain = {
        expr = identityOf { } { _identity = { config, ... }: { keys = [ "addr" ]; }; };
        expectedError = {
          type = "ThrownError";
          msg = "^gen-merge: option `hosts\\.h\\._identity' has definitions `lazyAttrsOf' cannot consume";
        };
      };
      test-path-definition-refuses-at-the-domain = {
        expr = identityOf { } { _identity = ./test-fixtures/identity-path-definition.nix; };
        expectedError = {
          type = "ThrownError";
          msg = "^gen-merge: option `hosts\\.h\\._identity' has definitions `lazyAttrsOf' cannot consume";
        };
      };
    };

  # THE DOOR REFUSALS — `ci/tests/door-checks.nix` pins that every
  # step refuses catchably; these pin WHICH refusal fired and that it names the door (R6). One cell
  # per violation gen-prelude's checks can raise for a row in `../doors.nix`, in the row's own order;
  # a RECORD step (`options == [ ]`) has no unknown-option cell because R5 admits an extra field
  # rather than refusing it (that admission is `door-checks.nix`'s own cell), and an OPTIONS step
  # (`required == [ ]`) has no missing-field cell.
  flake.testsError.door-checks = {
    test-mkfieldvalidator-missing-required-names-the-door = {
      expr = doors.mkFieldValidator.call (builtins.removeAttrs doors.mkFieldValidator.valid [ "fields" ]);
      expectedError = {
        type = "ThrownError";
        msg = (
          "^"
          + escapeRegex (
            refusals.missingField "gen-schema.mkFieldValidator" [ "fields" "name" "check" "message" ] "fields"
          )
          + "$"
        );
      };
    };
    test-mkfieldvalidator-non-attrset-argument-names-the-door = {
      expr = doors.mkFieldValidator.call 1;
      expectedError = {
        type = "ThrownError";
        msg = (
          "^"
          + escapeRegex (
            refusals.recordNotASet "gen-schema.mkFieldValidator" [ "fields" "name" "check" "message" ] 1
          )
          + "$"
        );
      };
    };

    test-mkvalidator-missing-required-names-the-door = {
      expr = doors.mkValidator.call (builtins.removeAttrs doors.mkValidator.valid [ "name" ]);
      expectedError = {
        type = "ThrownError";
        msg = (
          "^"
          + escapeRegex (refusals.missingField "gen-schema.mkValidator" [ "name" "pred" "message" ] "name")
          + "$"
        );
      };
    };
    test-mkvalidator-non-attrset-argument-names-the-door = {
      expr = doors.mkValidator.call 1;
      expectedError = {
        type = "ThrownError";
        msg = (
          "^"
          + escapeRegex (refusals.recordNotASet "gen-schema.mkValidator" [ "name" "pred" "message" ] 1)
          + "$"
        );
      };
    };

    test-schemafn-missing-required-names-the-door = {
      expr = doors.schemaFn.call (builtins.removeAttrs doors.schemaFn.valid [ "description" ]);
      expectedError = {
        type = "ThrownError";
        msg = (
          "^"
          + escapeRegex (
            refusals.missingField "gen-schema.schemaFn" [ "description" "type" "fn" ] "description"
          )
          + "$"
        );
      };
    };
    test-schemafn-non-attrset-argument-names-the-door = {
      expr = doors.schemaFn.call 1;
      expectedError = {
        type = "ThrownError";
        msg = (
          "^"
          + escapeRegex (refusals.recordNotASet "gen-schema.schemaFn" [ "description" "type" "fn" ] 1)
          + "$"
        );
      };
    };

    test-mkmixin-non-attrset-argument-names-the-door = {
      expr = doors.mkMixin.call 1;
      expectedError = {
        type = "ThrownError";
        msg = (
          "^"
          + escapeRegex (
            refusals.optionsNotASet "gen-schema.mkMixin" [ "requires" "provides" "kinds" "name" ] 1
          )
          + "$"
        );
      };
    };
    test-mkmixin-unknown-option-names-the-door = {
      expr = doors.mkMixin.call (doors.mkMixin.valid // { bogus = 1; });
      expectedError = {
        type = "ThrownError";
        msg = (
          "^"
          + escapeRegex (
            refusals.unknownOption "gen-schema.mkMixin" [ "requires" "provides" "kinds" "name" ] "bogus"
          )
          + "$"
        );
      };
    };

    test-evalschema-non-attrset-argument-names-the-door = {
      expr = doors.evalSchema.call 1;
      expectedError = {
        type = "ThrownError";
        msg = (
          "^"
          + escapeRegex (refusals.optionsNotASet "gen-schema.evalSchema" [ "schemaOption" "specialArgs" ] 1)
          + "$"
        );
      };
    };
    test-evalschema-unknown-option-names-the-door = {
      expr = doors.evalSchema.call (doors.evalSchema.valid // { bogus = 1; });
      expectedError = {
        type = "ThrownError";
        msg = (
          "^"
          + escapeRegex (
            refusals.unknownOption "gen-schema.evalSchema" [ "schemaOption" "specialArgs" ] "bogus"
          )
          + "$"
        );
      };
    };

    test-identitykeysforkind-non-attrset-argument-names-the-door = {
      expr = doors.identityKeysForKind.call 1;
      expectedError = {
        type = "ThrownError";
        msg = (
          "^"
          + escapeRegex (refusals.optionsNotASet "gen-schema.identityKeysForKind" [ "specialArgs" ] 1)
          + "$"
        );
      };
    };
    test-identitykeysforkind-unknown-option-names-the-door = {
      expr = doors.identityKeysForKind.call (doors.identityKeysForKind.valid // { bogus = 1; });
      expectedError = {
        type = "ThrownError";
        msg = (
          "^"
          + escapeRegex (refusals.unknownOption "gen-schema.identityKeysForKind" [ "specialArgs" ] "bogus")
          + "$"
        );
      };
    };

    test-mkschemaentrytype-non-attrset-argument-names-the-door = {
      expr = doors.mkSchemaEntryType.call 1;
      expectedError = {
        type = "ThrownError";
        msg = (
          "^"
          + escapeRegex (
            refusals.optionsNotASet "gen-schema.mkSchemaEntryType" [
              "baseModule"
              "collections"
              "computed"
              "mixins"
              "mkType"
              "strict"
              "keySemantics"
              "specialArgs"
            ] 1
          )
          + "$"
        );
      };
    };
    test-mkschemaentrytype-unknown-option-names-the-door = {
      expr = doors.mkSchemaEntryType.call (doors.mkSchemaEntryType.valid // { bogus = 1; });
      expectedError = {
        type = "ThrownError";
        msg = (
          "^"
          + escapeRegex (
            refusals.unknownOption "gen-schema.mkSchemaEntryType" [
              "baseModule"
              "collections"
              "computed"
              "mixins"
              "mkType"
              "strict"
              "keySemantics"
              "specialArgs"
            ] "bogus"
          )
          + "$"
        );
      };
    };

    test-mkschemaoption-non-attrset-argument-names-the-door = {
      expr = doors.mkSchemaOption.call 1;
      expectedError = {
        type = "ThrownError";
        msg = (
          "^"
          + escapeRegex (
            refusals.optionsNotASet "gen-schema.mkSchemaOption" [
              "baseModule"
              "collections"
              "computed"
              "mixins"
              "mkType"
              "strict"
              "keySemantics"
              "specialArgs"
            ] 1
          )
          + "$"
        );
      };
    };
    test-mkschemaoption-unknown-option-names-the-door = {
      expr = doors.mkSchemaOption.call (doors.mkSchemaOption.valid // { bogus = 1; });
      expectedError = {
        type = "ThrownError";
        msg = (
          "^"
          + escapeRegex (
            refusals.unknownOption "gen-schema.mkSchemaOption" [
              "baseModule"
              "collections"
              "computed"
              "mixins"
              "mkType"
              "strict"
              "keySemantics"
              "specialArgs"
            ] "bogus"
          )
          + "$"
        );
      };
    };

    test-mkinstancetype-non-attrset-argument-names-the-door = {
      expr = doors.mkInstanceType.call 1;
      expectedError = {
        type = "ThrownError";
        msg = (
          "^"
          + escapeRegex (
            refusals.optionsNotASet "gen-schema.mkInstanceType" [
              "extraModules"
              "strict"
              "specialArgs"
              "nameOption"
            ] 1
          )
          + "$"
        );
      };
    };
    test-mkinstancetype-unknown-option-names-the-door = {
      expr = doors.mkInstanceType.call (doors.mkInstanceType.valid // { bogus = 1; });
      expectedError = {
        type = "ThrownError";
        msg = (
          "^"
          + escapeRegex (
            refusals.unknownOption "gen-schema.mkInstanceType" [
              "extraModules"
              "strict"
              "specialArgs"
              "nameOption"
            ] "bogus"
          )
          + "$"
        );
      };
    };

    test-mkinstanceregistry-non-attrset-argument-names-the-door = {
      expr = doors.mkInstanceRegistry.call 1;
      expectedError = {
        type = "ThrownError";
        msg = (
          "^"
          + escapeRegex (
            refusals.optionsNotASet "gen-schema.mkInstanceRegistry" [
              "extraModules"
              "refs"
              "ownRefs"
              "refinements"
              "strict"
              "description"
              "derive"
              "deriveEither"
              "specialArgs"
              "nameOption"
            ] 1
          )
          + "$"
        );
      };
    };
    test-mkinstanceregistry-unknown-option-names-the-door = {
      expr = doors.mkInstanceRegistry.call (doors.mkInstanceRegistry.valid // { bogus = 1; });
      expectedError = {
        type = "ThrownError";
        msg = (
          "^"
          + escapeRegex (
            refusals.unknownOption "gen-schema.mkInstanceRegistry" [
              "extraModules"
              "refs"
              "ownRefs"
              "refinements"
              "strict"
              "description"
              "derive"
              "deriveEither"
              "specialArgs"
              "nameOption"
            ] "bogus"
          )
          + "$"
        );
      };
    };

    test-mkcodec-non-attrset-argument-names-the-door = {
      expr = doors.mkCodec.call 1;
      expectedError = {
        type = "ThrownError";
        msg = (
          "^"
          + escapeRegex (refusals.optionsNotASet "gen-schema.mkCodec" [ "fields" "types" "excludeFields" ] 1)
          + "$"
        );
      };
    };
    test-mkcodec-unknown-option-names-the-door = {
      expr = doors.mkCodec.call (doors.mkCodec.valid // { bogus = 1; });
      expectedError = {
        type = "ThrownError";
        msg = (
          "^"
          + escapeRegex (
            refusals.unknownOption "gen-schema.mkCodec" [ "fields" "types" "excludeFields" ] "bogus"
          )
          + "$"
        );
      };
    };

    test-constructionrelation-non-attrset-argument-names-the-door = {
      expr = doors.constructionRelation.call 1;
      expectedError = {
        type = "ThrownError";
        msg = (
          "^"
          + escapeRegex (
            refusals.optionsNotASet "gen-schema.constructionRelation" [
              "minted"
              "compared"
              "parameters"
              "join"
              "rebuild"
            ] 1
          )
          + "$"
        );
      };
    };
    # a value stated without its join would drop one operand's, so the three are given together
    test-constructionrelation-partial-parameters-refuse-by-name = {
      expr = (genSchema.constructionRelation { parameters.n = 1; } "partial" null).name;
      expectedError = {
        type = "ThrownError";
        msg = "^gen-schema\\.constructionRelation: `parameters`, `join` and `rebuild` are given together or not at all: .*$";
      };
    };
    # `name`, `mark` and `sealed` are the construction's own payload fields: a value so named would be dropped
    # from the payload and would overwrite them in the join
    test-constructionrelation-a-value-named-name-is-refused-by-name = {
      expr = genSchema.constructionRelation {
        parameters.name = "mine";
        join = _: _: { };
        rebuild = p: p;
      } "own" null;
      expectedError = {
        type = "ThrownError";
        msg = "^gen-schema\\.constructionRelation: `parameters` states `name`, `mark` or `sealed`, .*$";
      };
    };
    test-constructionrelation-a-value-named-mark-is-refused-by-name = {
      expr = genSchema.constructionRelation {
        parameters.mark = "mine";
        join = _: _: { };
        rebuild = p: p;
      } "own" null;
      expectedError = {
        type = "ThrownError";
        msg = "^gen-schema\\.constructionRelation: `parameters` states `name`, `mark` or `sealed`, .*$";
      };
    };
    test-constructionrelation-a-value-named-sealed-is-refused-by-name = {
      expr = genSchema.constructionRelation {
        parameters.sealed = "mine";
        join = _: _: { };
        rebuild = p: p;
      } "own" null;
      expectedError = {
        type = "ThrownError";
        msg = "^gen-schema\\.constructionRelation: `parameters` states `name`, `mark` or `sealed`, .*$";
      };
    };
    test-constructionrelation-null-parameters-beside-a-join-refuse-by-name = {
      expr =
        (genSchema.constructionRelation {
          parameters = null;
          join = _: _: { };
          rebuild = p: p;
        } "partial" null).name;
      expectedError = {
        type = "ThrownError";
        msg = "^gen-schema\\.constructionRelation: `parameters`, `join` and `rebuild` are given together or not at all: .*$";
      };
    };
    test-constructionrelation-a-join-answering-the-name-is-refused-by-name = {
      expr =
        let
          relation = genSchema.constructionRelation {
            minted.kind = "k";
            parameters.n = 1;
            join = _: _: { name = "forged"; };
            rebuild = p: p;
          } "own" null;
        in
        relation.binOp relation.payload relation.payload;
      expectedError = {
        type = "ThrownError";
        msg = "^gen-schema: own: `join` answers `name`, `mark` or `sealed`, .*$";
      };
    };
    test-constructionrelation-unknown-option-names-the-door = {
      expr = doors.constructionRelation.call (doors.constructionRelation.valid // { bogus = 1; });
      expectedError = {
        type = "ThrownError";
        msg = (
          "^"
          + escapeRegex (
            refusals.unknownOption "gen-schema.constructionRelation" [
              "minted"
              "compared"
              "parameters"
              "join"
              "rebuild"
            ] "bogus"
          )
          + "$"
        );
      };
    };
  };

  # A free-standing submodule's `whenEmpty.value`,
  # which no gen evaluation holds, is the bridge's one root evaluation, nixpkgs' `base.config`. A deep
  # force of a submodule-based TYPE record (here `mkInstanceType`'s) reaches that field, so it
  # resolves, as nixpkgs' deep force of a submodule type does; the value side and a shallow read are
  # untouched (`ci/tests/mktype-kind-value.nix`).
  flake.testsError.type-record-deep-force = {
    test-a-deep-force-of-a-submodule-based-type-reads-its-empty-value = {
      expr =
        let
          # every option defaulted, so the deep force reaches the type's own fields first
          kind =
            (genMerge.evalModuleTree { } [
              { options.schema = mkSchemaOption { }; }
              {
                config.schema.host.options.role = genMerge.mkOption {
                  type = genMerge.types.str;
                  default = "x";
                };
              }
            ]).config.schema.host;
        in
        # the record is deep-forced whole: a submodule type mints with its modules sealed, and no field
        # of it refuses an identity demand (gen-types `idOf` is the demand), so `whenEmpty` is reached.
        builtins.deepSeq (genSchema.mkInstanceType { } kind) true;
      expected = true;
    };
  };

  # ★ A NAME WITH A KIND-LEVEL READING WRITTEN AT A KIND ENTRY'S TOP LEVEL. Before the
  # door each of these evaluated at exit 0: the shorthand write became config for every instance and
  # the kind value went on reading its own value at the path just written. Every cell forces the mark,
  # which a kind with no instances still mints, and carries the clean kind as its control. The
  # structured cell is the one the surplus clause used to answer with "declare an option" — the
  # wrong surface — so it pins that the formal clause runs first.
  flake.testsError.construction-formal-refusals =
    let
      cleanMarks =
        (forced (kindOf { } { options.role = strOpt; }).__mint.minted).success
        && (forced (kindOf { } { role = "web"; }).__mint.minted).success;
      formalMsg =
        f:
        "^gen-schema: kind 'host': declaration key '${f}' is a construction formal of this schema — it is fixed by the call that builds the schema option [(]`mkSchemaOption`, `mkSchemaEntryType`[)], and written on a kind entry it is not read as one; pass '${f}' to that constructor, or write `config[.]${f}` for an instance field of that name, which a strict instance must declare as an option$";
      publishedMsg =
        n:
        "^gen-schema: kind 'host': declaration key '${n}' is a name gen-schema writes onto the kind value — written on a kind entry it lands on every instance, while reading `config[.]schema[.]host[.]${n}` returns the published one; write `config[.]${n}` for an instance field of that name, which a strict instance must declare as an option$";
      publishedCell = n: v: {
        expr =
          assert cleanMarks;
          (kindOf { } { ${n} = v; }).__mint.minted;
        expectedError = {
          type = "ThrownError";
          msg = publishedMsg n;
        };
      };
    in
    {
      # G5 · default branch, shorthand.
      test-formal-as-shorthand-refuses-by-name = {
        expr =
          assert cleanMarks;
          (kindOf { } { keySemantics = [ "darwin" ]; }).__mint.minted;
        expectedError = {
          type = "ThrownError";
          msg = formalMsg "keySemantics";
        };
      };

      # G6 · default branch, structured: the formal clause answers, not the surplus clause.
      test-formal-in-structured-decl-gets-the-formal-text = {
        expr =
          assert cleanMarks;
          (kindOf { } {
            options.role = strOpt;
            keySemantics = [ "darwin" ];
          }).__mint.minted;
        expectedError = {
          type = "ThrownError";
          msg = formalMsg "keySemantics";
        };
      };

      # The `mkType` branch, where clause A stands the surplus guard down: the formal door is live
      # there too. Control: the same schema's caller-owned key still comes through.
      test-formal-refuses-on-the-mkType-branch = {
        expr =
          let
            args = {
              mkType =
                { kind, ... }:
                {
                  inherit kind;
                  custom = true;
                };
            };
          in
          assert
            let
              control = builtins.tryEval (kindOf args { unreadByGenSchema = "kept"; }).custom;
            in
            control.success && control.value;
          (kindOf args { strict = false; }).custom;
        expectedError = {
          type = "ThrownError";
          msg = formalMsg "strict";
        };
      };

      # C2 · the names gen-schema writes onto the kind value that are not formals, each with its own
      # text: reading the path back returns the published plane, never the write.
      test-kind-is-a-published-name = publishedCell "kind" "forged";
      test-refs-is-a-published-name = publishedCell "refs" { forged = 1; };
      test-refinements-is-a-published-name = publishedCell "refinements" { forged = 1; };

      # G7 · a collection named for a formal would make the formal's key read as a collection.
      test-collection-named-for-a-formal-is-reserved = {
        expr =
          assert cleanMarks;
          (kindOf { collections.computed.default = [ ]; } { options.role = strOpt; }).__mint.minted;
        expectedError = {
          type = "ThrownError";
          msg = "^gen-schema: collection 'computed' is reserved — cannot be used as a collection key$";
        };
      };
    };

  # THE LINEAGE REFUSALS: the ancestor map's diamond refusal, which names the child
  # and both paths, the class check, and the composition the mark-keyed module key no longer drops.
  # Each is read at the child's COMPOSED read (an option), where `resolvedOnly` sites it, and each
  # carries its admitted twin as a live control (`ci/tests/kind-ancestors.nix` holds them as cells).
  flake.testsError.kind-lineage-refusals =
    let
      T = genMerge.types;
      intOpt = genMerge.mkOption { type = T.int; };
      openInt =
        d:
        genMerge.mkOption {
          type = T.int;
          default = d;
        };
      tree = plainTree;
      pOf = d: (tree [ { config.schema.p.options.base = openInt d; } ]).p;
      mid =
        p: o:
        (tree [
          {
            config.schema.${o} = {
              inherits = [ p ];
              options.${o} = intOpt;
            };
          }
        ]).${o};
      diamondOf =
        a: b:
        (tree [
          {
            config.schema.d.inherits = [
              a
              b
            ];
          }
        ]).d;
      p80 = pOf 80;
      dOk = diamondOf (mid p80 "x") (mid p80 "y");
      dBad = diamondOf (mid p80 "x") (mid (pOf 443) "y");

      ksBase = {
        alpha.category = "class";
      };
      baseA =
        (plainTreeWith (mkSchemaOption { keySemantics = ksBase; }) [
          { config.schema.base.options.b = intOpt; }
        ]).base;
      subUnder =
        ks:
        (plainTreeWith (mkSchemaOption { keySemantics = ks; }) [
          {
            config.schema.sub = {
              inherits = [ baseA ];
              options.extra = intOpt;
            };
          }
        ]).sub;
      subOk = subUnder (ksBase // { beta.category = "class"; });

      # one generator in two trees: `bOpt` is the only difference (a type for K2, a default for K2eq)
      gen = bOpt: {
        config.schema.root.options.r = intOpt;
        config.schema.base = {
          inherits = [ "root" ];
          options.b = bOpt;
        };
      };
      consumer =
        foreignOpt: localOpt:
        tree [
          (gen localOpt)
          {
            config.schema.sub = {
              inherits = [ (tree [ (gen foreignOpt) ]).base ];
              options.s = intOpt;
            };
          }
          {
            config.schema.x = {
              inherits = [ "base" ];
              options.xx = intOpt;
            };
          }
          {
            config.schema.d.inherits = [
              "sub"
              "x"
            ];
          }
        ];
      k2 = consumer intOpt (genMerge.mkOption { type = T.str; });
      k2eq = consumer (openInt 80) (openInt 443);

      # an ancestor sharing the declaring kind's name is a foreign kind value (in one tree a name is
      # one entry): a SELF-NAMED `base` over `baseA`, and a `base` reaching two foreign `base`s
      selfUnder =
        ks:
        (plainTreeWith (mkSchemaOption { keySemantics = ks; }) [
          {
            config.schema.base = {
              inherits = [ baseA ];
              options.extra = intOpt;
            };
          }
        ]).base;
      viaBoth =
        d:
        tree [
          (gen (openInt d))
          {
            config.schema.sub = {
              inherits = [ "base" ];
              options.s = intOpt;
            };
            config.schema.x = {
              inherits = [ "base" ];
              options.xx = intOpt;
            };
          }
        ];
      a80 = viaBoth 80;
      selfDiamond =
        x:
        (tree [
          {
            config.schema.base.inherits = [
              a80.sub
              x
            ];
          }
        ]).base;
    in
    {
      # C3 + P6 · `p` reached along two paths as two declarations of one mark: refused at the child's
      # composed read, naming the child and both paths, with `kindEq`'s sealed component.
      test-depth-2-diamond-is-refused-over-transitive-ancestors = {
        expr =
          assert (forced dOk.options.base.default).value == 80;
          dBad.options.base.default;
        expectedError = {
          type = "ThrownError";
          msg = "^gen-schema: kind 'd' reaches 'p' along d -> x -> p and along d -> y -> p: two declarations of 'p' mint one identity and are unequal only at sealed component\\(s\\) 'open.options.base.default': ";
        };
      };
      # The same refusal at the published map.
      test-depth-2-diamond-is-refused-at-the-ancestor-map = {
        expr =
          assert (forced (builtins.attrNames dOk.__kindAncestors)).success;
          builtins.attrNames dBad.__kindAncestors;
        expectedError = {
          type = "ThrownError";
          msg = "^gen-schema: kind 'd' reaches 'p' along d -> x -> p and along d -> y -> p: two declarations of 'p' ";
        };
      };
      # C2 · a subkind whose keySemantics omits a base class is refused by name, naming the kind, the
      # key and the ancestor.
      test-subkind-omitting-a-base-class-is-refused = {
        expr =
          assert (forced (builtins.attrNames subOk.options)).success;
          builtins.attrNames
            (subUnder {
              beta.category = "class";
            }).options;
        expectedError = {
          type = "ThrownError";
          msg = "^gen-schema: kind 'sub' inherits 'base', whose keySemantics declares the key 'alpha', and this kind's keySemantics does not: a subkind's keySemantics must hold every key of each ancestor's, with the same category; build this kind's schema with 'alpha' in its keySemantics as the ancestor declares it$";
        };
      };
      # C2 · the same key under another category is refused too.
      test-subkind-recategorising-a-base-class-is-refused = {
        expr =
          assert (forced (builtins.attrNames subOk.options)).success;
          builtins.attrNames
            (subUnder {
              alpha.category = "channel";
              beta.category = "class";
            }).options;
        expectedError = {
          type = "ThrownError";
          msg = "^gen-schema: kind 'sub' inherits 'base', whose keySemantics gives the key 'alpha' the category 'class', and this kind's keySemantics gives it 'channel': ";
        };
      };
      # K2 · one generator in two trees differing only in an option TYPE: equal witnesses, different
      # marks. Keyed by mark, both `base`s compose into `d`, and gen-merge refuses the conflicting
      # declaration; keyed by witness, the second was dropped and `b` read `int`, silently. The message
      # is gen-merge's and names neither `d` nor the trees (residue: the option-type merge has no kind
      # in scope). Control: `x`, which reaches only the local `base`, composes.
      test-differing-mark-parents-are-not-dropped-by-the-module-key = {
        expr =
          assert (forced k2.x.options.b.type.name).value == "string";
          k2.d.options.b.type.name;
        expectedError = {
          type = "ThrownError";
          msg = "^gen-merge: option `b' is declared with types that do not merge";
        };
      };
      # K2eq · the same topology, the two `base`s differing only in an option DEFAULT: marks and
      # witnesses both collide, so they share a module key and `d` composed one of them silently.
      # `sub`'s `inherits` decides the foreign `base` against the tree's own by `kindEq`, which
      # refuses the pair at `d`'s composed read, before the ancestor map's fold meets it.
      test-equal-mark-parents-are-refused-by-kind-eq = {
        expr =
          assert (forced k2eq.x.options.b.default).value == 443;
          k2eq.d.options.b.default;
        expectedError = {
          type = "ThrownError";
          msg = "^gen-schema: kindEq: two declarations of 'base' mint one identity and are unequal only at sealed component\\(s\\) 'open.options.b.default': ";
        };
      };
      # An ancestor named as the kind is named as the foreign kind value, at the class check and at
      # the fold's diamond, so the text never reads as a kind inheriting itself.
      test-self-named-subkind-omitting-a-base-class-names-the-foreign-value = {
        expr =
          assert
            (forced (builtins.attrNames (selfUnder (ksBase // { beta.category = "class"; })).options)).success;
          builtins.attrNames (selfUnder { beta.category = "class"; }).options;
        expectedError = {
          type = "ThrownError";
          msg = "^gen-schema: kind 'base' inherits the foreign kind value 'base', whose keySemantics declares the key 'alpha', and this kind's keySemantics does not: ";
        };
      };
      test-diamond-over-a-same-named-ancestor-names-the-foreign-value = {
        expr =
          assert (forced (selfDiamond a80.x).options.b.default).value == 80;
          (selfDiamond (viaBoth 443).x).options.b.default;
        expectedError = {
          type = "ThrownError";
          msg = "^gen-schema: kind 'base' reaches the foreign kind value 'base' along base -> sub -> base and along base -> x -> base: two declarations of 'base' mint one identity and are unequal only at sealed component\\(s\\) 'open.options.b.default': ";
        };
      };
    };

  # ★ THE SAME NAMES IN A MODULE THE KIND ENTRY IMPORTS. The entry's defs carry
  # `entryReservation`, so gen-merge's collector refuses the name with this library's text and the
  # module's attribution. Before the door each cell read the mark at exit 0: the write landed on
  # every instance. Each carries the clean kind and an ordinary imported option as its control.
  flake.testsError.imports-route-refusals =
    let
      int7 = genMerge.mkOption {
        type = genMerge.types.int;
        default = 7;
      };
      controls =
        (forced (kindOf { } { options.role = strOpt; }).__mint.minted).success
        && (forced (kindOf { } { imports = [ { options.priority = int7; } ]; }).__mint.minted).success
        && (forced (kindOf { } ({ ... }: { imports = [ { options.priority = int7; } ]; })).__mint.minted)
          .success;
      formalMsg =
        f: file:
        "^gen-schema: kind 'host': declaration key '${f}' is a construction formal of this schema, written in a module this kind entry imports — it is fixed by the call that builds the schema option [(]`mkSchemaOption`, `mkSchemaEntryType`[)], and written there it is not read as one; pass '${f}' to that constructor, or write `config[.]${f}` for an instance field of that name, which a strict instance must declare as an option [(]module `${file}'[)]$";
      publishedMsg =
        n: file:
        "^gen-schema: kind 'host': declaration key '${n}' is a name gen-schema writes onto the kind value, written in a module this kind entry imports — there it lands on every instance, while reading `config[.]schema[.]host[.]${n}` returns the published one; write `config[.]${n}` for an instance field of that name, which a strict instance must declare as an option [(]module `${file}'[)]$";
    in
    {
      # A formal two `imports` away, on the default branch.
      test-nested-imports-formal-refuses-by-name = {
        expr =
          assert controls;
          (kindOf { } { imports = [ { imports = [ { keySemantics = [ "darwin" ]; } ]; } ]; }).__mint.minted;
        expectedError = {
          type = "ThrownError";
          msg = formalMsg "keySemantics" "[^']*";
        };
      };
      # A published name through a PATH module, whose attribution is the file.
      test-path-module-published-name-names-the-file = {
        expr =
          assert controls;
          (kindOf { } { imports = [ ./test-fixtures/imports-route-refs.nix ]; }).__mint.minted;
        expectedError = {
          type = "ThrownError";
          msg = publishedMsg "refs" "/[^']*/test-fixtures/imports-route-refs[.]nix";
        };
      };
      # A def carrying its own `__reservedKeys` beside an imports-route formal does not void the
      # reservation: the wrapper's record is read first (record-first precedence).
      # The forged marker with an ordinary import is read as before (the cell's control).
      test-def-forging-its-own-reservation-still-refuses-by-name = {
        expr =
          assert controls;
          assert
            (forced
              (kindOf { } {
                __reservedKeys.names = { };
                imports = [ { options.priority = int7; } ];
              }).__mint.minted
            ).success;
          (kindOf { } {
            __reservedKeys.names = { };
            imports = [ { keySemantics = [ "darwin" ]; } ];
          }).__mint.minted;
        expectedError = {
          type = "ThrownError";
          msg = formalMsg "keySemantics" "[^']*";
        };
      };
      # Over a gen-merge that does not read a functor module's record, the reservation would be dropped
      # silently; a kind whose entry imports a module refuses by name, naming the protocol it requires.
      test-gen-merge-without-the-record-carrier-refused-by-name =
        let
          withoutRecord = genMerge // {
            moduleSyntax = removeAttrs genMerge.moduleSyntax [ "functorRecord" ];
          };
          oldSchema = import ../lib {
            inherit prelude;
            graph = genGraph;
            merge = withoutRecord;
            algebra = genAlgebra;
            identity = genIdentity;
          };
        in
        {
          expr =
            assert controls;
            (genMerge.evalModuleTree { } [
              { options.schema = oldSchema.mkSchemaOption { }; }
              {
                config.schema.host = {
                  options.role = strOpt;
                  imports = [ { options.priority = strOpt; } ];
                };
              }
            ]).config.schema.host.__mint.minted;
          expectedError = {
            type = "ThrownError";
            msg = "^gen-schema: kind 'host' reserves its construction formals in every module its entry imports, on the record of the module it wraps each definition in \\(`__reservedKeys'\\), and the gen-merge it is evaluated with does not read that record \\(its `moduleSyntax\\.functorRecord' does not list `__reservedKeys'\\)\\. gen-schema requires a gen-merge reading the reservation off a functor module's record; .*$";
          };
        };
      # A FUNCTION entry def importing a formal: the def is wrapped (an applied function's result
      # would drop an in-place marker). This is the default branch's twin of gen-aspects' functor-def
      # cell: a functor def is refused at the entry on this branch (`__functor` is reserved there).
      test-function-def-imports-route-formal-refuses-by-name = {
        expr =
          assert controls;
          (kindOf { } ({ ... }: { imports = [ { keySemantics = [ "darwin" ]; } ]; })).__mint.minted;
        expectedError = {
          type = "ThrownError";
          msg = formalMsg "keySemantics" "[^']*";
        };
      };
    };

  # THE KIND INSTANCE COLLISION: two instances of one kind
  # declaration that share a key, imported side by side outside any kind, are compared by gen-merge's
  # key dedup with the comparison the kind publishes (`__keyEq`, the ancestor map's
  # `sealedCollisionEq`). Each cell first forces its LIVE CONTROL, one instance alone. The catchable
  # half, with the one construction imported twice, is `schema-inheritance.nix`.
  flake.testsError.kind-instance-collision =
    let
      str =
        default:
        genMerge.mkOption {
          type = genMerge.types.str;
          inherit default;
        };
      generatorOver =
        schemaOption: decl: x:
        (plainTreeWith schemaOption [
          {
            config.schema.p.options.o_p = str "p";
            config.schema.a = {
              inherits = [ "p" ];
              options.o_a = str x;
            }
            // decl;
          }
        ]).a;
      oneGenerator = generatorOver (mkSchemaOption { }) { };
      o_a = modules: (genMerge.evalModuleTree { } modules).config.o_a;
      controls = (forced (o_a [ (oneGenerator "two") ])).value == "two";
      collision = {
        type = "ThrownError";
        msg = "^gen-schema: kind 'a' is imported twice under one key: two declarations of 'a' mint one identity and are unequal only at sealed component\\(s\\) 'open\\.options\\.o_a\\.default', 'parents\\.0': ";
      };
      reserved = {
        type = "ThrownError";
        msg = "^gen-schema: kind 'a': declaration key '__keyEq' is reserved — gen-schema publishes the key comparison of every kind, beside the key it derives from the kind's mark, and a declaration does not choose it$";
      };
      smuggled = {
        __keyEq = {
          subject = null;
          decide = _: _: true;
        };
      };
      protocolRefusal = "^gen-schema: kind 'a' publishes its node key `__moduleKey' and the key comparison `__keyEq' \\(with its `key', `onDistinct' and `conflicts'\\) on its record, and the gen-merge it is evaluated with does not read them there \\(its `moduleSyntax\\.functorRecord' does not list both `__moduleKey' and `__keyEq', or its `moduleSyntax\\.keyEqFields' does not list `key', `onDistinct' and `conflicts'\\)\\. gen-schema requires a gen-merge carrying the `__moduleKey' node-key and `__keyEq' key-comparison protocol; .*$";
      # gen-schema over a gen-merge whose functor-record list does not carry `__keyEq`: the pairing
      # an older gen-merge makes.
      withoutProtocol = genMerge // {
        moduleSyntax = genMerge.moduleSyntax // {
          functorRecord = builtins.filter (k: k != "__keyEq") genMerge.moduleSyntax.functorRecord;
        };
      };
      # ... and one whose key-comparison field list does not carry `onDistinct`: an engine that would
      # read the record but never the fold it opts into.
      withoutFields = genMerge // {
        moduleSyntax = genMerge.moduleSyntax // {
          keyEqFields = builtins.filter (k: k != "onDistinct") genMerge.moduleSyntax.keyEqFields;
        };
      };
      fieldsSchema = import ../lib {
        inherit prelude;
        graph = genGraph;
        merge = withoutFields;
        algebra = genAlgebra;
        identity = genIdentity;
      };
      oldSchema = import ../lib {
        inherit prelude;
        graph = genGraph;
        merge = withoutProtocol;
        algebra = genAlgebra;
        identity = genIdentity;
      };
    in
    {
      test-two-constructions-side-by-side-refused-by-name = {
        expr =
          assert controls;
          o_a [
            (oneGenerator "one")
            (oneGenerator "two")
          ];
        expectedError = collision;
      };
      test-two-constructions-other-order-refused-by-name = {
        expr =
          assert controls;
          o_a [
            (oneGenerator "two")
            (oneGenerator "one")
          ];
        expectedError = collision;
      };
      # Two constructions whose values are EQUAL are refused by the same text: it names them separate
      # constructions compared by seal, and never says that their values differ (O1, gate P3).
      test-two-constructions-with-equal-values-refused-by-name = {
        expr =
          assert controls;
          o_a [
            (oneGenerator "one")
            (oneGenerator "one")
          ];
        expectedError = collision;
      };
      # A kind declaration may not choose its own comparison: refused at the declaration, keyed or not.
      test-declaration-carrying-key-eq-refused-by-name = {
        expr =
          assert controls;
          o_a [ (generatorOver (mkSchemaOption { }) smuggled "one") ];
        expectedError = reserved;
      };
      test-declaration-carrying-key-and-key-eq-refused-by-name = {
        expr =
          assert controls;
          o_a [ (generatorOver (mkSchemaOption { }) (smuggled // { key = "mine"; }) "one") ];
        expectedError = reserved;
      };
      # Over a gen-merge that does not read `__keyEq` off a functor record, a kind
      # is refused by name, naming the protocol it requires, where the comparison would otherwise go
      # unread and a shared key be deduplicated silently.
      test-gen-merge-without-the-protocol-refused-by-name = {
        expr =
          assert controls;
          o_a [ (generatorOver (oldSchema.mkSchemaOption { }) { } "one") ];
        expectedError = {
          type = "ThrownError";
          msg = protocolRefusal;
        };
      };
      # The same over a gen-merge that reads the record and not the comparison's `onDistinct`.
      test-gen-merge-without-the-key-eq-fields-refused-by-name = {
        expr =
          assert controls;
          o_a [ (generatorOver (fieldsSchema.mkSchemaOption { }) { } "one") ];
        expectedError = {
          type = "ThrownError";
          msg = protocolRefusal;
        };
      };
    };

  # THE WALK'S REFUSAL ON A WITNESS COLLISION. One declaration applied in two trees
  # gives two kinds one content witness, so an acyclic chain through them and a genuine cycle through
  # them meet the walk identically. Both cells read the same refusal, which names both readings and
  # the remedy; `ci/tests/kind-witness-collision.nix` holds the remedy's admitted twin.
  flake.testsError.witness-collision-refusals =
    let
      intOpt = genMerge.mkOption { type = genMerge.types.int; };
      layer = name: parent: o: {
        config.schema.${name} = {
          inherits = [ parent ];
          options.${o} = intOpt;
        };
      };
      m0 = plainTree [ { config.schema.mid.options.m = intOpt; } ];
      u1 = plainTree [ (layer "base" m0.mid "x") ];
      m1 = plainTree [ (layer "mid" u1.base "m2") ];
      u2 = plainTree [ (layer "base" m1.mid "x") ];
      gA = plainTree [ (layer "base" gB.base "x") ];
      gB = plainTree [ (layer "base" gA.base "x") ];
      tagged =
        tag: name: parent: o:
        layer name parent o // { _file = "layer:${tag}"; };
      tA = plainTree [ (tagged "g" "base" tB.base "x") ];
      tB = plainTree [ (tagged "g" "base" tA.base "x") ];
      b0 = plainTree [ { config.schema.base.options.b = intOpt; } ];
      # options through the kind entry's own `imports` are not directly declared, so the witness does
      # not read them: `y1` and `y2` differ, and the two applications still collide
      ilayer = parent: extra: {
        config.schema.base = {
          inherits = [ parent ];
          imports = [ extra ];
        };
      };
      i1 = plainTree [ (ilayer b0.base { options.y1 = intOpt; }) ];
      i2 = plainTree [ (ilayer i1.base { options.y2 = intOpt; }) ];
      # one module FILE applied in two trees: a module imported by path is named by the `_file` its
      # own content sets, else its path, so a `_file` on a module importing it does not separate the
      # two
      byPath =
        file: args:
        (genMerge.evalModuleTree {
          specialArgs = args // {
            inherit intOpt;
          };
        } ([ { options.schema = mkSchemaOption { }; } ] ++ [ file ])).config.schema;
      sw1 = byPath {
        _file = "w1";
        imports = [ ./test-fixtures/shared-layer.nix ];
      } { parent = b0.base; };
      sw2 = byPath {
        _file = "w2";
        imports = [ ./test-fixtures/shared-layer.nix ];
      } { parent = sw1.base; };
      # THE ENUMERATED MISS (ADR-0025 item 1): `k` reaches itself only through `x2`, whose witness twin
      # `x1` (no cycle behind it) the walk visits first and so skips `x2`; the twin given its own
      # `_file` is visited, and the cycle is refused by name
      xl = parent: {
        config.schema.x = {
          inherits = [ parent ];
          options.o = intOpt;
        };
      };
      vK =
        x1Tag:
        let
          p1 = plainTree [ { config.schema.p.options.p1 = intOpt; } ];
          x1 = plainTree [ (xl p1.p // x1Tag) ];
          a = plainTree [
            {
              config.schema.a = {
                inherits = [ x1.x ];
                options.oa = intOpt;
              };
            }
          ];
          p2 = plainTree [
            {
              config.schema.p = {
                inherits = [ k.k ];
                options.p2 = intOpt;
              };
            }
          ];
          x2 = plainTree [ (xl p2.p) ];
          b = plainTree [
            {
              config.schema.b = {
                inherits = [ x2.x ];
                options.ob = intOpt;
              };
            }
          ];
          k = plainTree [
            {
              config.schema.k = {
                inherits = [
                  a.a
                  b.b
                ];
                options.ok = intOpt;
              };
            }
          ];
        in
        k.k;
      # THE FULLY-SHADOWED CYCLE: `a -> x2 -> b -> y2 -> a`, each member listing its twin first
      # (`x1`, `y1`, inheriting harmless same-named kinds of other trees); `sA'` lists the cycle
      # branch first, and `sAf` gives the listed-first twins their own `_file`
      hx = parent: {
        config.schema.x = {
          inherits = [ parent ];
          options.o = intOpt;
        };
      };
      hy = parent: {
        config.schema.y = {
          inherits = [ parent ];
          options.o = intOpt;
        };
      };
      shadowed =
        tag: first:
        let
          sx1 = (plainTree [ (hx (plainTree [ { config.schema.b.options.q = intOpt; } ]).b // tag) ]).x;
          sy1 = (plainTree [ (hy (plainTree [ { config.schema.a.options.p = intOpt; } ]).a // tag) ]).y;
          ta = plainTree [
            {
              config.schema.a = {
                inherits = first sx1 x2;
                options.p = intOpt;
              };
            }
          ];
          tb = plainTree [
            {
              config.schema.b = {
                inherits = first sy1 y2;
                options.q = intOpt;
              };
            }
          ];
          x2 = (plainTree [ (hx tb.b) ]).x;
          y2 = (plainTree [ (hy ta.a) ]).y;
        in
        ta;
      sA = shadowed { } (
        twin: cyc: [
          twin
          cyc
        ]
      );
      sA' = shadowed { } (
        twin: cyc: [
          cyc
          twin
        ]
      );
      sAf = shadowed { _file = "twin:1"; } (
        twin: cyc: [
          twin
          cyc
        ]
      );
      refuses = members: path: kind: {
        type = "ThrownError";
        msg = "^gen-schema: kind '${kind}' reaches a kind with its own content witness through its parents \\(${path}\\), among kinds \\[${members}\\]: either it inherits itself, an inheritance cycle, and a kind may inherit only kinds resolved in a strictly earlier pass; or two kinds named '${kind}' were declared from one source with the same parent names and the same directly declared option names, which the witness does not tell apart before composition, and giving each such module its own `_file` separates them \\(a module imported by path is named by the `_file` its own content sets, else by its path; an importing module's `_file` does not reach it\\)$";
      };
    in
    {
      test-an-acyclic-chain-through-one-declaration-names-both-readings = {
        expr = builtins.attrNames u2.base.options;
        expectedError = refuses "base mid" "base -> mid -> base" "base";
      };
      test-a-cycle-through-one-declaration-reads-the-same = {
        expr = builtins.attrNames gA.base.options;
        expectedError = refuses "base" "base -> base" "base";
      };
      test-a-cycle-through-equal-tags-reads-the-same = {
        expr = builtins.attrNames tA.base.options;
        expectedError = refuses "base" "base -> base" "base";
      };
      test-options-through-imports-are-not-read-by-the-witness = {
        expr = builtins.attrNames i2.base.options;
        expectedError = refuses "base" "base -> base" "base";
      };
      test-a-path-module-under-a-tagged-importer-still-collides = {
        expr = builtins.attrNames sw2.base.options;
        expectedError = refuses "base" "base -> base" "base";
      };
      test-a-tagged-twin-reveals-the-cycle-behind-it = {
        expr = builtins.attrNames (vK { _file = "x:1"; }).options;
        expectedError = refuses "b k p x" "k -> b -> x -> p -> k" "k";
      };
      # The walk's visited set is keyed by witness, so `k`'s walk, reaching the cycle only through the
      # second of two twins, misses it. `b`'s own walk meets `b`'s witness, and since a cycle member
      # classifies no parent, `k`'s stamp read catches `b`'s refusal and `k` meets it at composition,
      # under `b`'s name, on every evaluator.
      test-a-cycle-behind-an-untagged-twin-refuses-by-a-member = {
        expr = builtins.attrNames (vK { }).options;
        expectedError = refuses "b k p x" "b -> x -> p -> k -> b" "b";
      };
      # ★ PERMANENT ARGUED PRICE (ADR-0025 item 1; owner-ruled 2026-10-05): a cycle
      # EVERY member of which lists a witness twin first (`a` inherits `x1`
      # then `x2`, `x2` inherits `b`; `b` inherits `y1` then `y2`, `y2` inherits `a`; each twin pair
      # from one helper) is missed by every member's walk, so composition recurses uncatchably on all
      # three evaluators. Telling the twins apart needs node identity or a content comparison, which
      # is an already-released ruling applied to kinds. The control is the same shape with the cycle
      # branch listed first: the walk sees it, and it is refused by name. The remedy is provenance:
      # with each listed-first twin under its own `_file`, the walk sees the cycle and refuses it.
      test-a-fully-shadowed-cycle-aborts = {
        expr = builtins.attrNames sA.a.options;
        expectedError = {
          type = "EvalError";
          msg = "infinite recursion encountered";
        };
      };
      test-a-shadowed-cycle-with-the-cycle-branch-first-refuses = {
        expr = builtins.attrNames sA'.a.options;
        expectedError = refuses "a b x y" "a -> x -> b -> y -> a" "a";
      };
      test-a-fully-shadowed-cycle-with-tagged-twins-refuses = {
        expr = builtins.attrNames sAf.a.options;
        expectedError = refuses "a b x y" "a -> x -> b -> y -> a" "a";
      };
    };

  # A CROSS-TREE VALUE CYCLE WITH DISTINCT NAMES. `a` and `b` inherit each other's
  # kind values across two trees. A kind that merely reaches the cycle is refused under the first
  # member's own name, at every depth and through a diamond, on the composed read and on `inherits`.
  flake.testsError.cross-tree-cycle-refusals =
    let
      intOpt = genMerge.mkOption { type = genMerge.types.int; };
      refuses = members: path: kind: {
        type = "ThrownError";
        msg = "^gen-schema: kind '${kind}' reaches a kind with its own content witness through its parents \\(${path}\\), among kinds \\[${members}\\]: ";
      };
      xA = plainTree [
        {
          config.schema.a = {
            inherits = [ xB.b ];
            options.p = intOpt;
          };
        }
      ];
      xB = plainTree [
        {
          config.schema.b = {
            inherits = [ xA.a ];
            options.q = intOpt;
          };
        }
      ];
      yA = plainTree [
        {
          config.schema.a = {
            inherits = [ yC.c ];
            options.p = intOpt;
          };
        }
      ];
      yB = plainTree [
        {
          config.schema.b = {
            inherits = [ yA.a ];
            options.q = intOpt;
          };
        }
      ];
      yC = plainTree [
        {
          config.schema.c = {
            inherits = [ yB.b ];
            options.r = intOpt;
          };
        }
      ];
      kOn =
        ps:
        plainTree [
          {
            config.schema.k = {
              inherits = ps;
              options.ok = intOpt;
            };
          }
        ];
      j = (kOn [ xA.a ]).k;
      l =
        (plainTree [
          {
            config.schema.l = {
              inherits = [ xA.a ];
              options.ol = intOpt;
            };
          }
        ]).l;
      r =
        (plainTree [
          {
            config.schema.r = {
              inherits = [ xA.a ];
              options.orr = intOpt;
            };
          }
        ]).r;
      # the caller `mkType` of `inherits-value-entry-refusals`, whose result shape reads the defs
      mkType =
        {
          defs ? [ ],
          kind,
          ...
        }:
        {
          __functor = _: _: {
            imports = map (d: d.value) (builtins.filter (d: builtins.isAttrs d.value) defs);
          };
          inherit kind;
        }
        // (if builtins.length defs > 0 then { hasDefs = true; } else { });
      mA = plainTreeWith (mkSchemaOption { inherit mkType; }) [
        {
          config.schema.a = {
            inherits = [ mB.b ];
            options.p = intOpt;
          };
        }
      ];
      mB = plainTreeWith (mkSchemaOption { inherit mkType; }) [
        {
          config.schema.b = {
            inherits = [ mA.a ];
            options.q = intOpt;
          };
        }
      ];
      mTree = plainTreeWith (mkSchemaOption {
        inherit mkType;
      });
      mOn =
        t: p:
        t [
          {
            config.schema.k = {
              inherits = [ p ];
              options.ok = intOpt;
            };
          }
        ];
      mVal = mTree [
        (
          { config, ... }:
          {
            config.schema.a.inherits = [ config.schema.b ];
            config.schema.b.inherits = [ "a" ];
          }
        )
      ];
      mSelf = mTree [
        (
          { config, ... }:
          {
            config.schema.a = {
              inherits = [ config.schema.a ];
              options.p = intOpt;
            };
          }
        )
      ];
      mSA = mTree [
        {
          config.schema.s = {
            inherits = [ mSB.s ];
            options.p = intOpt;
          };
        }
      ];
      mSB = mTree [
        {
          config.schema.s = {
            inherits = [ mSA.s ];
            options.q = intOpt;
          };
        }
      ];
      # plain `a` and mkType `b` inherit each other
      pxA = plainTree [
        {
          config.schema.a = {
            inherits = [ pxB.b ];
            options.p = intOpt;
          };
        }
      ];
      pxB = mTree [
        {
          config.schema.b = {
            inherits = [ pxA.a ];
            options.q = intOpt;
          };
        }
      ];
      # a caller whose result SHAPE reads the content of the desugared parents' imports
      mkTypeImports =
        {
          defs ? [ ],
          kind,
          ...
        }:
        {
          __functor = _: _: { imports = map (d: d.value) defs; };
          inherit kind;
        }
        // (
          if builtins.any (d: builtins.isAttrs d.value && (d.value.imports or [ ]) != [ ]) defs then
            { hasImports = true; }
          else
            { }
        );
      # a SERVED caller whose result shape counts the defs past one: the old shape's per-parent count
      lenTree = plainTreeWith (mkSchemaOption {
        mkType =
          {
            defs ? [ ],
            kind,
            ...
          }@args:
          mkType args // (if builtins.length defs > 1 then { many = true; } else { });
      });
      lenA = lenTree [
        {
          config.schema.a = {
            inherits = [ lenB.b ];
            options.p = intOpt;
          };
        }
      ];
      lenB = lenTree [
        {
          config.schema.b = {
            inherits = [ lenA.a ];
            options.q = intOpt;
          };
        }
      ];
      iTree = plainTreeWith (mkSchemaOption {
        mkType = mkTypeImports;
      });
      iA = iTree [
        {
          config.schema.a = {
            inherits = [ iB.b ];
            options.p = intOpt;
          };
        }
      ];
      iB = iTree [
        {
          config.schema.b = {
            inherits = [ iA.a ];
            options.q = intOpt;
          };
        }
      ];
    in
    {
      test-a-member-refuses-by-its-own-name = {
        expr = builtins.attrNames xA.a.options;
        expectedError = refuses "a b" "a -> b -> a" "a";
      };
      test-a-kind-inheriting-a-member-refuses-by-the-member-name = {
        expr = builtins.attrNames (kOn [ xA.a ]).k.options;
        expectedError = refuses "a b" "a -> b -> a" "a";
      };
      test-a-three-tree-cycle-refuses-by-the-member-name = {
        expr = builtins.attrNames (kOn [ yA.a ]).k.options;
        expectedError = refuses "a b c" "a -> c -> b -> a" "a";
      };
      test-two-steps-from-the-cycle-refuses = {
        expr = builtins.attrNames (kOn [ j ]).k.options;
        expectedError = refuses "a b" "a -> b -> a" "a";
      };
      test-a-diamond-onto-the-cycle-refuses = {
        expr =
          builtins.attrNames
            (kOn [
              l
              r
            ]).k.options;
        expectedError = refuses "a b" "a -> b -> a" "a";
      };
      test-the-mark-refuses = {
        expr = (kOn [ xA.a ]).k.__mint.minted;
        expectedError = refuses "a b" "a -> b -> a" "a";
      };
      test-a-member-inherits-entry-refuses = {
        expr = builtins.elemAt xA.a.inherits 0;
        expectedError = refuses "a b" "a -> b -> a" "a";
      };
      test-under-evalSchema = {
        expr =
          builtins.attrNames
            (evalSchema { } [
              {
                config.schema.k = {
                  inherits = [ xA.a ];
                  options.ok = intOpt;
                };
              }
            ]).k.options;
        expectedError = refuses "a b" "a -> b -> a" "a";
      };
      # THE `mkType` ARM: the desugared parents reach the caller as ONE def whenever
      # `inherits` is non-empty, so the defs' spine reads no partner and the kind has a WHNF before
      # any parent is classified; every value cycle then meets the walk.
      test-a-cross-tree-cycle-on-the-mkType-arm-refuses = {
        expr = builtins.attrNames mA.a.options;
        expectedError = refuses "a b" "a -> b -> a" "a";
      };
      test-a-same-tree-value-cycle-on-the-mkType-arm-refuses = {
        expr = builtins.attrNames mVal.a.options;
        expectedError = refuses "a b" "a -> b -> a" "a";
      };
      test-a-self-value-on-the-mkType-arm-refuses = {
        expr = builtins.attrNames mSelf.a.options;
        expectedError = refuses "a" "a -> a" "a";
      };
      test-a-same-named-cross-tree-cycle-on-the-mkType-arm-refuses = {
        expr = builtins.attrNames mSA.s.options;
        expectedError = refuses "s" "s -> s -> s" "s";
      };
      test-a-kind-inheriting-a-mkType-member-refuses-by-the-member-name = {
        expr = builtins.attrNames (mOn mTree mA.a).k.options;
        expectedError = refuses "a b" "a -> b -> a" "a";
      };
      test-a-plain-kind-inheriting-a-mkType-member-refuses-by-the-member-name = {
        expr = builtins.attrNames (kOn [ mA.a ]).k.options;
        expectedError = refuses "a b" "a -> b -> a" "a";
      };
      test-a-cycle-across-the-two-arms-refuses = {
        expr = builtins.attrNames pxA.a.options;
        expectedError = refuses "a b" "a -> b -> a" "a";
      };
      test-the-mkType-mark-refuses = {
        expr = mA.a.__mint.minted;
        expectedError = refuses "a b" "a -> b -> a" "a";
      };
      test-a-mkType-member-inherits-entry-refuses = {
        expr = builtins.elemAt mA.a.inherits 0;
        expectedError = refuses "a b" "a -> b -> a" "a";
      };
      test-a-mkType-member-under-evalSchema-refuses = {
        expr =
          builtins.attrNames
            (evalSchema { schemaOption = mkSchemaOption { inherit mkType; }; } [
              {
                config.schema.k = {
                  inherits = [ mA.a ];
                  options.ok = intOpt;
                };
              }
            ]).k.options;
        expectedError = refuses "a b" "a -> b -> a" "a";
      };
      # A caller whose result shape reads the defs' LENGTH past the raw defs is served: the desugared
      # def is one, present iff `inherits` is non-empty, whatever the parents are.
      test-a-caller-counting-the-defs-at-its-result-shape-refuses = {
        expr = builtins.attrNames lenA.a.options;
        expectedError = refuses "a b" "a -> b -> a" "a";
      };
      # ★ ENUMERATED, NOT CLOSED (ADR-0025 item 1): a caller `mkType` whose result SHAPE reads what a
      # parent IS (the content of the desugared def's `imports`, or an `inherits` entry). While the
      # kind's key set is the caller's result key set, that reading forces each partner's WHNF at this
      # kind's own, so the two are mutually dependent before any gen-schema code runs, and it aborts
      # uncatchably on every evaluator.
      test-a-caller-reading-the-parent-imports-at-its-result-shape-aborts = {
        expr = builtins.attrNames iA.a.options;
        expectedError = {
          type = "EvalError";
          msg = "infinite recursion encountered";
        };
      };
    };

  # A deferred declaration merged where no registry binds
  # it refuses by name, naming the binding and the direct form, and a bound one keeps its own wording.
  flake.testsError.unbound-declaration-refusals =
    let
      inherit (genSchema) declarationOf setOf evalSchema;
      outside =
        type: v:
        (genMerge.evalModuleTree { } [
          { options.o = genMerge.mkOption { inherit type; }; }
          { o = v; }
        ]).config.o;
      unbound = {
        type = "ThrownError";
        msg = "^gen-schema: o.*: `declarationOf \"host\"' is unbound here\\. A deferred declaration resolves only through a registry binding .*$";
      };
      schema = evalSchema { } [
        {
          config.schema.host = { };
          config.schema.svc.options.host = genMerge.mkOption { type = declarationOf "host"; };
        }
      ];
    in
    {
      test-unbound-scalar-refused-by-name = {
        expr = outside (declarationOf "host") "nope";
        expectedError = unbound;
      };
      test-unbound-set-element-refused-by-name = {
        expr = builtins.deepSeq (outside (setOf (declarationOf "host")) [
          "a"
          "a"
        ]) null;
        expectedError = unbound;
      };
      test-unbound-refined-refused-by-name = {
        expr = outside (genSchema.refined (declarationOf "host") {
          check = _: true;
          message = "any";
        }) "a";
        expectedError = unbound;
      };
      test-bound-dangling-keeps-its-wording = {
        expr =
          (genMerge.evalModuleTree { } [
            (
              { config, ... }:
              {
                options.hosts = mkInstanceRegistry { } schema.host;
                options.svcs = mkInstanceRegistry { refs.host = config.hosts; } schema.svc;
                config.hosts.a = { };
                config.svcs.s.host = "nope";
              }
            )
          ]).config.svcs.s.host.name;
        expectedError = {
          type = "ThrownError";
          msg = "^gen-schema: ref field 'host' on kind 'svc': reference 'nope' not found in instance registry \\(available: a\\)$";
        };
      };
    };

  # The registry binding walks attrsOf / lazyAttrsOf and refuses every other container that
  # wraps a declaration BY NAME, naming the field, the kind and the container.
  flake.testsError.unwalked-container-refusals =
    let
      inherit (genSchema) declarationOf setOf evalSchema;
      T = genMerge.types;
      D = declarationOf "host";
      FT = lib.types;
      read =
        {
          type,
          value,
          bind ? (hosts: hosts),
        }:
        let
          schema = evalSchema { } [
            {
              config.schema.host = { };
              config.schema.svc.options.f = genMerge.mkOption { inherit type; } // {
                coerce = (bind { }) ? coerce;
              };
            }
          ];
        in
        builtins.deepSeq
          (genMerge.evalModuleTree { } [
            (
              { config, ... }:
              {
                options.hosts = mkInstanceRegistry { } schema.host;
                options.svcs = mkInstanceRegistry { refs.f = bind config.hosts; } schema.svc;
                config.hosts.a = { };
                config.hosts.b = { };
                config.svcs.s.f = value;
              }
            )
          ]).config.svcs.s.f
          null;
      thrown = msg: {
        type = "ThrownError";
        inherit msg;
      };
      unwalked =
        name:
        thrown "^gen-schema: ref field 'f' on kind 'svc': its type wraps its declaration in `${name}', which the registry binding does not walk \\(walked: nullOr, listOf, setOf, attrsOf, lazyAttrsOf, refined\\)\\. Declare the field with one of those\\.$";
    in
    {
      test-attrsof-dangling-key-refused = {
        expr = read {
          type = T.attrsOf D;
          value.x = "nope";
        };
        expectedError = thrown "^gen-schema: ref field 'f' on kind 'svc': reference 'nope' not found in instance registry";
      };
      # A set of non-instances cannot be deduplicated: admitted at construction, refused at the first value.
      test-setof-attrsof-refused-at-first-value = {
        expr = read {
          type = setOf (T.attrsOf D);
          value = [ { x = "a"; } ];
        };
        expectedError = thrown "dedupByHash: element missing id_hash";
      };
      test-attrsof-list-returning-custom-coerce-refused = {
        expr = read {
          type = T.attrsOf D;
          value.x = "a";
          bind = hosts: {
            instances = hosts;
            coerce = default: _: [ default ];
          };
        };
        expectedError = thrown "custom coerce returned a list in scalar context";
      };
      test-functionto-refused-by-name = {
        expr = read {
          type = FT.functionTo D;
          value = _: "a";
        };
        expectedError = unwalked "functionTo";
      };
      test-uniq-refused-by-name = {
        expr = read {
          type = FT.uniq D;
          value = "a";
        };
        expectedError = unwalked "unique";
      };
      # A nixpkgs attrsOf over the declaration is not refused: the binding's redeclaration over gen-merge's
      # attrsOf of the bound leaf merges with it as two nixpkgs attrsOf declarations merge (gen-merge
      # publishes attrsOf under attrsWith, as nixpkgs). The two declarations serve nixpkgs' own value for
      # them, and the registry field serves that value resolved: `x` is host `a`'s instance.
      test-foreign-attrsof-serves-nixpkgs-value =
        let
          B = D.functor.type { bound = true; };
          decls = kindAttrsOf: boundAttrsOf: mkOption: [
            { options.f = mkOption { type = kindAttrsOf D; }; }
            { options.f = mkOption { type = boundAttrsOf B; }; }
            { config.f.x = "a"; }
          ];
          schema = evalSchema { } [
            {
              config.schema.host = { };
              config.schema.svc.options.f = genMerge.mkOption { type = FT.attrsOf D; };
            }
          ];
          served =
            (genMerge.evalModuleTree { } [
              (
                { config, ... }:
                {
                  options.hosts = mkInstanceRegistry { } schema.host;
                  options.svcs = mkInstanceRegistry { refs.f = config.hosts; } schema.svc;
                  config.hosts.a = { };
                  config.hosts.b = { };
                  config.svcs.s.f.x = "a";
                }
              )
            ]).config;
        in
        {
          expr = {
            merged = (genMerge.evalModuleTree { } (decls FT.attrsOf T.attrsOf genMerge.mkOption)).config.f;
            resolved = builtins.mapAttrs (_: v: v.id_hash) served.svcs.s.f;
          };
          expected = {
            merged = (lib.evalModules { modules = decls FT.attrsOf FT.attrsOf lib.mkOption; }).config.f;
            resolved.x = served.hosts.a.id_hash;
          };
        };
    };

  # THE PRE-L4 REGISTRY CALL, `mkInstanceRegistry <kind> { … }`, under the options-first door.
  # Two of its three spellings are refused by name, both at the door: the kind lands in the options
  # slot, so `__functor` is refused as an unknown option, whether the kind is read through a module's
  # own `config` or comes from a closed evaluation. The third, a `let` knot reading the SAME evaluation's `config`, aborts uncatchably on every
  # evaluator, an argued exception under ADR-0025 item 1: telling the kind operand from an options
  # set needs a read of an operand, and the option record's WHNF is in the declaration spine that
  # same `config` waits on. Reading the first operand aborts on this order's knot, reading the second
  # aborts on the options-first order's knot, and reading neither admits a misspelt option silently
  # on a registry nothing reads (`lib/instance.nix`, at the door). A kind read from the evaluation
  # the registry is declared in is the retired crossing in either order; these cells pin only how
  # the pre-L4 order fails, and teach neither spelling.
  flake.testsError.pre-l4-registry-call =
    let
      str = genMerge.mkOption { type = genMerge.types.str; };
      kindDecl = {
        options.schema = mkSchemaOption { };
        config.schema.host.options.addr = str;
      };
      inst = {
        config.hosts.h1.addr = "10.0.0.1";
      };
    in
    {
      test-the-pre-l4-call-through-a-let-knot-aborts = {
        expr =
          let
            eval = genMerge.evalModuleTree { } [
              kindDecl
              { options.hosts = mkInstanceRegistry eval.config.schema.host { }; }
              inst
            ];
          in
          eval.config.hosts.h1.addr;
        expectedError = {
          type = "EvalError";
          msg = "infinite recursion encountered";
        };
      };
      test-the-pre-l4-call-with-a-module-config-kind-refuses = {
        expr =
          (genMerge.evalModuleTree { } [
            kindDecl
            ({ config, ... }: { options.hosts = mkInstanceRegistry config.schema.host { }; })
            inst
          ]).config.hosts.h1.addr;
        expectedError = {
          type = "ThrownError";
          msg =
            "^"
            + escapeRegex (
              refusals.unknownOption "gen-schema.mkInstanceRegistry" [
                "extraModules"
                "refs"
                "ownRefs"
                "refinements"
                "strict"
                "description"
                "derive"
                "deriveEither"
                "specialArgs"
                "nameOption"
              ] "__functor"
            )
            + "$";
        };
      };
      test-the-pre-l4-call-with-a-closed-kind-refuses = {
        expr =
          (genMerge.evalModuleTree { } [
            {
              options.hosts =
                mkInstanceRegistry (genMerge.evalModuleTree { } [ kindDecl ]).config.schema.host
                  { };
            }
            inst
          ]).config.hosts.h1.addr;
        expectedError = {
          type = "ThrownError";
          msg =
            "^"
            + escapeRegex (
              refusals.unknownOption "gen-schema.mkInstanceRegistry" [
                "extraModules"
                "refs"
                "ownRefs"
                "refinements"
                "strict"
                "description"
                "derive"
                "deriveEither"
                "specialArgs"
                "nameOption"
              ] "__functor"
            )
            + "$";
        };
      };
      # The raw `.default` read bypasses `apply`; the lazy default refuses a non-kind
      # by name where it once returned `{ }` (a declared exception, now closed).
      test-a-raw-default-read-on-a-non-kind-refuses = {
        expr = (mkInstanceRegistry { description = "d"; } { no = "kind"; }).default;
        expectedError = {
          type = "ThrownError";
          msg = "^gen-schema: mkInstanceRegistry: expected a kind value carrying a mint-backed mark \\(`__mint.minted`\\); got an attrset with no mark$";
        };
      };
    };

  # THE KNOB, shape 3. An instance VALUE decides its own kind
  # (`config.reg.h1.addr == …`), on the registry and on its `mkInstanceType` sibling alike. ★ ENUMERATED,
  # NOT CLOSED (ADR-0025 item 1): the instance's value exists only once its element has imported the
  # kind, so the kind's definition re-enters a value under construction. It is the module fixpoint's
  # own value cycle (`config.a = config.b; config.b = config.a` aborts the same way in gen-merge with no
  # gen-schema in it), the price ADR-0008 §3 records for every non-`circular` attribute cycle; the
  # route that would close it is a named re-entry guard on that value, which no check gen-schema can
  # run first supplies. Shapes 1 and 2 compose: `tests/instance-knob.nix`.
  flake.testsError.knob-instance-value-decides-its-kind =
    let
      M = genMerge;
      kindDecl = {
        options.schema = mkSchemaOption { };
        config.schema.host.options.addr = M.mkOption { type = M.types.str; };
      };
      inst.config.reg.h1.addr = "10.0.0.1";
      byValue =
        { config, ... }:
        {
          config.schema.host =
            if config.reg.h1.addr == "10.0.0.1" then
              {
                options.extra = M.mkOption {
                  type = M.types.str;
                  default = "x";
                };
              }
            else
              { };
        };
      aborts = {
        type = "EvalError";
        msg = "infinite recursion encountered";
      };
    in
    {
      test-on-the-registry-aborts = {
        expr =
          builtins.attrNames
            (M.evalModuleTree { } [
              kindDecl
              ({ config, ... }: { options.reg = mkInstanceRegistry { } config.schema.host; })
              inst
              byValue
            ]).config.reg.h1;
        expectedError = aborts;
      };
      test-on-the-sibling-aborts = {
        expr =
          builtins.attrNames
            (M.evalModuleTree { } [
              kindDecl
              (
                { config, ... }:
                {
                  options.reg = M.mkOption {
                    type = M.types.attrsOf (genSchema.mkInstanceType { } config.schema.host);
                    default = { };
                  };
                }
              )
              inst
              byValue
            ]).config.reg.h1;
        expectedError = aborts;
      };
    };

  flake.testsError.derived-value = {
    test-missing-bound-target-names-derive = {
      expr =
        (genMerge.evalModuleTree { } [
          {
            options.spools = mkInstanceRegistry {
              refs.peer = {
                present = { };
              };
              derive = _: { a.peer = "missing"; };
            } (kindOf { } { options.peer = genMerge.mkOption { type = genSchema.declarationOf "host"; }; });
            config.spools.a = { };
          }
        ]).config.spools.a.peer;
      expectedError = {
        type = "ThrownError";
        msg = ".*derive[.]peer.*reference 'missing' not found in instance registry.*";
      };
    };
    test-the-failed-refinement-names-the-derived-field = {
      expr =
        (genMerge.evalModuleTree { } [
          {
            options.spools = mkInstanceRegistry { derive = _: { a.count = -1; }; } (
              kindOf { } {
                options.count = genMerge.mkOption {
                  type = genSchema.refined genMerge.types.int {
                    check = n: n > 0;
                    message = "count must be positive";
                  };
                  default = 1;
                };
              }
            );
            config.spools.a = { };
          }
        ]).config.spools.a.count;
      expectedError = {
        type = "ThrownError";
        msg = ".*derive[.]host[.]a[.]count.*count must be positive.*";
      };
    };
  };
  # A registry-level refusal fires at the first ELEMENT read, by name; the name set is
  # the definitions' and answers without it (`derive-either-left.test-the-name-set-is-the-definitions`).
  # Here the derive failure: a `deriveEither` left under the default `onError`.
  flake.testsError.derive-left-refuses-at-the-element-read = {
    test-the-element-read-names-the-left = {
      expr =
        (genMerge.evalModuleTree { } [
          {
            options.hosts = mkInstanceRegistry {
              deriveEither.derive = _: { left = "planted derive left"; };
            } (kindOf { } { options.addr = genMerge.mkOption { type = genMerge.types.str; }; });
            config.hosts.h1.addr = "10.0.0.1";
          }
        ]).config.hosts.h1.addr;
      expectedError = {
        type = "ThrownError";
        msg = "^gen-schema: unexpected validation error: \"planted derive left\"$";
      };
    };
  };

  # ★ THE EVALUATOR DIVERGENCE OF `refined` (README "Evaluator divergences (stated)"). A refinement
  # record's `check` is sealed in its slot, so one `check` reached through two slots
  # splits `==`; the split cell holds the verdict to the RUNNING evaluator's own `==` on a literal
  # two-slot shape, and the partner, one bound `check` in two refinements, is `true` ×3. The merge
  # `relation` compares the refinement lists with `==`, so one refinement `check` selected at two
  # declarations of one option splits it the same way; those cells read the merged type's NAME.
  # A registered check is
  # compared by its declared subject there, so it splits nothing.
  flake.testsError.refined-evaluator-divergence =
    let
      verdict =
        v:
        let
          o = builtins.tryEval (builtins.deepSeq v v);
        in
        if o.success then o.value else "REFUSED";
      teq = a: b: verdict (genTypes.typeEq a b);
      ownEq =
        x: y:
        let
          o = builtins.tryEval (x == y);
        in
        o.success && o.value;
      sl = {
        f = x: x;
        pos = x: x > 0;
      };
      pos = sl.pos;
      twoSlots = if ownEq { c = sl.f; } { c = sl.f; } then true else "REFUSED";
      ref =
        c:
        genSchema.refined genMerge.types.int {
          check = c;
          message = "positive";
        };
      decl = r: { options.s = genMerge.mkOption { type = genSchema.refined genMerge.types.int r; }; };
      rc = c: {
        check = c;
        message = "positive";
      };
      registry = {
        revision = "r1";
        members.gtN = n: x: x > n;
      };
      term = genAlgebra.mkIntensional genIdentity.hashIdentity registry "gtN";
      registered = n: {
        check = term n;
        message = "positive";
      };
    in
    {
      test-a-refinement-check-by-selection-answers-as-the-evaluator-s-own-identity = {
        expr = teq (ref sl.pos) (ref sl.pos) == twoSlots;
        expected = true;
      };
      test-a-bound-refinement-check-is-one-type = {
        expr = teq (ref pos) (ref pos);
        expected = true;
      };
      # The pair merges on every evaluator (the meet), and the evaluator's own identity decides only
      # whether the two refinements are held once: 1 on Lix, 2 on Nix and Determinate.
      test-a-refinement-check-by-selection-in-two-declarations-merges-as-the-evaluator-s-own-identity = {
        expr =
          let
            ty =
              (genMerge.evalModuleTree { } [
                (decl (rc sl.pos))
                (decl (rc sl.pos))
              ]).options.s.type;
          in
          {
            name = verdict ty.name;
            heldOnce = (builtins.length ty.__schema.refinements == 1) == (twoSlots == true);
          };
        expected = {
          name = "int";
          heldOnce = true;
        };
      };
      test-a-bound-refinement-check-in-two-declarations-merges = {
        expr =
          verdict
            (genMerge.evalModuleTree { } [
              (decl (rc pos))
              (decl (rc pos))
            ]).options.s.type.name;
        expected = "int";
      };
      # A registered check is decided by its declared subject, as `typeEq` decides it, so two
      # constructions of one term merge on all three as one check, and two terms over different
      # arguments meet as two.
      test-two-constructions-of-one-registered-check-in-two-declarations-merge = {
        expr =
          verdict
            (genMerge.evalModuleTree { } [
              (decl (registered 0))
              (decl (registered 0))
            ]).options.s.type.name;
        expected = "int";
      };
      test-registered-checks-over-different-arguments-in-two-declarations-meet = {
        expr =
          verdict
            (genMerge.evalModuleTree { } [
              (decl (registered 0))
              (decl (registered 1))
            ]).options.s.type.name;
        expected = "int";
      };
    };

  # A failing strict refinement on a field carrying a module set is checked when the field is read
  # (gen-schema `refinementChecked`), so the read refuses with the refinement's own message, naming
  # the field: a registry refinement through the deferred pass, a type refinement through the
  # refined type's own check.
  flake.testsError.refined-module-set-access =
    let
      fail = {
        check = _: false;
        message = "always fails";
      };
      settingsOf =
        args: ty:
        (genMerge.evalModuleTree { } [
          {
            options.hosts = genSchema.mkInstanceRegistry args (
              (genSchema.evalSchema { } [
                {
                  config.schema.host = {
                    options.addr = genMerge.mkOption { type = genMerge.types.str; };
                    options.settings = genMerge.mkOption {
                      type = ty;
                      default = { };
                    };
                  };
                }
              ]).host
            );
            config.hosts.igloo.addr = "10.0.1.1";
          }
        ]).config.hosts.igloo.settings;
      sub = genMerge.types.submodule { };
    in
    {
      test-a-registry-refinement-refuses-the-module-set-field-at-access = {
        expr = settingsOf { refinements.settings = [ fail ]; } sub;
        expectedError = {
          type = "ThrownError";
          msg = "^gen-schema: lazy contract violated at host:igloo[.]settings: always fails$";
        };
      };
      test-a-type-refinement-refuses-the-module-set-field-at-access = {
        expr = settingsOf { } (genSchema.refined sub [ fail ]);
        expectedError = {
          type = "ThrownError";
          msg = "^gen-merge: a definition for option `hosts[.]igloo[.]settings' is not of the expected type: always fails$";
        };
      };
    };

  # A refinement is a RECORD `{ check; message; lazy? }`, decided where it enters, so a malformed one
  # (a bare predicate above all) refuses by name and catchably at the entry point, instead of aborting
  # uncatchably ("expected a set but found a function") when a value is first checked against it.
  # `ThrownError` is the catchable class: an interpreter error would read as another `type`. Every cell
  # reads the type's NAME or builds the registry and nothing more, so no value is ever checked.
  flake.testsError.refined-refinement-shape =
    let
      pos = x: x > 0;
      rec_ = {
        check = pos;
        message = "must be positive";
      };
      refusal = at: why: "^gen-schema: ${at}: ${why}[.] A refinement is a record .*[.]$";
      nameOf = rs: (genSchema.refined genMerge.types.int rs).name;
      regOf =
        refinements:
        (genMerge.evalModuleTree { } [
          {
            options.hosts = genSchema.mkInstanceRegistry { inherit refinements; } (
              (genSchema.evalSchema { } [
                {
                  config.schema.host.options.port = genMerge.mkOption { type = genMerge.types.int; };
                }
              ]).host
            );
            config.hosts.h1.port = 5;
          }
        ]).config.hosts.h1.port;
      refused = expr: msg: {
        inherit expr;
        expectedError = {
          type = "ThrownError";
          inherit msg;
        };
      };
      withCheck = check: {
        inherit check;
        message = "must be positive";
      };
      chain = n: leaf: if n == 0 then leaf else { __functor = _: chain (n - 1) leaf; };
      bound = escapeRegex "(a functor that reaches no function within 32 `__functor` steps)";
      # what Nix applies as `leaf`: nested, a functor-valued `__functor`, 32 steps, stacked
      # `setFunctionArgs` (nixpkgs' encoding, written out)
      applicable = leaf: [
        { __functor = _: { __functor = _: leaf; }; }
        {
          __functor = {
            __functor = _: _: leaf;
          };
        }
        (chain 32 leaf)
        {
          __functor = _: {
            __functor = _: leaf;
            __functionArgs = { };
          };
          __functionArgs = { };
        }
      ];
      rt = r: genSchema.refined genMerge.types.int r;
    in
    {
      # `check` is admitted by what Nix can apply (gen-prelude `isApplicable`): a functor Nix cannot
      # apply is refused where `refined` takes it, where `verify` and `check` aborted on it before.
      # What Nix applies is served as its lambda.
      test-a-functor-check-returning-a-non-function-refuses = refused (nameOf (withCheck {
        __functor = _: 5;
      })) (refusal "refined" "refinement 0 has a `check` of type `set`, not a function");
      test-a-functor-check-returning-a-non-function-is-catchable = {
        expr =
          (builtins.tryEval (
            (rt (withCheck {
              __functor = _: 5;
            })).check
              1
          )).success;
        expected = false;
      };
      test-a-self-returning-functor-check-refuses-naming-the-bound = refused (nameOf (
        withCheck (
          let
            s = {
              __functor = self: self;
            };
          in
          s
        )
      )) (refusal "refined" "refinement 0 has a `check` of type `set` ${bound}, not a function");
      test-a-33-level-functor-check-refuses-naming-the-bound = refused (nameOf (withCheck (chain 33 pos))) (
        refusal "refined" "refinement 0 has a `check` of type `set` ${bound}, not a function"
      );
      test-applicable-functor-checks-are-served-as-their-lambda = {
        expr = map (c: [
          ((rt (withCheck c)).verify 1)
          ((rt (withCheck c)).verify (-1))
          ((rt (withCheck c)).check 1)
        ]) (applicable pos);
        expected = builtins.genList (_: [
          ((rt rec_).verify 1)
          ((rt rec_).verify (-1))
          true
        ]) 4;
      };
      test-a-bare-predicate-refuses-at-formation = refused (nameOf pos) (
        refusal "refined" "refinement 0 is of type `lambda`, not a refinement record"
      );
      test-a-bare-predicate-in-a-list-refuses-at-its-index = refused (nameOf [
        rec_
        pos
      ]) (refusal "refined" "refinement 1 is of type `lambda`, not a refinement record");
      test-a-refinement-with-no-message-refuses = refused (nameOf { check = pos; }) (
        refusal "refined" "refinement 0 has no `message`"
      );
      test-a-refinement-with-no-check-refuses = refused (nameOf { message = "m"; }) (
        refusal "refined" "refinement 0 has no `check`"
      );
      test-a-refinement-whose-check-is-not-a-function-refuses = refused (nameOf {
        check = "x";
        message = "m";
      }) (refusal "refined" "refinement 0 has a `check` of type `string`, not a function");
      test-a-refinement-whose-lazy-is-not-a-bool-refuses = refused (nameOf (rec_ // { lazy = "yes"; })) (
        refusal "refined" "refinement 0 has a `lazy` of type `string`, not a bool"
      );
      test-a-refinement-whose-message-is-not-a-string-refuses = refused (nameOf {
        check = pos;
        message = 3;
      }) (refusal "refined" "refinement 0 has a `message` of type `int`, not a string");
      test-a-registry-bare-predicate-refuses = refused (regOf { port = [ pos ]; }) (
        refusal "mkInstanceRegistry" "refinements[.]port: refinement 0 is of type `lambda`, not a refinement record"
      );
      test-a-registry-refinements-that-is-not-an-attrset-refuses =
        refused (regOf [ rec_ ])
          "^gen-schema: mkInstanceRegistry: refinements is of type `list`, not an attrset of lists of refinement records$";
      test-a-registry-field-that-is-not-a-list-refuses =
        refused (regOf { port = rec_; })
          "^gen-schema: mkInstanceRegistry: refinements[.]port is of type `set`, not a list of refinement records$";
      # the controls: the same constructions over well-formed records answer
      test-control-a-record-refinement-forms = {
        expr = nameOf rec_;
        expected = "int";
      };
      test-control-a-registry-record-refinement-builds = {
        expr = regOf { port = [ rec_ ]; };
        expected = 5;
      };
    };

  # OPEN DEFECT: nixpkgs' twin serves .ok. `refined` over a container of a gen `submodule`
  # (nullOr / listOf / attrsOf / either / nullOr nullOr, and the nixpkgs container over one) hands gen-merge's `mkOptionType`
  # an unstamped copy of a container that declares a nested gen element, which it refuses by name at the door
  # (`nestingImportRefusal`) for the accepted value and the rejected one alike. Under ADR-0025 item 1 and the owner's
  # parity-defect rule (2026-10-09, rule 1) that is an open defect, never a stated price. Each cell reads one value, so
  # `.ok` and `.bad` each pin the same refusal: serving either through the generic import is the second root the rule
  # forecloses, and the cells go green-to-red on the day a fix serves `.ok` (and refuses `.bad` by the container's text).
  flake.testsError.refined-gen-container-open-defect =
    let
      t = genMerge.types;
      sub = t.submodule { options.a = genMerge.mkOption { type = t.int; }; };
      refinement = [
        {
          check =
            let
              bad =
                v:
                v == 1
                || (builtins.isAttrs v && ((v.a or null) == 1 || builtins.any bad (builtins.attrValues v)))
                || (builtins.isList v && builtins.any bad v);
            in
            v: !(bad v);
          message = "a must not be 1";
        }
      ];
      read =
        ty: v:
        let
          x =
            (genMerge.evalModuleTree { } [
              { options.x = genMerge.mkOption { type = ty; }; }
              { x = v; }
            ]).config.x;
        in
        builtins.deepSeq x x;
      refused = name: key: {
        type = "ThrownError";
        msg = "^gen-merge: `mkOptionType': the option type `${name}' declares a gen nesting type as an element [(]its `nestedTypes[.]${key}'[)]";
      };
      shape = ty: wrap: name: key: {
        ok = {
          expr = read (genSchema.refined ty refinement) (wrap {
            a = 2;
          });
          expectedError = refused name key;
        };
        bad = {
          expr = read (genSchema.refined ty refinement) (wrap {
            a = 1;
          });
          expectedError = refused name key;
        };
      };
      id = v: v;
      shapes = {
        nullOr = shape (t.nullOr sub) id "nullOr" "elemType";
        listOf = shape (t.listOf sub) (v: [ v ]) "listOf" "elemType";
        attrsOf = shape (t.attrsOf sub) (v: { k = v; }) "attrsOf" "elemType";
        either = shape (t.either sub t.str) id "either" "left";
        nullOr-nullOr = shape (t.nullOr (t.nullOr sub)) id "nullOr" "elemType";
        np-nullOr = shape (lib.types.nullOr sub) id "nullOr" "elemType";
        np-listOf = shape (lib.types.listOf sub) (v: [ v ]) "listOf" "elemType";
        np-attrsOf = shape (lib.types.attrsOf sub) (v: { k = v; }) "attrsOf" "elemType";
        np-either = shape (lib.types.either sub lib.types.str) id "either" "left";
      };
    in
    lib.concatMapAttrs (n: s: {
      "test-${n}-ok" = s.ok;
      "test-${n}-bad" = s.bad;
    }) shapes;

  # The instance's import reads the content stamp alone (`stampImportOk`); every door
  # whose answer is an identity holds the whole stamp. So a `//` copy of a kind's identity cells
  # imports and is refused BY NAME at `id_hash` and at `identityHashForKind` (on the copy's own
  # instance and on the honest one); a content copy is refused at the import; a parent copy of the
  # identity cells (`__mint`, `__sealed`, `__kindAncestors`) composes and is refused at the child's
  # identity reads (they force the whole-stamp verdict). Trees:
  # ./test-fixtures/collection-in-identity.nix; the serving reads: `collection-in-identity`.
  flake.testsError.collection-in-identity-refusals =
    let
      F = import ./test-fixtures/collection-in-identity.nix { inherit genSchema genMerge genAlgebra; };
      notBuilt = site: kind: {
        type = "ThrownError";
        msg = "^${escapeRegex site}: the kind value '${kind}' is not the value its schema built";
      };
      idHash = s: mode: {
        "test-${s}-${mode}-copy-id-hash-refuses-by-name" = {
          expr = (F.copyTree s mode).hosts.igloo.id_hash;
          expectedError = notBuilt "gen-schema: id_hash" "host";
        };
      };
      content = s: {
        "test-${s}-content-copy-import-refuses-by-name" = {
          expr = (F.copyTree s "content").hosts.igloo.addr;
          expectedError = notBuilt "gen-schema: mkInstanceType" "host";
        };
      };
      recompute = s: mode: inst: {
        "test-${s}-${mode}-copy-recompute-${inst}-refuses-by-name" = {
          expr = F.recompute s mode inst;
          expectedError = notBuilt "gen-schema: identityHashForKind" "host";
        };
      };
      parent = read: {
        "test-parent-mint-copy-${read}-refuses-by-name" = {
          expr =
            let
              kid = F.childOf "mint";
            in
            if read == "mark" then kid.__mint.minted else builtins.attrNames kid.__sealed;
          expectedError = notBuilt "gen-schema: kind 'kid' inherits" "par";
        };
      };
      # The third identity cell. A copy over `__kindAncestors` alone composes (the
      # `collection-in-identity` tree) and is refused wherever an identity is answered, at the door
      # that reads the parent: `id_hash` on the instance import, `kindEq` by value.
      ancestors = door: site: {
        "test-ancestors-copy-${door}-mark-refuses-by-name" = {
          expr = (F.ancestorsCopyTree door).schema.kid.__mint.minted;
          expectedError = notBuilt site "par";
        };
        "test-ancestors-copy-${door}-ancestors-refuses-by-name" = {
          expr = builtins.attrNames (F.ancestorsCopyTree door).schema.kid.__kindAncestors;
          expectedError = notBuilt site "par";
        };
      };
    in
    idHash "U" "mint"
    // idHash "UC" "mint"
    // idHash "GC" "mint"
    // idHash "GP" "mint"
    // idHash "UC" "sealed"
    // idHash "GC" "sealed"
    // content "U"
    // content "UC"
    // content "GC"
    // content "GP"
    // recompute "U" "mint" "own"
    // recompute "UC" "mint" "own"
    // recompute "GC" "mint" "own"
    // recompute "UC" "sealed" "own"
    // recompute "GC" "sealed" "own"
    // recompute "U" "mint" "honest"
    // recompute "UC" "mint" "honest"
    // recompute "GC" "mint" "honest"
    // recompute "UC" "sealed" "honest"
    // recompute "GC" "sealed" "honest"
    // parent "mark"
    // parent "sealedNames"
    // {
      test-ancestors-copy-registry-id-hash-refuses-by-name = {
        expr = (F.ancestorsCopyTree "registry").hosts.igloo.id_hash;
        expectedError = notBuilt "gen-schema: id_hash" "par";
      };
    }
    // ancestors "inherits" "gen-schema: kindEq";

  # A list or attrset collection is a container: a definition of the wrong shape is refused by name
  # (it reached `++`/`//` and aborted uncatchably), and an element or key whose definitions all
  # discharge is kept and refused when it is read (it was served as the raw `{ _type = …; }` record).
  flake.testsError.collection-element-refusals =
    let
      # `coll` null: a built-in collection, never redeclared
      userOf =
        coll: field: defs:
        builtins.deepSeq
          (genMerge.evalModuleTree { } (
            [
              {
                options.schema = mkSchemaOption (if coll == null then { } else { collections.${field} = coll; });
              }
            ]
            ++ map (v: { config.schema.user.${field} = v; }) defs
          )).config.schema.user.${field}
          null;
      L = {
        default = [ ];
      };
      A = {
        default = { };
      };
      notList = field: {
        type = "ThrownError";
        msg =
          "^" + escapeRegex "gen-merge: a definition for option `schema.user.${field}' is not of type `list'";
      };
      notAttrs = field: {
        type = "ThrownError";
        msg =
          "^"
          + escapeRegex "gen-merge: option `schema.user.${field}' has definitions `lazyAttrsOf' cannot consume";
      };
      discharged = at: {
        type = "ThrownError";
        msg =
          "^"
          + escapeRegex "gen-merge: option `schema.user.${at}' has no definitions after priority resolution";
      };
    in
    {
      test-shape-list-mkdefault = {
        expr = userOf L "classes" [ (genMerge.mkDefault "x") ];
        expectedError = notList "classes";
      };
      test-shape-list-plain = {
        expr = userOf L "classes" [ "x" ];
        expectedError = notList "classes";
      };
      test-shape-list-after-list = {
        expr = userOf L "classes" [
          [ "a" ]
          { k = "x"; }
        ];
        expectedError = notList "classes";
      };
      test-shape-attrs-list = {
        expr = userOf A "metadata" [ [ "x" ] ];
        expectedError = notAttrs "metadata";
      };
      test-shape-attrs-mkforce-string = {
        expr = userOf A "metadata" [
          { a = "b"; }
          (genMerge.mkForce "x")
        ];
        expectedError = notAttrs "metadata";
      };
      test-shape-builtin-inherits = {
        expr = userOf null "inherits" [ "x" ];
        expectedError = notList "inherits";
      };
      test-shape-builtin-validators = {
        expr = userOf null "validators" [ (genMerge.mkDefault "x") ];
        expectedError = notList "validators";
      };
      test-shape-builtin-methods = {
        expr = userOf null "methods" [ [ ] ];
        expectedError = notAttrs "methods";
      };
      test-list-element-discharged-refuses-on-read = {
        expr = userOf L "classes" [
          [
            (genMerge.mkIf false "a")
            "b"
          ]
        ];
        expectedError = discharged ''classes."[definition 1-entry 1]"'';
      };
      test-attrs-key-discharged-refuses-on-read = {
        expr = userOf A "metadata" [
          {
            region = genMerge.mkIf false "eu";
            tier = "x";
          }
        ];
        expectedError = discharged "metadata.region";
      };
      test-builtin-inherits-element-discharged-refuses-on-read = {
        expr = userOf null "inherits" [ [ (genMerge.mkIf false "x") ] ];
        expectedError = discharged ''inherits."[definition 1-entry 1]"'';
      };
      # nixpkgs' `listOf str` refuses the same element with its own `conflicting definition values`
      test-list-element-mkmerge-unequal-conflicts = {
        expr = userOf L "classes" [
          [
            (genMerge.mkMerge [
              "a"
              "b"
            ])
          ]
        ];
        expectedError = {
          type = "ThrownError";
          msg =
            "^"
            + escapeRegex ''gen-merge: the option `schema.user.classes."[definition 1-entry 1]"' has conflicting definitions'';
        };
      };
    };
  # A collection value a mixin contributes is a definition of the collection: one of the wrong
  # shape is refused by name (it reached `++`/`//` and aborted uncatchably), and an element or key
  # whose definitions all discharge is refused when read (it was served as the raw record).
  flake.testsError.collection-mixin-refusals =
    let
      userOf =
        coll: field: mix:
        builtins.deepSeq
          (genMerge.evalModuleTree { } [
            {
              options.schema = mkSchemaOption {
                collections.${field} = coll;
                baseModule = { };
                mixins = map (
                  v:
                  mkMixin { } (_: {
                    ${field} = v;
                  })
                ) mix;
              };
            }
            { config.schema.user = { }; }
          ]).config.schema.user.${field}
          null;
      L = {
        default = [ ];
      };
      A = {
        default = { };
      };
      # kinds `p` and `user`, each tagged with its own name so the mixin gives `user` alone the parents
      # `mixInh`; `pInh` is `p`'s own `inherits`. Reads the names of `user`'s composed options.
      optionsWithMixinParent =
        mixInh: pInh:
        let
          str =
            d:
            genMerge.mkOption {
              type = genMerge.types.str;
              default = d;
            };
        in
        builtins.deepSeq (builtins.attrNames
          (genMerge.evalModuleTree { } [
            {
              options.schema = mkSchemaOption {
                baseModule = k: { tag = str k; };
                mixins = [
                  (mkMixin { } (
                    r: if (genAlgebra.record.select "tag" r).default == "user" then { inherits = mixInh; } else { }
                  ))
                ];
              };
            }
            {
              config.schema.p = {
                options.pa = str "from-p";
              }
              // (if pInh == null then { } else { inherits = pInh; });
            }
            { config.schema.user.options.ua = str "u"; }
          ]).config.schema.user.options
        ) null;
    in
    {
      test-shape-list = {
        expr = userOf L "classes" [ "x" ];
        expectedError = {
          type = "ThrownError";
          msg =
            "^"
            + escapeRegex "gen-merge: a definition for option `schema.user.classes' is not of type `list', in `gen-schema/mixin'";
        };
      };
      test-shape-attrs = {
        expr = userOf A "metadata" [ [ "x" ] ];
        expectedError = {
          type = "ThrownError";
          msg =
            "^"
            + escapeRegex "gen-merge: option `schema.user.metadata' has definitions `lazyAttrsOf' cannot consume (gen-schema/mixin)";
        };
      };
      test-list-element-discharged-refuses-on-read = {
        expr = userOf L "classes" [
          [
            (genMerge.mkIf false "a")
            "b"
          ]
        ];
        expectedError = {
          type = "ThrownError";
          msg =
            "^"
            + escapeRegex ''gen-merge: option `schema.user.classes."[definition 1-entry 1]"' has no definitions after priority resolution'';
        };
      };
      test-list-element-mkmerge-unequal-conflicts = {
        expr = userOf L "classes" [
          [
            (genMerge.mkMerge [
              "a"
              "b"
            ])
          ]
        ];
        expectedError = {
          type = "ThrownError";
          msg =
            "^"
            + escapeRegex ''gen-merge: the option `schema.user.classes."[definition 1-entry 1]"' has conflicting definitions'';
        };
      };
      # a parent a mixin declares is cycle-checked and must be a declared kind, as one the kind
      # declares is (both were served silently on a plain tree, the mixin's parent never composed)
      test-inherits-mixin-parent-cycle-refused = {
        expr = optionsWithMixinParent [ "p" ] [ "user" ];
        expectedError = {
          type = "ThrownError";
          msg =
            "^"
            + escapeRegex "gen-schema: kind 'user' reaches a kind with its own content witness through its parents (user -> p -> user)";
        };
      };
      test-inherits-mixin-undeclared-refused = {
        expr = optionsWithMixinParent [ "nope" ] null;
        expectedError = {
          type = "ThrownError";
          msg =
            "^" + escapeRegex "gen-schema: kind 'user' inherits 'nope' which is not a declared kind" + "$";
        };
      };
    };

  # A property at the top of a collection's `default` is refused by name (nixpkgs resolves none on an
  # option's default; it served the raw record, or refused naming `lazyAttrsOf`, before). A
  # discharged or conflicting element of a default is refused on read, as one on a definition is.
  flake.testsError.collection-default-refusals =
    let
      userOf =
        coll: field:
        builtins.deepSeq
          (genMerge.evalModuleTree { } [
            { options.schema = mkSchemaOption { collections.${field} = coll; }; }
            { config.schema.user = { }; }
          ]).config.schema.user.${field}
          null;
      top =
        field: t:
        "^"
        + escapeRegex "gen-schema: collection '${field}': a property (`${t}`) at the top of its `default` is not resolved";
    in
    {
      test-top-list-mkif = {
        expr = userOf { default = genMerge.mkIf true [ "a" ]; } "classes";
        expectedError = {
          type = "ThrownError";
          msg = top "classes" "if";
        };
      };
      test-top-list-mkmerge = {
        expr = userOf {
          default = genMerge.mkMerge [
            [ "a" ]
            [ "b" ]
          ];
        } "classes";
        expectedError = {
          type = "ThrownError";
          msg = top "classes" "merge";
        };
      };
      test-top-list-mkdefault = {
        expr = userOf { default = genMerge.mkDefault [ "a" ]; } "classes";
        expectedError = {
          type = "ThrownError";
          msg = top "classes" "override";
        };
      };
      test-top-attrs-mkif = {
        expr = userOf { default = genMerge.mkIf true { r = "eu"; }; } "metadata";
        expectedError = {
          type = "ThrownError";
          msg = top "metadata" "if";
        };
      };
      test-top-explicit-mkif = {
        expr = userOf {
          default = genMerge.mkIf true 5;
          merge = acc: v: if acc == null then v else acc;
        } "rank";
        expectedError = {
          type = "ThrownError";
          msg = top "rank" "if";
        };
      };
      test-list-element-discharged-refuses-on-read = {
        expr = userOf {
          default = [
            (genMerge.mkIf false "a")
            "b"
          ];
        } "classes";
        expectedError = {
          type = "ThrownError";
          msg =
            "^"
            + escapeRegex ''gen-merge: option `collections.classes.default."[definition 1-entry 1]"' has no definitions after priority resolution'';
        };
      };
      test-list-element-mkmerge-unequal-conflicts = {
        expr = userOf {
          default = [
            (genMerge.mkMerge [
              "a"
              "b"
            ])
          ];
        } "classes";
        expectedError = {
          type = "ThrownError";
          msg =
            "^"
            + escapeRegex ''gen-merge: the option `collections.classes.default."[definition 1-entry 1]"' has conflicting definitions'';
        };
      };
      test-attrs-key-discharged-refuses-on-read = {
        expr = userOf {
          default = {
            r = genMerge.mkIf false "eu";
            t = "x";
          };
        } "metadata";
        expectedError = {
          type = "ThrownError";
          msg =
            "^"
            + escapeRegex "gen-merge: option `collections.metadata.default.r' has no definitions after priority resolution";
        };
      };
    };

  flake.testsError.collection-no-default-refusals =
    let
      userOf =
        coll: field: kind:
        builtins.deepSeq
          (genMerge.evalModuleTree { } (
            [
              { options.schema = mkSchemaOption { collections.${field} = coll; }; }
              { config.schema.user = { }; }
            ]
            ++ map (v: { config.schema.user.${field} = v; }) kind
          )).config.schema.user.${field}
          null;
      noSeed =
        at: field:
        "^"
        # the whole message, so the four sites that write it cannot drift apart unseen
        + escapeRegex "gen-schema: `${at}': collection '${field}' declares no `default`, so it has no value where no definition of it survives (or where its `merge` reads the fold's seed); define it, or declare a `default`"
        + "$";
    in
    {
      test-undefined-refuses-by-name = {
        expr = userOf { } "rank" [ ];
        expectedError = {
          type = "ThrownError";
          msg = noSeed "schema.user.rank" "rank";
        };
      };
      test-undefined-outside-identity-refuses-by-name = {
        expr = userOf { identity = false; } "rank" [ ];
        expectedError = {
          type = "ThrownError";
          msg = noSeed "schema.user.rank" "rank";
        };
      };
      test-undefined-with-merge-refuses-by-name = {
        expr = userOf { merge = a: v: a ++ v; } "rank" [ ];
        expectedError = {
          type = "ThrownError";
          msg = noSeed "schema.user.rank" "rank";
        };
      };
      test-merge-reading-the-seed-refuses-by-name = {
        expr = userOf { merge = a: v: a ++ v; } "rank" [ [ "a" ] ];
        expectedError = {
          type = "ThrownError";
          msg = noSeed "schema.user.rank" "rank";
        };
      };
      test-merge-all-discharged-refuses-by-name = {
        expr = userOf { merge = a: v: a ++ v; } "rank" [ (genMerge.mkIf false [ "a" ]) ];
        expectedError = {
          type = "ThrownError";
          msg = noSeed "collections.rank" "rank";
        };
      };
      test-all-discharged-refuses-by-name = {
        expr = userOf { } "rank" [ (genMerge.mkIf false [ "a" ]) ];
        expectedError = {
          type = "ThrownError";
          msg =
            "^"
            + escapeRegex "gen-merge: option `schema.user.rank' has no definitions after priority resolution";
        };
      };
      test-unequal-definitions-conflict = {
        expr = userOf { } "rank" [
          7
          8
        ];
        expectedError = {
          type = "ThrownError";
          msg = "^" + escapeRegex "gen-merge: the option `schema.user.rank' has conflicting definitions";
        };
      };
      # gen-merge's untyped fold refuses a shared key whose values differ, where nixpkgs' `//` keeps
      # the later one without a word
      test-shared-key-disagreement-refuses-by-name = {
        expr = userOf { } "rank" [
          { x = 1; }
          { x = 2; }
        ];
        expectedError = {
          type = "ThrownError";
          msg = "^" + escapeRegex "gen-merge: the option `schema.user.rank.x' has conflicting definitions";
        };
      };
      # a scalar default is one definition at `mkOptionDefault` (`tests/collection-scalar-default.nix`):
      # two differing definitions of it conflict, as nixpkgs refuses them ("Cannot merge definitions")
      test-scalar-default-differing-definitions-conflict = {
        expr = userOf { default = 5; } "rank" [
          7
          8
        ];
        expectedError = {
          type = "ThrownError";
          msg = "^" + escapeRegex "gen-merge: the option `schema.user.rank' has conflicting definitions";
        };
      };
    };

  # A ONE-NODE PAIR WHERE EITHER SIDE IS GUARDED IS DECIDED BY THE CONSTRUCTION TOKEN, NAMED. One
  # declaration under a schema keeping `collections.excludes` in identity (`guarded`) and under one
  # declaring it `identity = false` (`plain`) gives two constructions at one node. Both nesting orders
  # (which construction is gen-merge's representative), the inner construction reached once to three
  # times (N = 2..4), a collection that reads the instance and one that does not, both parentages:
  # every cell reads the named refusal, never a recursion through the mint and never another refusal.
  # The live control (no second construction) is `ci/tests/key-construction-parity.nix`.
  flake.testsError.key-guarded-pair-refusals =
    let
      pairs = [
        [
          "guarded"
          "plain"
        ]
        [
          "plain"
          "guarded"
        ]
        [
          "guarded"
          "guarded"
        ]
      ];
    in
    builtins.listToAttrs (
      lib.concatMap (
        pair:
        lib.concatMap
          (
            copies:
            lib.concatMap
              (
                self:
                map
                  (read: {
                    name = "test-${builtins.elemAt pair 0}-over-${builtins.elemAt pair 1}-n${toString (copies + 1)}-${self}-${read}";
                    value = {
                      expr = import ./test-fixtures/mixed-guard.nix {
                        inherit
                          genSchema
                          genMerge
                          copies
                          self
                          read
                          ;
                        outer = builtins.elemAt pair 0;
                        inner = builtins.elemAt pair 1;
                      };
                      expectedError = {
                        type = "ThrownError";
                        msg =
                          "^"
                          + escapeRegex "gen-schema: kind 'host' is imported twice under one key: two constructions of 'host' from one declaration meet, and this schema keeps a declared collection in the kind's identity";
                      };
                    };
                  })
                  [
                    "instance"
                    "const"
                  ]
              )
              [
                "parented"
                "parentless"
              ]
          )
          [
            1
            2
            3
          ]
      ) pairs
    );

  # ★ A DEPARTED CONSTRUCTION AS A REFINEMENT CHECK: two self-including `//` extensions of
  # one registered construction are refused BY NAME, never compared as their records (an uncatchable stack
  # overflow); a copy against itself is refused, and against another term decides `false`. Live control:
  # two constructions of one term are one type.
  flake.testsError.refined-departed-construction =
    let
      mk = genAlgebra.mkIntensional genIdentity.hashIdentity {
        revision = 1;
        members.mk = _: _: true;
      } "mk";
      d1 = mk 1;
      x = d1 // {
        note = "x";
      };
      selfIncluding =
        _:
        let
          s = d1 // {
            includes = [ s ];
          };
        in
        s;
      rf =
        v:
        genSchema.refined genMerge.types.int {
          check = v;
          message = "m";
        };
      verdict =
        v:
        let
          o = builtins.tryEval (builtins.deepSeq v v);
        in
        if o.success then o.value else "REFUSED";
      teq = a: b: verdict (genMerge.types.typeEq a b);
      inherit (genSchema) kindEq;
      kindOf =
        ty:
        (genMerge.evalModuleTree { } [
          { options.schema = genSchema.mkSchemaOption { }; }
          { config.schema.bobbin.options.n = genMerge.mkOption { type = ty; }; }
        ]).config.schema.bobbin;
      ctl = teq (rf d1) (rf (mk 1)) == true && kindEq (kindOf (rf d1)) (kindOf (rf (mk 1)));
      # two kinds, each from its own tree, imported as modules of one tree: gen-merge's key dedup decides
      # them by the kind's `__keyEq`; `3` reads back where one module was kept
      importedSideBySide =
        t1: t2:
        (genMerge.evalModuleTree { } [
          (kindOf t1)
          (kindOf t2)
          { config.n = 3; }
        ]).config.n;
    in
    {
      test-a-refined-over-a-departed-construction-against-itself-is-refused = {
        expr =
          assert ctl;
          teq (rf x) (rf x);
        expected = "REFUSED";
      };
      test-two-refined-over-self-including-extensions-are-refused = {
        expr =
          assert ctl;
          teq (rf (selfIncluding 1)) (rf (selfIncluding 2));
        expected = "REFUSED";
      };
      test-a-refined-over-a-departed-construction-against-another-term-is-false = {
        expr =
          assert ctl;
          teq (rf x) (rf (mk 2));
        expected = false;
      };
      # one level down: a kind over a refined type propagates the type's sealed map
      test-kinds-over-two-departed-extensions-are-refused = {
        expr =
          assert ctl;
          verdict (
            kindEq (kindOf (rf (d1 // { includes = [ "A" ]; }))) (kindOf (rf (d1 // { includes = [ "B" ]; })))
          );
        expected = "REFUSED";
      };
      test-a-kind-over-a-departed-construction-against-another-term-is-false = {
        expr =
          assert ctl;
          verdict (kindEq (kindOf (rf x)) (kindOf (rf (mk 2))));
        expected = false;
      };
      # the kind key-dedup route (`kindNodeRecord`'s `__keyEq.decide`): two kinds over two different `//`
      # extensions of one construction, imported side by side, are refused by name, never deduplicated
      # into one module. Live controls: the honest pair composes to one module; another term shares the key.
      test-kinds-over-two-departed-extensions-imported-side-by-side-are-refused-by-name = {
        expr =
          assert ctl;
          importedSideBySide (rf (d1 // { includes = [ "A" ]; })) (rf (d1 // { includes = [ "B" ]; }));
        expectedError = {
          type = "ThrownError";
          msg =
            "^"
            + escapeRegex "gen-schema: kind 'bobbin' is imported twice under one key: 'bobbin' holds component(s) 'options.n.type' that are not the value their producer completed: a `//` over it keeps its mark while changing what the mark stands for; build the change through its producer"
            + "$";
        };
      };
      test-kinds-over-two-constructions-of-one-term-imported-side-by-side-are-one-module = {
        expr = importedSideBySide (rf d1) (rf (mk 1));
        expected = 3;
      };
      test-kinds-over-two-terms-imported-side-by-side-share-the-key = {
        expr = importedSideBySide (rf d1) (rf (mk 2));
        expectedError = {
          type = "ThrownError";
          msg = "^gen-merge: modules `<unknown-file>' and `<unknown-file>' share the key 'gen-schema-kind:bobbin#";
        };
      };
    };

  # A kind's mixins are carried or refused by name, never dropped. The values (carried
  # over a `null` base, refused on every reader) are in `./tests/kind-mixin-base-shapes.nix`; these cells
  # pin WHICH refusal fired. `test-mixin-skipped` (once `./tests/custom-entry-type.nix`, pinning the
  # silent skip with a non-mixin value in `mixins`) is re-homed here, on its own fixture, as
  # `test-mktype-arm-refuses-mixins-by-name`: the refusal fires before any mixin is applied.
  flake.testsError.mixin-base-refusals =
    let
      mx = mkMixin { } (_: {
        mxo = genMerge.mkOption {
          type = genMerge.types.str;
          default = "m";
        };
      });
      userWith =
        args:
        (plainTreeWith (mkSchemaOption args) [
          { config.schema.user.options.ua = genMerge.mkOption { type = genMerge.types.str; }; }
        ]).user;
      notAnAttrset =
        t:
        "^"
        + escapeRegex "gen-schema: kind 'user' declares mixins, and its baseModule is not an attrset (a ${t}), so the mixin pipeline cannot read it as a record; declare the base as an inline attrset, or define the contribution on the kind"
        + "$";
    in
    {
      test-mktype-arm-refuses-mixins-by-name = {
        expr =
          (userWith {
            mkType = bareMkType;
            mixins = [ ({ record, ... }: record // { extraField = "mixin-value"; }) ];
          }).kind;
        expectedError = {
          type = "ThrownError";
          msg =
            "^"
            + escapeRegex "gen-schema: a schema built with `mkType` cannot take `mixins`: the `mkType` result is the module an instance imports, and the mixin pipeline has no place in it; define the contribution in the `mkType` result, or drop `mkType`"
            + "$";
        };
      };
      test-function-module-base-with-mixins-is-refused-by-name = {
        expr =
          (userWith {
            baseModule = _: ({ ... }: { });
            mixins = [ mx ];
          }).options;
        expectedError = {
          type = "ThrownError";
          msg = notAnAttrset "lambda";
        };
      };
      test-path-base-with-mixins-is-refused-by-name = {
        expr =
          (userWith {
            baseModule = ./test-fixtures/empty-module.nix;
            mixins = [ mx ];
          }).options;
        expectedError = {
          type = "ThrownError";
          msg = notAnAttrset "path";
        };
      };
      test-null-base-with-an-unmet-requires-is-refused-by-name = {
        expr =
          (userWith {
            mixins = [ (mkMixin { requires = [ "port" ]; } (_: { })) ];
          }).options;
        expectedError = {
          type = "ThrownError";
          msg =
            "^"
            + escapeRegex "gen-schema: mixin 'anonymous' requires [port], which kind 'user' does not have where the mixin is applied"
            + "$";
        };
      };
    };

  # A composition hides which member failed unless the refusal says so: each names the member, never
  # `composed`, at any nesting. The values are `tests/mixin-composition.nix`'s.
  flake.testsError.mixin-composition-refusals =
    let
      inherit (genSchema) composeMixins beta applyMixin;
      on = m: applyMixin m (genAlgebra.record.fromAttrs { }) "user";
      nest = m: composeMixins [ (composeMixins [ m ]) ];
      serviceOnly = mkMixin {
        kinds = [ "service" ];
        name = "service-only";
      } (_: { });
      falseDeclarer = mkMixin {
        provides = [ "port" ];
        name = "false-declarer";
      } (_: { });
      reader = mkMixin {
        requires = [
          "port"
          "host"
        ];
        name = "reader";
      } (_: { });
      refusedWith = msg: {
        type = "ThrownError";
        msg = "^" + escapeRegex msg + "$";
      };
    in
    {
      test-kinds-refusal-names-the-member = {
        expr = on (nest serviceOnly);
        expectedError = refusedWith "gen-schema: mixin 'service-only' constrained to kinds [service], got 'user'";
      };
      test-requires-refusal-names-the-member = {
        expr = on (composeMixins [
          falseDeclarer
          reader
        ]);
        expectedError = refusedWith "gen-schema: mixin 'reader' requires [port host], which kind 'user' does not have where the mixin is applied";
      };
      test-beta-of-a-composition-says-where-beta-goes = {
        expr = beta (composeMixins [ reader ]);
        expectedError = refusedWith "gen-schema.beta: a composed mixin has no Beta direction; apply `beta` to each member that must lose to the fields already there";
      };
    };

  # A declared collection `type` (`tests/collection-declared-type.nix`) checks its definitions, a
  # mixin's and its own default; the closed field set refuses a field outside `default`, `identity`,
  # `merge`, `type` by the shared closed-options check, naming the door; `type` beside `merge`, on a
  # built-in, or that is not a type record, is refused by name. RED before: each was served, the field
  # unread.
  flake.testsError.collection-declared-type-refusals =
    let
      T = genMerge.types;
      userWith =
        opts: defs:
        (genMerge.evalModuleTree { } (
          [
            { options.schema = mkSchemaOption opts; }
            { config.schema.user = { }; }
          ]
          ++ map (d: { config.schema.user = d; }) defs
        )).config.schema.user;
      user = collections: userWith { inherit collections; };
      read = v: builtins.deepSeq v v;
      lsStr = T.listOf T.str;
      typed = default: type: { inherit default type; };
      err = m: {
        type = "ThrownError";
        msg = "^" + escapeRegex m;
      };
      fields = [
        "default"
        "identity"
        "merge"
        "type"
      ];
      unknown =
        door: k: f:
        err (refusals.unknownOption "${door}: collection '${k}'" fields f);
      notString =
        at: v: t:
        err "gen-merge: a definition for option `${at}' is not of the expected type: expected type 'string' but value ${v} is of type '${t}'";
      entry1 = ''"[definition 1-entry 1]"'';
      even = x: builtins.isInt x && x / 2 * 2 == x;
      evenT = genMerge.mkOptionType {
        name = "even";
        check = even;
        merge = _: defs: (builtins.head defs).value;
      };
      oneEntry = mkSchemaEntryType { collections.ports = typed [ ] (T.listOf evenT); };
      # the whole message, as `collection-no-default-refusals` pins it at its other sites
      undefinedP = {
        type = "ThrownError";
        msg =
          "^"
          + escapeRegex "gen-schema: `schema.user.p': collection 'p' declares no `default`, so it has no value where no definition of it survives (or where its `merge` reads the fold's seed); define it, or declare a `default`"
          + "$";
      };
      kinds =
        entries: val:
        (genMerge.evalModuleTree { } (
          map (e: { options.kinds = genMerge.mkOption { type = T.lazyAttrsOf e; }; }) entries
          ++ [ { kinds.k.ports = val; } ]
        )).config.kinds.k.ports;
    in
    {
      # ── checks ──
      test-element-check = {
        expr = read (user { classes = typed [ ] lsStr; } [ { classes = [ 1 ]; } ]).classes;
        expectedError = notString "schema.user.classes.${entry1}" "1" "int";
      };
      test-foreign-type-element-check = {
        expr =
          read
            (user { classes = typed [ ] (lib.types.listOf lib.types.str); } [ { classes = [ 1 ]; } ]).classes;
        expectedError = err "A definition for option `schema.user.classes.${entry1}' is not of type `string'.";
      };
      test-default-checked = {
        expr = read (user { c = typed [ 1 ] lsStr; } [ ]).c;
        expectedError = notString "collections.c.default.${entry1}" "1" "int";
      };
      test-mixin-contribution-checked = {
        expr =
          read
            (userWith {
              collections.classes = typed [ ] lsStr;
              baseModule = { };
              mixins = [
                (mkMixin { } (_: {
                  classes = [ 1 ];
                }))
              ];
            } [ { classes = [ "k" ]; } ]).classes;
        expectedError = err "gen-merge: a definition for option `schema.user.classes.";
      };
      # one entry value declared twice keeps its check
      test-one-entry-value-redeclared-keeps-its-check = {
        expr = read (
          kinds
            [
              oneEntry
              oneEntry
            ]
            [ 3 ]
        );
        expectedError = err "gen-merge: a definition for option `kinds.k.ports.${entry1}' is not of type `even'";
      };
      # two entry types differing only in a declared check do not merge (never one of them kept)
      test-distinct-checks-redeclared-refused = {
        expr = read (
          kinds
            [
              oneEntry
              (mkSchemaEntryType { collections.ports = typed [ ] (T.listOf T.int); })
            ]
            [ 4 ]
        );
        expectedError = err "gen-merge: option `kinds' is declared with types that do not merge";
      };

      # ── the closed field set: the shared check, naming the door the caller invoked ──
      test-unknown-field-defined = {
        expr =
          read
            (user {
              classes = {
                default = [ ];
                typo = 1;
              };
            } [ { classes = [ 1 ]; } ]).classes;
        expectedError = unknown "gen-schema.mkSchemaOption" "classes" "typo";
      };
      # on a kind that never defines the collection
      test-unknown-field-undefined = {
        expr =
          read
            (user {
              classes = {
                default = [ ];
                typo = 1;
              };
            } [ ]).kind;
        expectedError = unknown "gen-schema.mkSchemaOption" "classes" "typo";
      };
      test-unknown-field-collection-keys = {
        expr =
          read
            (genMerge.evalModuleTree { } [
              {
                options.schema = mkSchemaOption {
                  collections.classes = {
                    default = [ ];
                    typo = 1;
                  };
                };
              }
            ]).config.schema._collectionKeys;
        expectedError = unknown "gen-schema.mkSchemaOption" "classes" "typo";
      };
      test-unknown-field-entry-type-door = {
        expr =
          read
            (genMerge.evalModuleTree { } [
              {
                options.kinds = genMerge.mkOption {
                  type = T.lazyAttrsOf (mkSchemaEntryType {
                    collections.classes = {
                      default = [ ];
                      typo = 1;
                    };
                  });
                };
              }
              { kinds.k = { }; }
            ]).config.kinds.k.classes;
        expectedError = unknown "gen-schema.mkSchemaEntryType" "classes" "typo";
      };
      # an unknown field is refused before the key walk reaches its value (it aborted uncatchably)
      test-unknown-aborting-field-refused-at-the-key = {
        expr =
          let
            k = user {
              ports = {
                default = [ ];
                foo = abort "unknown field forced";
              };
            } [ ];
          in
          read (k.__functor k { }).key;
        expectedError = unknown "gen-schema.mkSchemaOption" "ports" "foo";
      };

      # ── `type`'s own refusals ──
      test-type-and-merge = {
        expr =
          read
            (user {
              classes = typed [ ] lsStr // {
                merge = a: b: a ++ b;
              };
            } [ ]).classes;
        expectedError = err "gen-schema: collection 'classes' declares both `type` and `merge`; a declared type merges its own definitions, so declare one of them";
      };
      test-type-on-builtin-inherits = {
        expr = read (user { inherits = typed [ ] (T.listOf T.raw); } [ ]).inherits;
        expectedError = err "gen-schema: collection 'inherits' is built in and takes no `type`; a built-in collection's container stays lazy";
      };
      test-type-on-builtin-validators = {
        expr = read (user { validators = typed [ ] (T.listOf T.raw); } [ ]).validators;
        expectedError = err "gen-schema: collection 'validators' is built in and takes no `type`; a built-in collection's container stays lazy";
      };
      test-type-not-a-type = {
        expr = read (user { classes = typed [ ] "listOf str"; } [ ]).classes;
        expectedError = err "gen-schema: collection 'classes': `type` must be an option type (a type record); got a string";
      };
      # ── a declared type's scalar default is an option default (values: `tests/collection-declared-type.nix`) ──
      # its definitions are the type's: two differing ones conflict, as nixpkgs refuses them
      test-scalar-default-conflict-str = {
        expr =
          read
            (user { p = typed null (T.nullOr T.str); } [
              { p = "x"; }
              { p = "y"; }
            ]).p;
        expectedError = err "gen-merge: the option `schema.user.p' has conflicting definitions";
      };
      test-scalar-default-conflict-int = {
        expr =
          read
            (user { p = typed 4 (T.nullOr T.int); } [
              { p = 7; }
              { p = 9; }
            ]).p;
        expectedError = err "gen-merge: the option `schema.user.p' has conflicting definitions";
      };
      # planted: a definition the type's check rejects is refused
      test-scalar-default-planted-definition = {
        expr = read (user { p = typed null (T.nullOr T.str); } [ { p = 1; } ]).p;
        expectedError = notString "schema.user.p" "1" "int";
      };
      # planted: a default the check rejects is refused where it answers, every definition discharged
      test-scalar-default-planted-default = {
        expr = read (user { p = typed 5 (T.nullOr T.str); } [ { p = genMerge.mkIf false "x"; } ]).p;
        expectedError = notString "schema.user.p" "5" "int";
      };

      # ── no default and no definition, the type stating no empty value: refused by name, as an
      # option of the type is ("accessed but has no value defined"); the type decides by its own
      # `emptyValue`, never by its name (`tests/collection-declared-type.nix` for the served half)
      test-undefined-typed-scalar-refuses-by-name = {
        expr = read (user { p.type = T.str; } [ ]).p;
        expectedError = undefinedP;
      };
      test-undefined-user-type-without-empty-value-refuses-by-name = {
        expr =
          read
            (user {
              p.type = genMerge.mkOptionType {
                name = "concat";
                check = builtins.isString;
                merge = _: defs: builtins.concatStringsSep "" (map (d: d.value) defs);
              };
            } [ ]).p;
        expectedError = undefinedP;
      };
      test-undefined-foreign-non-empty-list-refuses-by-name = {
        expr = read (user { p.type = lib.types.nonEmptyListOf lib.types.str; } [ ]).p;
        expectedError = undefinedP;
      };
      # a `listOf` whose `emptyValue` is overridden away, nixpkgs' own `nonEmptyListOf` construction
      test-undefined-list-without-empty-value-refuses-by-name = {
        expr =
          read
            (user {
              p.type = lsStr // {
                emptyValue = { };
              };
            } [ ]).p;
        expectedError = undefinedP;
      };
      # A seed alone answers only where no definition survives: a surviving definition the type
      # refuses, and a seed the type refuses, are still refused (a fold that swallowed the refusal
      # would serve the seed here)
      test-seeded-surviving-definition-the-type-refuses-is-refused = {
        expr =
          read
            (user { c = typed [ "d" ] (lib.types.nonEmptyListOf lib.types.str); } [ { c = [ ]; } ]).c;
        expectedError = err "gen-merge: a definition for option `schema.user.c' is not of type `non-empty (list of string)'.";
      };
      test-seeded-conflicting-surviving-definitions-are-refused = {
        expr =
          read
            (user { c = typed [ "d" ] T.raw; } [
              { c = [ "a" ]; }
              { c = [ "b" ]; }
            ]).c;
        expectedError = err "gen-merge: the option `schema.user.c' has conflicting definitions:";
      };
      test-seeded-discharged-with-a-refused-seed-is-refused = {
        expr =
          read
            (user { c = typed [ ] (lib.types.nonEmptyListOf lib.types.str); } [
              { c = genMerge.mkIf false [ "a" ]; }
            ]).c;
        expectedError = err "gen-merge: a definition for option `collections.c.default' is not of type `non-empty (list of string)'.";
      };
    };

  # A REGISTRY IS AN OPTION DECLARATION, AND A DECLARATION IN A `type` SLOT IS REFUSED.
  # `mkInstanceRegistry` returns `merge.mkOption { … }`, a `_type = "option"` record; its type is `.type`.
  # The declaration in an option's `type` slot is a category error on both engines: gen-merge's engine
  # refuses it by name (`typeDefect`), and nixpkgs' engine reads `type.deprecationMessage` off the
  # record and aborts, uncatchably, exactly as it does on its own twin (`lib.mkOption` inside
  # `lib.mkOption`'s `type`). The nixpkgs abort is parity (ADR-0039: nixpkgs does not serve its twin),
  # not a gen defect. The outer constructor of the nixpkgs cell is gen-merge's `mkOption`, so a guard
  # added there moves that cell and not its twin. The served crossings are pinned in
  # `ci/tests/registry-foreign-mount.nix`.
  flake.testsError.registry-in-a-type-slot =
    let
      schema = evalSchema { } [
        { config.schema.node.options.addr = genMerge.mkOption { type = genMerge.types.str; }; }
      ];
      reg = mkInstanceRegistry { } schema.node;
      defs = {
        config.nodes.n1.addr = "10.0.0.1";
      };
      nixpkgsRead =
        decl:
        (lib.evalModules {
          modules = [
            { options.nodes = decl; }
            defs
          ];
        }).config.nodes.n1.addr;
      aborts = {
        type = "EvalError";
        msg = "attribute 'deprecationMessage' missing";
      };
    in
    {
      test-a-registry-in-a-type-slot-is-refused-in-gen = {
        expr =
          (genMerge.evalModuleTree { } [
            { options.nodes = genMerge.mkOption { type = reg; }; }
            defs
          ]).config.nodes.n1.addr;
        expectedError = {
          type = "ThrownError";
          msg = "^gen-merge: option `nodes' declares a `type' that is a tagged `option' value, not a type$";
        };
      };
      test-a-registry-in-a-type-slot-aborts-in-nixpkgs-as-its-twin = {
        expr = nixpkgsRead (genMerge.mkOption { type = reg; });
        expectedError = aborts;
      };
      test-the-nixpkgs-twin-in-a-type-slot-aborts = {
        expr = nixpkgsRead (
          lib.mkOption {
            type = lib.mkOption {
              type = lib.types.attrsOf (
                lib.types.submodule { options.addr = lib.mkOption { type = lib.types.str; }; }
              );
            };
          }
        );
        expectedError = aborts;
      };
    };

  # WHO DECLARES `name`: the refusal TEXTS of `nameOption`. Values and catchability are
  # pinned in `ci/tests/name-option.nix`; these pin which refusal fired, on both routes where both reach it.
  flake.testsError.name-option =
    let
      inherit (genSchema)
        mkInstanceType
        identityHashForKind
        declarationOf
        mkCodec
        ;
      T = genMerge.types;
      kinds = evalSchema { } [
        {
          config.schema.host.options.addr = genMerge.mkOption { type = T.str; };
          config.schema.service.options.host = genMerge.mkOption { type = declarationOf "host"; };
        }
      ];
      hostsOption =
        route: o:
        if route == "T" then
          genMerge.mkOption {
            type = T.attrsOf (mkInstanceType o kinds.host);
            default = { };
          }
        else
          mkInstanceRegistry o kinds.host;
      hosts =
        route: o: defs:
        (genMerge.evalModuleTree { } [
          {
            options.hosts = hostsOption route o;
            config.hosts = defs;
          }
        ]).config.hosts;
      two = {
        h1.addr = "a";
        h2.addr = "a";
      };
      caller = extra: {
        nameOption = "caller";
        extraModules = extra;
      };
      declOf = type: extra: { options.name = lib.mkOption ({ inherit type; } // extra); };
      plain = extra: { extraModules = extra; };
      # The copied nixpkgs module of 13a, as `ci/tests/name-option.nix` has it.
      nm =
        { name, ... }:
        {
          options.name = lib.mkOption {
            type = lib.types.str;
            default = name;
            description = "The instance name (from the attrset key).";
          };
        };
      services =
        route: o: hostDefs: binding: target:
        let
          ev = genMerge.evalModuleTree { } [
            {
              options.hosts = hostsOption route o;
              options.services = mkInstanceRegistry { refs.host = binding ev.config.hosts; } kinds.service;
              config.hosts = hostDefs;
              config.services.s1.host = target;
            }
          ];
        in
        ev.config;
      plainBinding = hs: hs;
      codec = mkCodec { } kinds.service;
      exact = m: "^" + escapeRegex m + "$";
      unknownValue =
        door: v:
        exact "${door}: unknown nameOption ${builtins.toJSON v} (one of ${
          builtins.toJSON [
            "schema"
            "caller"
          ]
        })";
      undeclaredName = exact "gen-schema: mkIdentityModule: kind 'host' identifies instances by 'name', which this instance does not declare (identity keys: addr, name); 'name' is reserved and is declared by mkInstanceType unless the instance type is built with nameOption = \"caller\", when the caller's modules declare `options.name'";
      codecRefusal =
        got:
        exact "gen-schema: codec: ref field 'host' on kind 'service': the referenced value carries no string 'name' (got ${got}); a reference encodes as its referent's string name";
      # a target identified by more than its name is refused for that, before its name is read
      widerRefusal = exact "gen-schema: codec: ref field 'host' on kind 'service': the host it refers to is identified by addr, name, and a reference is saved automatically only when `name' is its whole declared identity. Give this field its own encode and decode, naming each value that may be saved (README, \"Saved references\").";
      unlocated = exact (
        refusals.unlocatedDeclaration "gen-schema: ref field 'host' on kind 'service'" "name"
          "an instance with name and id_hash"
      );
      perRoute = route: {
        # X1 · 13a, the copied nixpkgs module in an unchanged wrapper: WHICH refusal fires. A6 in
        # `ci/tests/name-option.nix` pins only that it fails; this pins gen-merge's duplicate-declaration
        # class, both declarations stating `default'. The file slots are left open. The refusal is lawful:
        # stock nixpkgs refuses the same composed set (the stock cell below), and `nameOption = "caller"`
        # serves the module (B2, 13b, in `ci/tests/name-option.nix`).
        "test-x1-copied-module-unchanged-wrapper-duplicate-declaration-${route}" = {
          expr = (hosts route (plain [ nm ]) two).h1.id_hash;
          expectedError = {
            type = "ThrownError";
            msg = "^gen-merge: The option `hosts\\.h1\\.name' in `[^']*' is already declared in `[^']*': both declarations state `default'$";
          };
        };
        # B6 · caller mode, no declaration: the stamp names `name` and the knob.
        "test-b6-undeclared-name-names-the-knob-${route}" = {
          expr = (hosts route (caller [ ]) two).h1.id_hash;
          expectedError = {
            type = "ThrownError";
            msg = undeclaredName;
          };
        };
        # C3 · a null-named instance BY VALUE: the resolver's locate rule (text F), unchanged code.
        "test-c3-null-name-by-value-is-unlocated-${route}" =
          let
            o = caller [ (declOf (lib.types.nullOr lib.types.str) { default = null; }) ];
          in
          {
            expr = (services route o two plainBinding (hosts route o two).h1).services.s1.host;
            expectedError = {
              type = "ThrownError";
              msg = unlocated;
            };
          };
        # D4 · an int-named instance BY VALUE: the same rule.
        "test-d4-int-name-by-value-is-unlocated-${route}" =
          let
            o = caller [ (declOf (lib.types.either lib.types.str lib.types.int) { }) ];
            defs.h1 = {
              addr = "a";
              name = 1;
            };
          in
          {
            expr = (services route o defs plainBinding (hosts route o defs).h1).services.s1.host;
            expectedError = {
              type = "ThrownError";
              msg = unlocated;
            };
          };
        # D3 · a `name` holding a function: the MINT's own refusal, at the stamp and at the recompute.
        "test-d3-function-name-mint-refuses-stamp-${route}" = {
          expr =
            (hosts route (caller [ (declOf lib.types.anything { }) ]) {
              h1 = {
                addr = "a";
                name.f = x: x;
              };
            }).h1.id_hash;
          expectedError = {
            type = "ThrownError";
            msg = "^identity: a lambda in an identity position";
          };
        };
        "test-d3-function-name-mint-refuses-recompute-${route}" = {
          expr =
            identityHashForKind kinds.host
              (hosts route (caller [ (declOf lib.types.anything { }) ]) {
                h1 = {
                  addr = "a";
                  name.f = x: x;
                };
              }).h1;
          expectedError = {
            type = "ThrownError";
            msg = "^identity: a lambda in an identity position";
          };
        };
        # D5 · declared, no default, never defined: gen-merge's own refusal; Schema supplies no value.
        "test-d5-undefined-name-stamp-${route}" = {
          expr = (hosts route (caller [ (declOf lib.types.str { }) ]) two).h1.id_hash;
          expectedError = {
            type = "ThrownError";
            msg = "^gen-merge: the option `hosts\\.h1\\.name' is used but not defined$";
          };
        };
        "test-d5-undefined-name-recompute-${route}" = {
          expr = identityHashForKind kinds.host (hosts route (caller [ (declOf lib.types.str { }) ]) two).h1;
          expectedError = {
            type = "ThrownError";
            msg = "^gen-merge: the option `hosts\\.h1\\.name' is used but not defined$";
          };
        };
        # E3 · a referent whose `name` is not a string, reached by identifier: refused at encode, here for its key set.
        "test-e3-codec-null-name-${route}" = {
          expr =
            codec.encode
              (services route (caller [
                (declOf (lib.types.nullOr lib.types.str) { default = null; })
              ]) two plainBinding "h1").services.s1;
          expectedError = {
            type = "ThrownError";
            msg = widerRefusal;
          };
        };
        "test-e3-codec-int-name-${route}" = {
          expr =
            codec.encode
              (services route (caller [ (declOf (lib.types.either lib.types.str lib.types.int) { }) ]) {
                h1 = {
                  addr = "a";
                  name = 1;
                };
              } plainBinding "h1").services.s1;
          expectedError = {
            type = "ThrownError";
            msg = widerRefusal;
          };
        };
        # E4 · a referent with no `name` (B6's instance), and a value that is no instance.
        "test-e4-codec-absent-name-${route}" = {
          expr = codec.encode (services route (caller [ ]) two plainBinding "h1").services.s1;
          expectedError = {
            type = "ThrownError";
            msg = widerRefusal;
          };
        };
        "test-e4-codec-non-instance-${route}" = {
          expr = codec.encode { host = "not-an-instance"; };
          expectedError = {
            type = "ThrownError";
            msg = codecRefusal "a string";
          };
        };
      };
    in
    perRoute "T"
    // perRoute "R"
    // {
      # X1 · stock: 13a's composed set under nixpkgs `evalModules`, the wrapper's `name` declaration as
      # `lib/instance.nix` states it plus the copied module's. Stock refuses it too. The comparison is like
      # with like: a bare submodule holding only the copied module serves, and is not this set.
      test-x1-stock-refuses-the-same-composed-set = {
        expr =
          (lib.evalModules {
            modules = [
              {
                options.hosts = lib.mkOption {
                  type = lib.types.attrsOf (
                    lib.types.submodule [
                      (
                        { name, ... }:
                        {
                          options.name = lib.mkOption {
                            type = lib.types.str;
                            default = name;
                          };
                        }
                      )
                      nm
                    ]
                  );
                };
                config.hosts.h1 = { };
              }
            ];
          }).config.hosts.h1.name;
        expectedError = {
          type = "ThrownError";
          msg = "^The option `hosts\\.h1\\.name' in `[^']*' is already declared in `[^']*'\\.$";
        };
      };
      # B9 · an unknown value, at each door's options step, the kind never supplied.
      test-b9-type-capitalised-value = {
        expr = mkInstanceType { nameOption = "Caller"; };
        expectedError = {
          type = "ThrownError";
          msg = unknownValue "gen-schema.mkInstanceType" "Caller";
        };
      };
      test-b9-type-bool-value = {
        expr = mkInstanceType { nameOption = true; };
        expectedError = {
          type = "ThrownError";
          msg = unknownValue "gen-schema.mkInstanceType" true;
        };
      };
      test-b9-registry-capitalised-value = {
        expr = mkInstanceRegistry { nameOption = "Caller"; };
        expectedError = {
          type = "ThrownError";
          msg = unknownValue "gen-schema.mkInstanceRegistry" "Caller";
        };
      };
      test-b9-registry-bool-value = {
        expr = mkInstanceRegistry { nameOption = true; };
        expectedError = {
          type = "ThrownError";
          msg = unknownValue "gen-schema.mkInstanceRegistry" true;
        };
      };
      # A8 · a direct `mkIdentityModule` caller handing keys as data, missing a key other than `name`:
      # the refusal names that key and carries no clause about `name`.
      test-a8-undeclared-other-key-has-no-name-clause = {
        expr =
          (genMerge.evalModuleTree { } [
            (mkIdentityModule (kindOfModules { options.load = genMerge.mkOption { type = T.str; }; }) [
              "load"
              "name"
            ])
            {
              options.name = genMerge.mkOption {
                type = T.str;
                default = "x";
              };
            }
          ]).config.id_hash;
        expectedError = {
          type = "ThrownError";
          msg = "^gen-schema: mkIdentityModule: kind 'host' identifies instances by 'load', which this instance does not declare \\(identity keys: load, name\\)$";
        };
      };
    };

  # SAVED REFERENCES: which refusal, and the two limits that are not refusals.
  flake.testsError.saved-references =
    let
      # one registry whose refined field `x' refers to its own members
      ringed =
        {
          own ? false,
          extraModules ? [ ],
          field ? {
            type = genSchema.refined (t.nullOr (genSchema.declarationOf "host")) {
              check = _: true;
              message = "yes";
            };
            default = null;
          },
        }:
        members:
        (genMerge.evalModuleTree { } [
          (
            { config, ... }:
            {
              options.r =
                mkInstanceRegistry
                  {
                    inherit extraModules;
                    ${if own then "ownRefs" else "refs"}.x = if own then { } else config.r;
                  }
                  (evalSchema { } [
                    {
                      config.schema.host.options.x = genMerge.mkOption field;
                    }
                  ]).host;
              config.r = members config.r;
            }
          )
        ]).config.r;
      t = genMerge.types;
      opt = type: genMerge.mkOption { inherit type; };
      ref = genSchema.declarationOf "host";
      kinds =
        host: type:
        evalSchema { } [
          {
            config.schema.host = host;
            config.schema.vm = host;
            config.schema.use.options.host = opt type;
          }
        ];
      reg =
        kind: hosts:
        (genMerge.evalModuleTree { } [
          {
            options.hosts = mkInstanceRegistry { } kind;
            config.hosts = hosts;
          }
        ]).config.hosts;
      codec = k: genSchema.mkCodec { } k.use;
      enc = k: v: (codec k).json.serialize { host = v; };
      use =
        k: registry: host:
        (genMerge.evalModuleTree { } [
          {
            options.uses = mkInstanceRegistry { refs.host = registry; } k.use;
            config.uses.u.host = host;
          }
        ]).config.uses.u.host;
      saved = kind: fields: {
        __reference = 1;
        inherit kind fields;
      };
      two = {
        options.addr = opt t.str;
      };
      k = kinds { } ref;
      k2 = kinds two ref;
      r2 = reg k2.host { a.addr = "A"; };
      tuple = {
        name = "a";
        addr = "A";
      };
      at = "gen-schema: ref field 'host' on kind 'use': ";
      thrown = msg: {
        type = "ThrownError";
        msg = "^" + escapeRegex msg;
      };
      pair = import ./test-fixtures/saved-reference-pair.nix {
        kind = "host";
        allow = [
          "name"
          "addr"
        ];
        domain = "prod";
      };
      peers =
        (evalSchema { } [
          {
            config.schema.host.options.peer = genMerge.mkOption {
              type = t.nullOr ref;
              default = null;
            };
          }
        ]).host;
      peered =
        hosts:
        let
          e = genMerge.evalModuleTree { } [
            (
              { config, ... }:
              {
                options.hosts = mkInstanceRegistry {
                  ownRefs.peer = { };
                } peers;
                config.hosts = hosts config.hosts;
              }
            )
          ];
        in
        e.config.hosts;
      withUse =
        use:
        evalSchema { } [
          {
            config.schema.host = { };
            config.schema.use = use;
          }
        ];
      markedKinds = mark: withUse { options.host = opt ref // mark; };
      hooked = markedKinds { coerce = true; };
      hookedOf =
        type:
        withUse {
          options.host = opt type // {
            coerce = true;
          };
        };
      hookedLazy = hookedOf (t.lazyAttrsOf ref);
      hookedRefined = hookedOf (
        genSchema.refined (t.lazyAttrsOf ref) {
          check = v: v ? x;
          message = "m";
        }
      );
      # answers b and reads neither of its arguments
      constant =
        kind:
        let
          instances = reg kind.host {
            a = { };
            b = { };
          };
        in
        {
          inherit instances;
          coerce = _: _: instances.b;
        };
      loadPeer = {
        a.peer = saved "host" { name = "b"; };
        b = { };
      };
    in
    {
      test-save-names-the-identity-and-the-pair = {
        expr = enc k2 (reg k2.host { a.addr = throw "READ"; }).a;
        expectedError = thrown "gen-schema: codec: ref field 'host' on kind 'use': the host it refers to is identified by addr, name, and a reference is saved automatically only when `name' is its whole declared identity. Give this field its own encode and decode, naming each value that may be saved (README, \"Saved references\").";
      };
      # THE MARK `coerce = true': where it may stand, what it may hold, and that it is never settled in silence
      test-a-hook-needs-the-mark = {
        expr = (use k (constant k) (abort "VALUE")).name;
        expectedError = thrown "gen-schema: mkInstanceRegistry: refs.host has a `coerce' hook, and kind 'use' does not declare it. Write `// { coerce = true; }' on the option 'host' of the kind";
      };
      test-a-hook-on-a-field-marked-false = {
        expr = (use (markedKinds { coerce = false; }) (constant k) "a").name;
        expectedError = thrown "gen-schema: mkInstanceRegistry: refs.host has a `coerce' hook, and kind 'use' does not declare it.";
      };
      test-a-marked-field-has-no-automatic-codec = {
        expr = codec hooked;
        expectedError = thrown "gen-schema: codec: ref field 'host' on kind 'use' is declared `coerce = true', so it holds what a registry's hook answers, and its references are not saved by themselves. Give this field its own encode and decode, or exclude it";
      };
      test-a-marked-field-refuses-an-old-file = {
        expr = ((codec hooked).json.deserialize "not even read").host;
        expectedError = thrown "gen-schema: codec: ref field 'host' on kind 'use' is declared `coerce = true'";
      };
      test-the-mark-is-a-boolean = {
        expr = (markedKinds { coerce = "yes"; }).use.refs;
        expectedError.msg = "gen-schema: option 'host' \\(declared in .*\\): `coerce' must be true or false, got a string";
      };
      test-the-mark-sits-on-a-reference = {
        expr =
          (withUse {
            options.addr = opt t.str // {
              coerce = true;
            };
          }).use.refs;
        expectedError.msg = "gen-schema: option 'addr' \\(declared in .*\\): `coerce' says that a registry's hook resolves a reference, and this option is not a reference field";
      };
      # an option that is called `coerce' is no mark
      test-an-option-called-coerce = {
        expr =
          builtins.attrNames
            (withUse {
              options.net.coerce = opt t.bool;
              options.coerce = opt ref;
            }).use.refs;
        expected = [ "coerce" ];
      };
      test-marks-that-disagree = {
        expr =
          (evalSchema { } [
            {
              config.schema.host = { };
              config.schema.base.options.host = opt ref // {
                coerce = true;
              };
              config.schema.use = {
                inherits = [ "base" ];
                options.host = opt ref // {
                  coerce = false;
                };
              };
            }
          ]).use.refs;
        expectedError.msg = "gen-schema: option 'host' \\(declared in .*\\): one declaration states `coerce = true' and another `coerce = false'";
      };
      test-derive-returns-a-record-for-a-hooked-field = {
        expr =
          (genMerge.evalModuleTree { } [
            {
              options.uses = mkInstanceRegistry {
                refs.host = constant k;
                derive = _: { u.host = saved "host" { name = "a"; }; };
              } hooked.use;
              config.uses.u.host = "a";
            }
          ]).config.uses.u.host.name;
        expectedError = thrown "gen-schema: ref field 'derive.host' on kind 'use': a saved reference, and the kind declares this field `coerce = true', so it holds what its hook answers. Return the member itself.";
      };
      # A hook that ignores its value: nothing looks at the value either, so what no `tryEval' could catch serves.
      test-a-hook-gets-its-value-unread = {
        expr = map (v: v.name) [
          (use hooked (constant k) { }.missing)
          (use hooked (constant k) (abort "VALUE"))
          (use hooked (constant k) (1 + "x"))
          (use hookedLazy (constant k) { x = { }.missing; }).x
          (use hookedRefined (constant k) { x = abort "VALUE"; }).x
        ];
        expected = [
          "b"
          "b"
          "b"
          "b"
          "b"
        ];
      };
      test-a-hook-gets-a-value-computed-from-its-own-field = {
        expr =
          let
            own =
              kind: host:
              (genMerge.evalModuleTree { } [
                (
                  { config, ... }:
                  {
                    options.uses = mkInstanceRegistry { refs.host = constant k; } kind.use;
                    config.uses.u.host = host config.uses.u.host;
                  }
                )
              ]).config.uses.u.host;
          in
          [
            (own hooked (self: self.name)).name
            (own hookedLazy (self: {
              x = self.x.name;
            })).x.name
          ];
        expected = [
          "b"
          "b"
        ];
      };
      test-save-of-a-value-without-identity = {
        expr = enc k { name = "a"; };
        expectedError = thrown "gen-schema: codec: ref field 'host' on kind 'use': the referenced value declares no identity";
      };
      # what is refused for its key set is refused before its name is read, or named
      test-save-reads-no-name-of-a-wider-identity = {
        expr =
          enc k2
            (reg k2.host {
              a = {
                name = throw "NAME";
                addr = throw "ADDR";
              };
            }).a;
        expectedError = thrown "gen-schema: codec: ref field 'host' on kind 'use': the host it refers to is identified by addr, name, and";
      };
      test-save-reads-no-name-of-an-identity-without-one =
        let
          pinned = kinds {
            options.addr = opt t.str;
            config._identity.keys = [ "addr" ];
          } ref;
        in
        {
          expr =
            enc pinned
              (reg pinned.host {
                a = {
                  name = throw "NAME";
                  addr = throw "ADDR";
                };
              }).a;
          expectedError = thrown "gen-schema: codec: ref field 'host' on kind 'use': the host it refers to is identified by addr, and";
        };
      # `name' is the whole identity and is no string: the one case left to the value
      test-save-of-a-name-that-is-no-string = {
        expr = enc k (
          (genMerge.evalModuleTree { } [
            {
              options.hosts = mkInstanceRegistry {
                nameOption = "caller";
                extraModules = [ { options.name = opt t.int; } ];
              } k.host;
              config.hosts.a.name = 1;
            }
          ]).config.hosts.a
        );
        expectedError = thrown "gen-schema: codec: ref field 'host' on kind 'use': the referenced value carries no string 'name' (got an int); a reference encodes as its referent's string name";
      };
      test-bare-name-in-a-file = {
        expr = ((codec k).json.deserialize ''{"host":"a"}'').host;
        expectedError = thrown "gen-schema: codec: ref field 'host' on kind 'use': the bare name \"a\" is not a saved reference to host.";
      };
      test-missing = {
        expr = (use k2 r2 (saved "host" (tuple // { addr = "Z"; }))).name;
        expectedError = thrown "${at}the saved reference to host (fields addr, name) matches no entry of the bound registry";
      };
      test-ambiguous = {
        expr =
          (use k2 (reg k2.host {
            a.addr = "A";
            z = {
              name = "a";
              addr = "A";
            };
          }) (saved "host" tuple)).name;
        expectedError = thrown "${at}the saved reference to host (fields addr, name) matches 2 entries (a, z).";
      };
      test-wrong-kind = {
        expr = (use k2 r2 (saved "vm" tuple)).name;
        expectedError = thrown "${at}the saved reference is to a vm, and this field refers to a host";
      };
      test-wrong-registry = {
        expr = (use k2 (reg k2.vm { a.addr = "A"; }) (saved "host" tuple)).name;
        expectedError = thrown "${at}the saved reference to host (fields addr, name) was looked up in a registry of another kind.";
      };
      test-malformed = {
        expr = (use k2 r2 (saved "host" { })).name;
        expectedError = thrown "${at}malformed saved reference.";
      };
      test-refinement-over-the-member = {
        expr =
          let
            kk = kinds two (
              genSchema.refined ref {
                check = h: h.addr or "A" != "A";
                message = "not A";
              }
            );
          in
          (use kk (reg kk.host { a.addr = "A"; }) (saved "host" tuple)).name;
        expectedError = thrown "gen-merge: a definition for option `uses.u.host' is not of the expected type: not A";
      };
      # the field's own type refuses, also where nothing is saved
      test-refinement-over-a-container = {
        expr =
          let
            kk = kinds two (
              genSchema.refined (t.listOf ref) {
                check = v: builtins.length v < 2;
                message = "at most one";
              }
            );
          in
          (use kk (reg kk.host { a.addr = "A"; }) [
            "a"
            "a"
          ]);
        expectedError = thrown "gen-merge: a definition for option `uses.u.host' is not of type `list of (reference to a host instance)'";
      };
      test-pair-refuses-an-unlisted-identity-before-reading-it = {
        expr =
          let
            kk = kinds {
              options = {
                addr = opt t.str;
                token = opt t.str;
              };
            } ref;
          in
          pair.encode
            (reg kk.host {
              a = {
                addr = throw "READ";
                token = throw "READ";
              };
            }).a;
        expectedError = thrown "this host is identified by addr name token, and the file may hold addr name";
      };
      test-pair-refuses-another-domain = {
        expr = pair.decode (saved "host" tuple // { domain = "dev"; });
        expectedError = thrown "saved in domain \"dev\", read in domain prod";
      };
      # A member blocks a load only where it cannot be ruled out.
      test-a-member-of-another-name-never-blocks = {
        expr =
          (use k2 (reg k2.host {
            a.addr = "A";
            b.addr = throw "BROKEN";
            c = {
              name = "c";
              addr = throw "BROKEN";
            };
          }) (saved "host" tuple)).name;
        expected = "a";
      };
      test-a-member-of-the-same-name-with-a-broken-field-refuses = {
        expr =
          (use k2 (reg k2.host {
            a.addr = "A";
            z = {
              name = "a";
              addr = throw "BROKEN";
            };
          }) (saved "host" tuple)).name;
        expectedError = thrown "BROKEN";
      };
      test-a-member-with-an-unreadable-name-refuses = {
        expr =
          (use k2 (reg k2.host {
            a.addr = "A";
            b = {
              name = throw "BROKEN";
              addr = "B";
            };
          }) (saved "host" tuple)).name;
        expectedError = thrown "${at}the name of registry member 'b' cannot be read, so it cannot be ruled out.";
      };
      # the comparison stops at the first field that differs: `token' of `a' is not read
      test-comparison-stops-at-the-first-difference = {
        expr =
          let
            kk = kinds {
              options = {
                addr = opt t.str;
                token = opt t.str;
              };
            } ref;
          in
          (use kk (reg kk.host {
            a = {
              addr = "other";
              token = throw "READ";
            };
            z = {
              name = "a";
              addr = "A";
              token = "T";
            };
          }) (saved "host" (tuple // { token = "T"; }))).addr;
        expected = "A";
      };
      # A record that reads nothing: an unused reference stays lazy.
      test-an-unused-reference-reads-no-member = {
        expr =
          (genMerge.evalModuleTree { } [
            {
              options.uses = mkInstanceRegistry {
                refs.host = reg k2.host { a.name = throw "BROKEN"; };
              } k2.use;
              config.uses.u.host = saved "host" tuple;
            }
          ]).config.uses.u.name;
        expected = "u";
      };
      # Limit (ADR-0025 item 1): a member name computed from a reference that the same registry
      # resolves from a saved record. The control writes the reference as a key.
      test-a-name-computed-from-a-loaded-reference-aborts = {
        expr = (peered (r: loadPeer // { c.name = "${r.a.peer.name}-x"; })).a.peer.name;
        expectedError = {
          type = "EvalError";
          msg = "infinite recursion encountered";
        };
      };
      # KNOWN GAP, no refusal: a member whose key is not its name, in a registry whose strict check asks for it. No
      # entry stands at the name, so every member is read, the one under its check included. The member given by value
      # recurses on ceed63cb too, and a key serves; `lazy = true' on the refinement is the way out, and serves.
      test-a-renamed-member-under-a-strict-check-recurses = {
        expr =
          (ringed { } (_: {
            a.x = saved "host" { name = "n"; };
            k.name = "n";
          })).a.x.name;
        expectedError = {
          type = "EvalError";
          msg = "infinite recursion encountered";
        };
      };
      # the same where an entry stands at the name and nobody has it: every member is read, to say so truly
      test-a-missing-member-under-a-strict-check-recurses = {
        expr =
          (ringed { } (_: {
            a.x = saved "host" { name = "b"; };
            b.name = "c";
          })).a.x.name;
        expectedError = {
          type = "EvalError";
          msg = "infinite recursion encountered";
        };
      };
      test-a-renamed-member-given-by-value-recurses = {
        expr =
          (ringed { } (r: {
            a.x = r.k;
            k.name = "n";
          })).a.x.name;
        expectedError = {
          type = "EvalError";
          msg = "infinite recursion encountered";
        };
      };
      test-a-second-member-in-a-ring-is-refused = {
        expr =
          (ringed { } (_: {
            a.x = saved "host" { name = "b"; };
            b = { };
            z.name = "b";
          })).a.x.name;
        expectedError = thrown "gen-schema: ref field 'x' on kind 'host': the saved reference to host (fields name) matches 2 entries (b, z).";
      };
      # Another declaration of a deferred field states an `apply', of the kind or in `extraModules'.
      test-a-saved-reference-under-another-apply = {
        expr =
          (ringed
            {
              own = true;
              extraModules = [ (_: { options.x = genMerge.mkOption { apply = v: v; }; }) ];
            }
            (_: {
              a.x = saved "host" { name = "b"; };
              b = { };
            })
          ).a.x.name;
        expectedError = thrown "gen-schema: ref field 'x' on kind 'host': a saved reference, and another declaration of this deferred field states an `apply', which would be given the record. Move that `apply' to an option that reads this one, or write the member's key.";
      };
      # a deferred field that nobody defined keeps the engine's own words
      test-an-unset-deferred-reference = {
        expr =
          (ringed
            {
              field = {
                type = genSchema.declarationOf "host";
              };
              own = true;
            }
            (_: {
              a = { };
            })
          ).a.x;
        expectedError = {
          type = "ThrownError";
          msg = "the option `r.a.x' is used but";
        };
      };
      # only a field the load needs recurses: this one belongs to a member of another name
      test-another-members-field-computed-from-the-reference-serves = {
        expr =
          let
            sk =
              (evalSchema { } [
                {
                  config.schema.host.options = {
                    addr = opt t.str;
                    peer = genMerge.mkOption {
                      type = t.nullOr ref;
                      default = null;
                    };
                  };
                }
              ]).host;
            e = genMerge.evalModuleTree { } [
              (
                { config, ... }:
                {
                  options.hosts = mkInstanceRegistry {
                    ownRefs.peer = { };
                  } sk;
                  config.hosts = {
                    a = {
                      addr = "A";
                      peer = saved "host" {
                        name = "b";
                        addr = "B";
                      };
                    };
                    b.addr = "B";
                    c.addr = "${config.hosts.a.peer.addr}-c";
                  };
                }
              )
            ];
          in
          e.config.hosts.a.peer.name;
        expected = "b";
      };
      test-the-same-name-from-a-written-key-reads = {
        expr =
          (peered (
            r:
            loadPeer
            // {
              a.peer = "b";
              c.name = "${r.a.peer.name}-x";
            }
          )).a.peer.name;
        expected = "b";
      };
    };

  # Two registries put together refuse a second member by name; a set mixed by hand cannot be mapped where a check of one
  # of its entries needs the reference.
  flake.testsError.registry-composition-refusals =
    let
      p = import ./test-fixtures/registries-composed.nix { inherit lib genSchema genMerge; };
      second = {
        type = "ThrownError";
        msg = "^${escapeRegex "gen-schema: ref field 'host' on kind 'service': the saved reference to host (fields name) matches 2 entries (a, b)."}";
      };
    in
    lib.concatMapAttrs (
      engine: _:
      lib.concatMapAttrs (way: members: {
        "test-${engine}-${way}-names-both" = {
          expr = p.load engine members;
          expectedError = second;
        };
      }) (p.ways engine "a")
      // {
        "test-${engine}-mapped-by-hand-names-both" = {
          expr = p.load engine (builtins.mapAttrs (_: h: h) (p.mixed engine p.strict "a"));
          expectedError = second;
        };
        "test-${engine}-foreign-declarations-names-both" = {
          expr = (p.foreign "declarations" engine "a").both.b.tag;
          expectedError = second;
        };
        "test-${engine}-foreign-mapped-by-hand-recurses" = {
          expr = (p.foreign "mapped" engine "b2").theirs.b.tag;
          expectedError = {
            type = "EvalError";
            msg = "infinite recursion encountered";
          };
        };
        "test-${engine}-foreign-mapped-by-hand-with-a-second-recurses" = {
          expr = (p.foreign "mapped" engine "a").theirs.b.tag;
          expectedError = {
            type = "EvalError";
            msg = "infinite recursion encountered";
          };
        };
        "test-${engine}-deferred-missing-name-in-a-ring-is-refused" = {
          expr =
            let
              kinds = evalSchema { } [
                {
                  config.schema.host.options.peer = genMerge.mkOption {
                    type = genMerge.types.nullOr (genSchema.declarationOf "host");
                    default = null;
                  };
                }
              ];
            in
            (p.engines.${engine} [
              (
                { config, ... }:
                {
                  options.hosts = mkInstanceRegistry {
                    refinements.peer = [
                      {
                        check = _: true;
                        message = "yes";
                      }
                    ];
                    ownRefs.peer = { };
                  } kinds.host;
                  config.hosts = {
                    a.peer = p.saved "host" "b";
                    b.name = "c";
                  };
                }
              )
            ]).config.hosts.a.peer.name;
          expectedError = {
            type = "ThrownError";
            msg = "^${escapeRegex "gen-schema: ref field 'peer' on kind 'host': the saved reference to host (fields name) matches no entry of the bound registry"}";
          };
        };
      }
    ) p.engines;
}
