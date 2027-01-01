# mkIdentityModule — content-addressed instance identity, the REFLECTION half.
#
# Injects `id_hash`, a read-only `"<kind>:" + SHA-256` over a kind's primitive
# option values AND the kind's minted identity, so two instances are equal iff they
# are instances of one declaration with equal identifying fields. Identity keys are
# discovered by reflection over the kind's primitive options (str/int/bool/float),
# excluding the declared `identity = false` opt-outs, or pinned explicitly via
# `_identity.keys`.
#
# ★ THE KIND ENTERS AS A LABELLED COMPONENT, `_identity`, whose value is the kind's
# mark (`__mint.minted`) — the relatum's value is its derived identity, never its
# identifier (ADR-0016 ruling 4). A NAME keys nothing here (ADR-0034): two
# declarations sharing a name are two kinds, and their instances mint two
# identities. The tag stays the display name, so `<kind>:<64 hex>` splits on its
# first colon as before; the mark cannot be the tag because gen-identity refuses a
# `:` in one. `_identity` cannot collide with an identity key: this module declares
# it as a submodule, and `canonicalPreimage` refuses a duplicate label by name.
#
# ★ THE STAMP INHERITS THE MARK'S DOMAIN. `id_hash` is defined only where the
# kind's mark is: the mark is minted over the declaration's inert content, so a
# kind whose declaration reads an instance's identity (an option description or
# default that interpolates an `id_hash` of its own kind, directly or through a
# cycle of kinds) has no well-founded stamp and diverges — loud and uncatchable,
# the standing ADR-0033 gives any read of a stratum's in-flight output, and the
# same standing `kind-mark.nix` states for the declaration-time cycle. A name-only
# stamp answered there because it never forced the mark.
#
# ★ THE MINT IS NOT HERE. `hashIdentity` — the substrate's one minting authority,
# ADR-0016 ruling 5 — lives in `gen-identity`, a dependency-free leaf, and arrives
# injected as `identity`. Nothing in this file mints, and nothing re-exports the
# mint under gen-schema's name: re-exporting another library's value re-exports its
# build (ADR-0014), so a consumer that wants the mint takes the leaf.
#
# What this file owns is the half that is a MODULE-SYSTEM concern in every part —
# deciding WHICH of a kind's declared options are identity keys, recomputing an
# instance's hash from a kind value, and stamping `id_hash`. It reads option
# metadata (`opt.type.name`, the `identity = false` opt-out) and
# builds options with `merge.mkOption`. It CONSTRUCTS with the injected mint inside
# gen-schema's own evaluation, which is ADR-0014's constructing arm.
#
# This is the structural-identity primitive instances add on top of bare schema
# kinds (see instance.nix).
{
  prelude,
  merge,
  identity,
  isSchemaKind,
  stampOk,
  stampRefusal,
}:
let
  # THE identity-key predicate. It used to need a warning about two derivations agreeing; it no
  # longer does, because there is one. `identityKeysForKind` below is the single derivation, and
  # BOTH readers — the stamp (`mkIdentityModule`, which now takes the key set as data) and the
  # recompute (`identityHashForKind`) — take their keys from it. The agreement is structural rather
  # than maintained, so a key one side counts and the other does not is no longer expressible.
  #
  # Reflection dispatches on the option's type NAME. gen-types leaf checkers name primitives
  # "string"/"int"/"bool"; nixpkgs `lib.types` names the same primitive "str"/"int"/"bool". Both
  # spellings are accepted so a kind declared with EITHER type system reflects identically — den
  # declares every entity option with nixpkgs `lib.types`, so a nixpkgs-str field (e.g. a home's
  # `system`) must reflect, else same-named instances that differ only in it collapse to one id_hash.
  #
  # `float` is a primitive here for the same reason the encoder normalises integral floats: identity
  # follows the language's `==`, and a float-typed option is a declared field two instances can
  # differ in. Both type systems spell it "float". The encoder's strict |v| < 2^53 domain is
  # therefore reachable from an ordinary declaration, and refuses by name at mint time.
  #
  # `internal` is NOT read. It is presentation only (nixpkgs' meaning: hidden from generated docs),
  # so a system-owned field declared `internal = true` is an identity key like any other primitive.
  # Among primitive-typed options the declared `identity = false` is the one exclusion channel
  # (ADR-0016 ruling 5's declared exception). The type filter is a second, standing exclusion: a
  # non-primitive option is never a key, and `identity` on one is inert.
  primitiveTypeNames = [
    "string"
    "str"
    "int"
    "bool"
    "float"
  ];
  isPrimitiveOption =
    _name: opt:
    (opt ? type) && prelude.elem (opt.type.name or "") primitiveTypeNames && (opt.identity or true);

  # ★ THE IDENTITY-KEY SET, DERIVED AT THE KIND BOUNDARY — the one derivation, and the boundary is
  # the point. An entity's identity is a function of its KIND's option set (ADR-0016 ruling 5), and a
  # kind's option set is closed the moment the kind is a value. So the keys are derived by evaluating
  # the kind module AS ITS OWN CLOSED STRATUM — one eval, outside the instance fixpoint entirely —
  # rather than read out of the fixpoint that is still collecting declarations. ADR-0033: nothing
  # consumes its own stratum's in-flight output. Reading the instance's merged `options` was exactly
  # that read, and it does not diverge only because the module system gathers declarations before it
  # realizes config, so the read succeeds and returns whatever the sweep happened to reach.
  #
  # WHAT THIS BUYS, BY CONSTRUCTION AND NOT BY CHECK. An option contributed through `extraModules`,
  # through a `refs` binding module, through a refinement, or by any module a caller adds to the
  # instance submodule has NOWHERE TO ATTACH: the key set was a value before those modules were seen.
  # That contribution is not refused, it is inexpressible — the shape `gen-scope/lib/mint.nix` takes
  # with its `kinds` argument, whose comment states the same reach ("an expression with nowhere to
  # attach", "what is owed is dataflow and not a check").
  #
  # ★ THE SOURCE IS THE KIND'S OWN EVALUATION: the module an instance imports, not a published
  # field about it. Both entry arms publish that same plane as `kindValue.options` — a kind declared
  # through gen-aspects' `schemaOption`, which keeps its declarations in `__defsModule.imports`,
  # included — and both answer `__functor`, so both evaluate here and the two agree. Reading the
  # import keeps this derivation's reach the instance's by construction: a derivation over a field
  # that disagreed with the import would mint over a different key set than the stamp those
  # instances carry, collapsing two instances differing only in a kind option onto one identity.
  #
  # `name` is prepended because `mkInstanceType` injects it at INSTANCE eval: it is an identity key
  # by construction and is not in the kind's own option set to be reflected out of it. A kind whose
  # instances differ only in `name` collapsing to one identity is the silent-collapse class one door
  # over, so it is added here rather than left to a reflection that cannot see it.
  #
  # ★ BASE MODULE ARGS, BECAUSE THIS IS A SECOND APPLICATION OF THE KIND'S MODULES. Reading the
  # option set AT ALL applies them, and a module whose body is `{ lib, ... }: lib.mkIf …` forces its
  # argument to produce its own WHNF — so an argument-less application here refuses under ADR-0033
  # even though nothing but option NAMES is wanted. Reading names is safe only for a module that
  # forces its argument inside an option DEFAULT, which is the narrower shape, not the class.
  #
  # ★ THE CHANNEL IS A NAMED FORMAL, and it is OPTIONS-FIRST so an omitted set is a refusal AT THE
  # CALL SITE naming the argument, not a function surfacing as a list somewhere downstream. Same
  # vocabulary as `mkSchemaOption { specialArgs = …; }` and as `entry-type.nix`'s `introspect`: at a
  # direct engine call there is no type for a method to hang on, so `evalModuleTree`'s own published
  # `specialArgs ? { }` is reached by an ordinary formal.
  #
  # Defaulted, so the two callers differ only in what they have: `mkInstanceType` passes the set it
  # received, and `identityHashForKind` below — the reflection path, which takes no such argument —
  # passes nothing and keeps today's behaviour exactly.
  # OPTIONS door: the sole formal is optional, so the options step is a
  # closed `prelude.door`. An unknown option is refused by name and catchably at
  # `identityKeysForKind opts`'s own WHNF, with `kindValue` never supplied (§v1.9 cell 1'), and the
  # contract is published as data.
  identityKeysForKind = prelude.door {
    name = "gen-schema.identityKeysForKind";
    optional = [ "specialArgs" ];
  } (o: identityKeysForKindCore (o.specialArgs or { }));
  identityKeysForKindCore =
    specialArgs: kindValue:
    prelude.sort (a: b: a < b) (
      prelude.unique (
        [ "name" ]
        ++ prelude.attrNames (
          prelude.filterAttrs isPrimitiveOption (
            merge.declaredOptions { specialArgs = specialArgs; } [ kindValue ]
          )
        )
      )
    );
  kindOperand =
    who: v:
    if isSchemaKind v then
      v
    else if builtins.isString v then
      throw "gen-schema: ${who}: a kind name is a reference, and this door takes the kind declaration (a kind value carrying `__mint.minted`); got the string '${v}'"
    else
      throw "gen-schema: ${who}: expected a kind value carrying a mint-backed mark (`__mint.minted`); got ${
        if builtins.isAttrs v then "an attrset with no mark" else builtins.typeOf v
      }";
in
{
  inherit identityKeysForKind;

  # identityHashForKind kindValue instance — THE recompute path, for a consumer that HAS the kind's processed
  # KIND-VALUE. It takes its keys from `identityKeysForKind`, which is also where the stamp gets them, so it
  # agrees with the stamp by construction rather than by two reflections being kept in step. Routes through
  # the SAME `hashIdentity`, so it can drift from neither.
  #
  # It is the SOLE recompute path because there is one minting authority and a second derivation that can
  # disagree with the first is one derivation too many. A value-reflecting twin — keeping any attribute whose
  # VALUE is primitive — cannot honour that: an instance value carries no option metadata, so it can see
  # neither the declared type nor the `identity = false` opt-out, and a method's return is a plain primitive
  # attribute in `config` that it would admit as an identity key. Kind-DISCOVERY (recompute per candidate
  # kind, match the carried `id_hash`) is served here, by a caller holding the kind value.
  #
  # DISCOVERY PROPERTY: a recompute that does NOT match the carried hash means the kind guess is wrong — and
  # since a WRONG-kind false match needs a sha256 collision across different preimages (negligible), a
  # non-match is a reliable "not this kind". If two gen-schema pins' formulas ever diverged, EVERY instance
  # would mismatch → the namespace matches NO kind → the consumer's strict gate aborts NAMED (a loud MISS,
  # never a misclassification).
  #
  # ★ TOTAL OVER CANDIDATE KINDS, which is why the codomain is `identity | null`. Discovery iterates over
  # candidates that are, by construction, mostly wrong, so an instance not carrying a candidate's identity
  # keys is an EXPECTED absence and not a caller error — the shape `codec.nix` answers rather than refuses,
  # where `ref.nix`, `methods.nix` and `mkIdentityModule` below all refuse by name because each is invoked
  # on an instance of the kind in hand. The guard tests PRESENCE and nothing else: such a candidate answers
  # `null`, and `null` is not an identity, mints nothing, and cannot be read back as a hash. Whether a
  # VALUE may bear an identity at all is the MINT's own question, and a domain predicate re-derived here
  # would be a second copy of it, decaying independently of its source. So one residue stands, stated
  # rather than hidden: where the instance CARRIES a candidate's identity key at a value the mint refuses —
  # a lambda, a path, a derivation, at any depth — the mint's named refusal PROPAGATES, and a consumer
  # iterating over candidates of unknown shape wraps the call in `tryEval`, which catches that refusal.
  #
  # Reflection path only, and it now parts from the stamp in TWO places: a kind pinning explicit
  # `_identity.keys` (the instance carries those, not the kind-value), and the `null` answer above, which
  # a stamp computed over an instance of its own kind has no counterpart for.
  identityHashForKind =
    kindValue0:
    let
      kindValue = kindOperand "identityHashForKind" kindValue0;
      # THE RECOMPUTE PATH HOLDS THE WHOLE STAMP, as `id_hash` does: its answer is
      # an identity, and an instance imports past a `//` copy of its kind's identity cells, so without
      # it this door would hash the copy's mark. Once per kind, before the instance is taken.
      mark =
        if kindValue ? __kindSelf && !(stampOk kindValue) then
          stampRefusal "gen-schema: identityHashForKind" kindValue
        else
          kindValue.__mint.minted;
      # No base args: this path takes only a kind value and an instance, so it has none to pass and
      # nowhere to accept them. A kind whose modules need an argument is therefore still refused
      # HERE, unchanged by the thread above — giving this path a channel cascades to its own callers
      # and is a separate decision.
      keys = identityKeysForKind { } kindValue;
    in
    instance:
    if prelude.all (k: instance ? ${k}) keys then
      identity.hashIdentity kindValue.kind ([ "_identity" ] ++ keys) (
        k: if k == "_identity" then mark else instance.${k}
      )
    else
      null;

  # The first operand is the kind DECLARATION (a kind value carrying `__mint.minted`). A name is a
  # reference, and this door has no registry to resolve one in, so a string is refused by name, as
  # is an attrset with no mark.
  #
  # `identityKeys` is the CLOSED key set, derived once at the kind boundary by `mkInstanceType` and
  # handed in as data. This module reflects nothing: the instance's merged `options` is the in-flight
  # output this construction exists to stop reading, and it is not an argument here any more.
  mkIdentityModule =
    kindValue0: identityKeys:
    let
      # One descriptor per `mkIdentityModule` application, so per instance TYPE, shared by every
      # instance of it.
      identityOption = merge.mkOption {
        default = { };
        description = "Identity configuration.";
        type = merge.types.lazyAttrsOf (merge.types.listOf merge.types.str);
        apply =
          v:
          let
            # A copied definition brings its old registry and place. Drop both unread.
            extra = builtins.attrNames (
              builtins.removeAttrs v [
                "keys"
                "__among"
                "__place"
              ]
            );
          in
          if extra != [ ] then
            throw "gen-schema: `_identity' declares only `keys'; it does not declare ${
              prelude.concatStringsSep ", " (map (k: "`${k}'") extra)
            }"
          else
            { keys = prelude.unique (v.keys or [ ]); };
      };
      kindValue = kindOperand "mkIdentityModule" kindValue0;
      kind = kindValue.kind;
      # THE IDENTITY DOOR HOLDS THE WHOLE STAMP. `mkInstanceType`'s import reads the
      # content cells only (`stampImportOk`), so a `//` copy replacing a kind's identity cells alone is
      # refused where an answer is an identity, here and at `identityHashForKind`, by the stamp every
      # mark-reading door holds (`kindSubject`). Once per TYPE, like the descriptor above.
      mark =
        if kindValue ? __kindSelf && !(stampOk kindValue) then
          stampRefusal "gen-schema: id_hash" kindValue
        else
          kindValue.__mint.minted;
    in
    # The operand is judged when the module is APPLIED, not when `id_hash` is forced: a door that
    # refused only on the stamp would admit a name through every fixture that never reads it. On
    # the `mkInstanceType` path this forces nothing new — its own admission guard forces the kind
    # value at the same point, and it binds this module once per TYPE. A DIRECT caller that hands
    # over a kind read from the tree being declared (`imports = [ (mkIdentityModule
    # config.schema.host …) ]`) now forces that read while the module's declarations are folded,
    # which gen-merge refuses by name under ADR-0033; the lazy door had hidden that read.
    builtins.seq kindValue (
      { config, options, ... }:
      {
        # `_identity` is a closed record held as one `lazyAttrsOf (listOf str)` leaf, not a
        # submodule. A submodule evaluates a nested module per instance, with its own declaration
        # guard and knot, to hold one list. The option's `apply` closes the record to `keys` by
        # name and dedups it. The constructor is `lazyAttrsOf` because `attrsOf` drops a key whose
        # definitions are all `mkIf false` before `apply` sees it, so a misspelt key would vanish
        # silently. A module-shaped definition (a function or a path) is outside the leaf's
        # domain, and gen-merge refuses it by name. Reads stay `config._identity.keys`.
        options._identity = identityOption // {
          apply =
            v:
            if v == { } then
              {
                keys = [ ];
                __place = options._identity.loc;
              }
            else
              identityOption.apply v // { __place = options._identity.loc; };
        };

        options.id_hash = merge.mkOption {
          readOnly = true;
          internal = true;
          type = merge.types.str;
          default =
            let
              explicitKeys = config._identity.keys;
              # Explicit keys are user intent, and they are validated AGAINST THE CLOSED SET — the same
              # boundary the reflection now respects, so the two cannot disagree about what a key is.
              # This is a behaviour change and it is the intended one: `_identity.keys` naming an option
              # contributed on the instance side used to succeed.
              #
              # THE MESSAGE NAMES MEMBERSHIP, NOT A CAUSE, because the closed set excludes for three
              # different reasons and the module holds only the set. A name can be outside it because
              # nothing declares it, because what declares it is not primitive, or because it is
              # declared primitive and excluded (`identity = false`, or contributed on the instance
              # side). The predecessor said "is not declared on kind", which is FALSE on the
              # second and third — a kind declaring `tags : listOf str` was told `tags` is undeclared.
              # Membership is true on all three, and the set is printed so the reader sees which.
              validatedExplicitKeys = map (
                k:
                if prelude.elem k identityKeys then
                  k
                else
                  throw "_identity.keys: '${k}' is not an identity key of kind '${kind}' (identity keys: ${prelude.concatStringsSep ", " identityKeys})"
              ) (prelude.sort (a: b: a < b) explicitKeys);
              keys = if explicitKeys != [ ] then validatedExplicitKeys else identityKeys;
            in
            # ADR-0034: a value or a NAMED refusal, never an abort. The accessor is partial — a key in
            # the set that the instance carries no value for used to reach `config.${k}` and die on a
            # raw missing-attribute error naming a line in this file. `name` is the reachable case and
            # the guard is not written for it alone: `name` is RESERVED rather than declared, injected
            # at instance eval by `mkInstanceType` unless its `nameOption = "caller"` leaves the
            # declaration to the caller, so an instance built that way and a caller reaching
            # `mkIdentityModule` directly are the parties that can hand over an instance without it.
            # Guarding the accessor rather than that one key costs the same and is total over the
            # whole set. The reserved clause states a fact about `name`, so it is printed for `name`
            # only. The guard fires on ABSENCE, never on a value: a declared `null` mints `z`.
            identity.hashIdentity kind ([ "_identity" ] ++ keys) (
              k:
              if k == "_identity" then
                mark
              else if config ? ${k} then
                config.${k}
              else
                throw "gen-schema: mkIdentityModule: kind '${kind}' identifies instances by '${k}', which this instance does not declare (identity keys: ${prelude.concatStringsSep ", " keys})${
                  if k == "name" then
                    "; 'name' is reserved and is declared by mkInstanceType unless the instance type is built with nameOption = \"caller\", when the caller's modules declare `options.name'"
                  else
                    ""
                }"
            );
        };
      }
    );
}
