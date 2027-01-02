# Instance type and registry constructors.
#
# Instances add the infrastructure that bare schema kinds don't have:
# strict validation, identity hashing, and the `name` option (unless
# `nameOption = "caller"`). This means kind-level composition (imports between kinds) is pure schema merging,
# while instance-level evaluation gets strict + id_hash injected once.
#
# The validate → derive → apply pipeline runs in `apply` on the option,
# after module system evaluation. Validators and derive hooks are optional.
{
  prelude,
  merge,
  isSchemaKind,
  stampOk,
  stampRefusal,
  mkStrictModule,
  mkIdentityModule,
  identityKeysForKind,
  validate,
  dedupByHash,
  bindRefType,
  bindRefTypeRefusing,
  unwalkedContainer,
  memberKey,
  refinedLib,
}:
let
  # WHO DECLARES AN INSTANCE'S `name` OPTION, an explicit ownership choice on both doors.
  # "schema" (the default) keeps the declaration below: `name`, a string defaulting to the attribute key.
  # "caller" makes Schema declare nothing, so the caller's own `options.name` (nixpkgs' idiom, `default =
  # name`) is the only declaration and its type, default, readOnly and apply are the caller's. The `name`
  # module argument is supplied in both. A closed set of strings refused by name at the options step,
  # before the kind is supplied (gen-scope `resolve`'s `mode` is the precedent). The set is spelled at
  # each door and each read rather than bound once: a file-level binding is a thunk on every load, a
  # door's helper argument is a thunk on every call, and a `let` in the core is a thunk on every type.

  # OPTIONS FIRST, then the kind: `mkInstanceType { extraModules?;
  # strict?; specialArgs?; nameOption?; } kind`. The options are one closed set, a `prelude.door`
  # refused by name and catchably at `mkInstanceType opts`'s own WHNF; the kind value is the subject, last. The core
  # below keeps its native defaulted formals (`strict` defaults from the kind), now reached only
  # through the checked door or from this file.
  mkInstanceType =
    prelude.door
      {
        name = "gen-schema.mkInstanceType";
        optional = [
          "extraModules"
          "strict"
          "specialArgs"
          "nameOption"
        ];
      }
      (
        o:
        if !(o ? nameOption) || o.nameOption == "schema" || o.nameOption == "caller" then
          kindValue: mkInstanceTypeCore kindValue o
        else
          throw "gen-schema.mkInstanceType: unknown nameOption ${builtins.toJSON o.nameOption} (one of [\"schema\",\"caller\"])"
      );
  mkInstanceTypeCore =
    kindValue:
    {
      extraModules ? [ ],
      strict ? kindValue.strict,
      # BASE MODULE ARGS for the instance fixpoint, handed to gen-merge's type-level inlet below.
      # A module that forces an argument at its OWN WHNF — `{ lib, ... }: { options.x = mkOption {
      # default = lib.foo; }; }` — cannot be served from `_module.args`: reading that forces the
      # config fixpoint the module is part of, and the result is an UNCATCHABLE infinite recursion
      # naming neither the module nor the argument. A base arg is the admissible channel, and
      # ADR-0033 rules the declaration-plane `_module.args` read inadmissible precisely so this one
      # is used instead. Empty by default: a kind whose modules declare no extra formal is
      # unaffected, because a function module binds only the formals it declares.
      specialArgs ? { },
      # "schema" | "caller": who declares `options.name` (see the doors above). Checked at the doors.
      nameOption ? "schema",
      # The fields a registry settles after the instances are built (`mkRefBindingModules'). Not on a door: the
      # registry alone states it, and it is read off the modules in `extraModules', which the mint seals.
      settledLater ? { },
    }:
    let
      _ =
        assert
          isSchemaKind kindValue
          || throw "gen-schema: mkInstanceType: expected a kind value carrying a mint-backed mark (`__mint.minted`); got an attrset with no mark";
        null;
      kind = kindValue.kind;

      # ★ THE KIND BOUNDARY. The identity-key set closes HERE, one stratum above the instance
      # fixpoint, and is carried into that fixpoint as data. Everything below this line — the strict
      # or freeform module, the identity module, `extraModules`, and every module a ref binding or a
      # refinement adds — is seen AFTER the set is a value, so none of them can enter it. Lazy on
      # purpose: forcing it here would force `kindValue` at option-DECLARATION time, which is the
      # recursion `mkInstanceRegistry`'s deferred guard exists to avoid on the self-referential
      # `mkInstanceRegistry { } config.schema.host` idiom. It is forced at config-demand time, by
      # `id_hash` or by a read of `_identityKeys`, which is late enough.
      #
      # ★ IT TAKES THE SAME `specialArgs` THE INLET BELOW DOES, and that is not a duplicate of the
      # thread. The inlet serves the INSTANCE fixpoint; this is a SECOND application of the kind's
      # modules, one stratum up, and a module forcing its argument to produce its own WHNF refuses
      # under ADR-0033 here while evaluating perfectly through the inlet. That is why an instance
      # could read every declared option and still not be stampable.
      identityKeys = identityKeysForKind { inherit specialArgs; } kindValue;
      # The closed key set, published beside `id_hash` as a readable datum and shared per type.
      #
      # WHY A DATUM AND NOT A CHECK. Two COLD evaluations a week apart is the one region of this
      # class the substrate cannot close: nothing here holds the earlier evaluation, and no party
      # can compare against what it does not have. Inventing a comparison that cannot see the
      # second evaluation would be worse than the gap, so what is offered instead is the set
      # itself — a caller pins it, diffs it across runs, or hashes it into its own acceptance
      # corpus, and the caller is then the party that holds both. That is the whole of what is
      # available, and a caller whose pinned set goes stale hears NOTHING from this library.
      _identityKeys = merge.mkOption {
        readOnly = true;
        internal = true;
        type = merge.types.listOf merge.types.str;
        default = identityKeys;
        description = "The closed identity-key set this kind's instances are minted over.";
      };
      # Once per TYPE, not once per instance: the operand check and the module value are shared.
      identityModule =
        if settledLater == { } then
          mkIdentityModule kindValue identityKeys
        else
          carrying settledLater (mkIdentityModule kindValue identityKeys);
      # THE COMPLETION STAMP, read where the kind's module is imported: the import
      # is the kind's `__functor`, the original module, so a `//` copy of the kind would otherwise
      # build instances of the original and drop the caller's change. Lazy and once per TYPE, forced
      # at the first instance's import, at config-demand time; never at the guard above, which runs
      # at option-DECLARATION time and must not force the kind's slots. `stampOk` here is the CONTENT stamp
      # (`stampImportOk`): no identity cell (`__mint`, `__sealed`, `__kindAncestors`) is read, so none is demanded.
      importedKind =
        if kindValue ? __kindSelf && !(stampOk kindValue) then
          stampRefusal "gen-schema: mkInstanceType" kindValue
        else
          kindValue;
      # THE INSTANCE TYPE IS MINTED OVER WHAT ITS MODULE SET IS BUILT FROM (ADR-0034):
      # the kind (a member, by its mark, its sealed subjects propagating), `strict` inert, `extraModules`
      # sealed per component; `specialArgs` and the refused keys enter through gen-merge's own args. Never
      # over the module list this file constructs from them, which is one sealed function gen-schema wrote
      # and so minted every instance type, of any kind, one type. The statement is TOTAL over the module
      # function below: it reads nothing else but library code, and an input added there is owed here.
      # Two reads in it are not inputs of their own: `refused` is a library constant, and the guard's
      # `args.specialArgs` read is the type's own `specialArgs`, which enters the mint
      # through gen-merge's `specialArgs` arg and only refuses, never changing a value.
      # A `//` copy of the kind failing the completion stamp enters as a record with no mark, so it never
      # claims the original's identity; its import is refused below as before.
      stated = {
        ctor = "gen-schema.instance";
        members.kind =
          if kindValue ? __kindSelf && !(stampOk kindValue) then { staleKind = kindValue; } else kindValue;
        args =
          tags:
          {
            inherit (tags) kind;
            inherit strict;
            # gen-algebra `sealedMarker`, spelled here: a threaded binding is a thunk on every load
            extraModules = if extraModules == [ ] then [ ] else { sealed = true; };
          }
          # Only in caller mode, so an unchanged caller's type mint is the one it had, and "schema" written
          # out mints the same type as the option omitted.
          // (if nameOption == "caller" then { nameOption = "caller"; } else { });
        sealed =
          if extraModules == [ ] then
            [ ]
          else
            [
              {
                path = [ "extraModules" ];
                value = extraModules;
              }
            ];
      };
    in
    # ★ THE INLET IS ON THE TYPE, NOT THE CONSTRUCTOR, and it is applied UNCONDITIONALLY rather than
    # behind an `if specialArgs == { }` — one path, so every instance gen-schema builds goes through
    # the same construction and the empty case is not a second, untested one.
    #
    # ★ THE INSTANCE REFUSES A CALLER'S `config` AND `options`. Its own modules read
    # `config` to bind the kind argument and the identity, and gen-merge serves a caller's base module
    # args as nixpkgs serves them, so the type states the two keys and gen-merge refuses each by name
    # on presence wherever a caller's args join it: this `withArgs`, a returned type's `withArgs`, a
    # derivation's, and a redeclaration's union. The door below refuses `config` first, in this
    # library's own words.
    let
      tailImports = [
        (
          if strict then
            mkStrictModule kind
          # gen-merge reads `_module` only from `config`, so the non-strict freeform
          # must live under `config` (a top-level `_module` is dropped).
          else
            { config._module.freeformType = merge.types.attrsOf merge.types.anything; }
        )
        identityModule
      ]
      ++ extraModules;
      refused = [
        "config"
        "options"
      ];
    in
    if specialArgs ? config then
      throw "gen-schema: mkInstanceType: `specialArgs' cannot supply `config' to kind '${kind}': the instance's own module reads its `config' to bind the kind argument `${kind}' and its identity, so a caller's value would replace the instance's own"
    else
      (merge.refusingSubmodule stated refused (
        # The stated set, enforced where it protects: the instance's own evaluation, whichever engine runs it
        # and whichever join reached it, including a redeclaration beside a nixpkgs `submoduleWith', whose join
        # is nixpkgs' record and carries no set. The test spells the two keys rather than
        # closing over `refused`, so an instance allocates nothing for it (perf-bench `schemaHosts`); the
        # list is read only on the refusal's path.
        { name, config, ... }@args:
        {
          imports =
            assert
              !(args.specialArgs ? config || args.specialArgs ? options)
              || throw "gen-schema: an instance of kind '${kind}' is evaluated with a caller's ${
                builtins.concatStringsSep ", " (
                  map (k: "`${k}'") (builtins.filter (k: args.specialArgs ? ${k}) refused)
                )
              }: the instance type states `config' and `options' as arguments its own evaluation supplies (`refusingSubmodule'), so a caller's value would replace the instance's own";
            [
              (builtins.seq _ importedKind)
            ]
            ++ tailImports;
          config._module.args.${kind} = config;
          # `name` stays an identity key in both modes (the key set closes at the kind boundary above); in
          # caller mode an instance whose modules declare no `name` is refused by name at `id_hash`.
          options = {
            inherit _identityKeys;
            # A `null` attribute name binds nothing, so caller mode omits the declaration while the default
            # path keeps ONE two-attribute set per instance: a `//` here would allocate two more sets on
            # every instance.
            ${if nameOption == "caller" then null else "name"} = merge.mkOption {
              type = merge.types.str;
              default = name;
            };
          };
        }
      )).withArgs
        specialArgs;

  # The identity module, whose `_identity' also answers the evaluated options of the fields in `later'. The
  # registry's own step folds their definitions, saved references included, over its raw members, and takes the
  # answer off again.
  carrying =
    later: identityModule:
    { config, options, ... }@args:
    let
      m = identityModule args;
      inherit (m.options) _identity;
    in
    m
    // {
      options = m.options // {
        _identity = _identity // {
          apply =
            v:
            _identity.apply v
            // {
              settled = {
                __toString = saved.unprinted;
                __functor = _: _: builtins.mapAttrs (field: _: options.${field}) later;
              };
            };
        };
      };
    };

  # Type-tree predicates for coercion chain dispatch.
  isRefLeaf = t: (t.refKind or null) != null;
  elemTypeOf = t: (t.nestedTypes or { }).elemType or null;
  isNullOr = t: (t.name or "") == "nullOr";
  isSetOf = t: t.isSetOf or false;
  isAttrsOf =
    t:
    builtins.elem (t.name or "") [
      "attrsOf"
      "lazyAttrsOf"
    ];
  isListOf = t: (t.name or "") == "listOf";

  # What a saved reference is and how it becomes its member (`saved-reference.nix').
  saved = import ./saved-reference.nix {
    inherit
      prelude
      merge
      isRefLeaf
      elemTypeOf
      isNullOr
      isAttrsOf
      ;
  };

  # Build a coercion function matching the nesting structure of a ref type.
  # Walks the type tree at binding time so the runtime dispatch is exact.
  # Supports optional custom coerce hooks for domain-specific resolution.
  mkCoerceChain =
    settled: field: kind: registry: customCoerce: key: type:
    let
      resolve = memberKey registry "gen-schema: ref field '${field}' on kind '${kind}'";

      defaultCoerce =
        v:
        if builtins.isString v then
          if registry ? ${v} then
            registry.${v}
          else
            throw "gen-schema: ref field '${field}' on kind '${kind}': reference '${v}' not found in instance registry (available: ${builtins.concatStringsSep ", " (builtins.attrNames registry)})"
        # a hook gets a saved reference as it is written, and may ignore it
        else if customCoerce == null && v ? __reference && !(v ? id_hash) then
          registry.${key v}
        else if customCoerce == null && saved.isMarked v then
          saved.unmarked v
        else
          registry.${resolve v};

      # Scalar leaf: custom coerce receives the default result (lazy) and raw value.
      # Throws if custom coerce returns a list in scalar context.
      mkLeafCoerce =
        v:
        if customCoerce == null then
          defaultCoerce v
        else if settled && builtins.isAttrs v then
          if v ? __reference && !(v ? id_hash) then bareRecord else v
        else
          let
            result = customCoerce (defaultCoerce v) v;
          in
          if builtins.isList result then
            throw "gen-schema: ref field '${field}' on kind '${kind}': custom coerce returned a list in scalar context (use listOf declarationOf for 1-to-many expansion)"
          else
            result;

      # List-element leaf: custom coerce receives [ defaultResult ] and raw value.
      # Returns a list (1→many expansion supported).
      mkListCoerce =
        v:
        if customCoerce == null then
          [ (defaultCoerce v) ]
        else if settled && builtins.isAttrs v then
          [ (if v ? __reference && !(v ? id_hash) then bareRecord else v) ]
        else
          let
            result = customCoerce [ (defaultCoerce v) ] v;
          in
          if builtins.isList result then
            result
          else
            throw "gen-schema: ref field '${field}' on kind '${kind}': custom coerce must return a list in listOf/setOf context";

      # What `derive' returned for a hooked field is not given to the hook, so a saved reference would stay a record.
      bareRecord = throw "gen-schema: ref field '${field}' on kind '${kind}': a saved reference, and the kind declares this field `coerce = true', so it holds what its hook answers. Return the member itself.";

      badShape =
        want: v:
        throw "gen-schema: ref field '${field}' on kind '${kind}': expected ${want}, got ${builtins.typeOf v}";

      go =
        t:
        if isRefLeaf t then
          mkLeafCoerce
        else
          let
            et = elemTypeOf t;
          in
          if et == null then
            mkLeafCoerce
          else
            let
              inner = go et;
            in
            if isNullOr t then
              v: if v == null then null else inner v
            else if isSetOf t then
              let
                listInner = goList et;
              in
              v:
              if settled && !builtins.isList v then
                badShape "a list" v
              else
                dedupByHash (builtins.concatMap listInner v)
            else if isAttrsOf t then
              # attrsOf: each value is a scalar position of its own, so it takes `go`, not the 1→many `goList`
              v:
              if settled && !builtins.isAttrs v then
                badShape "an attribute set" v
              else
                builtins.mapAttrs (_: inner) v
            else if isListOf t then
              # listOf: use concatMap with list-producing coerce for 1→many expansion
              let
                listInner = goList et;
              in
              v: if settled && !builtins.isList v then badShape "a list" v else builtins.concatMap listInner v
            else
              unwalkedContainer field kind t;

      # List-context walker: produces a list per element for concatMap.
      goList =
        t:
        if isRefLeaf t then
          mkListCoerce
        else
          let
            et = elemTypeOf t;
          in
          if et == null then
            v: [ (mkLeafCoerce v) ]
          else
            let
              inner = go et;
            in
            if isNullOr t then
              v: [ (if v == null then null else inner v) ]
            else if isSetOf t then
              let
                listInner = goList et;
              in
              v: [
                (
                  if settled && !builtins.isList v then
                    badShape "a list" v
                  else
                    dedupByHash (builtins.concatMap listInner v)
                )
              ]
            else if isAttrsOf t then
              v: [
                (
                  if settled && !builtins.isAttrs v then
                    badShape "an attribute set" v
                  else
                    builtins.mapAttrs (_: inner) v
                )
              ]
            else if isListOf t then
              v: [
                (if settled && !builtins.isList v then badShape "a list" v else builtins.concatMap (goList et) v)
              ]
            else
              unwalkedContainer field kind t;
    in
    go type;

  # Build extra modules that override deferred ref fields with resolved types.
  # Returns { modules; deferredCoerce; } — immediate modules get the apply-time
  # coerce chain, deferred bindings (`ownRefs`) skip option-level apply and
  # run their coerce in applyPipeline instead. This avoids infinite recursion when
  # a registry's ref field points back to itself with a custom coerce hook.
  mkRefBindingModules =
    kind: refs: refFields: kindOptions: declared:
    let
      # Validate: every deferred ref field must have a binding.
      # N.B. Missing-binding check is duplicated in applyPipeline.refValidation
      # for the refs == {} case — keep error messages in sync.
      missingBindings = prelude.filterAttrs (field: _: !(refs ? ${field})) refFields;
      extraBindings = prelude.filterAttrs (field: _: !(refFields ? ${field})) refs;

      # each field's bound type, and whether the kind's asks nothing (`saved.settled')
      boundTypes = builtins.mapAttrs (field: _: bindRefType field kind refFields.${field}.type) refs;
      bareTypes = builtins.mapAttrs (_: saved.bare) boundTypes;
      # Whether another declaration of a deferred field states an `apply'. Two are refused, so the binding then states
      # none: the field is served as if nothing could be saved, and a saved reference in it is refused.
      appliedElsewhere = builtins.mapAttrs (field: _: declared.${field} or { } ? apply) refs;
      plainOf = field: saved.asksNothing refFields.${field}.type boundTypes.${field};

      _ =
        if missingBindings != { } then
          let
            missing = builtins.head (prelude.attrNames missingBindings);
            targetKind = missingBindings.${missing}.refKind;
          in
          throw "gen-schema: mkInstanceRegistry: kind '${kind}' has ref field '${missing}' targeting kind '${targetKind}' but no refs.${missing} binding was provided"
        else if extraBindings != { } then
          let
            extra = builtins.head (prelude.attrNames extraBindings);
          in
          throw "gen-schema: mkInstanceRegistry: ${
            if (refs.${extra}.deferred or null) == ownMark then "ownRefs" else "refs"
          }.${extra} does not match any ref field on kind '${kind}'"
        else
          # A hook answers only for a field whose kind says so: the kind's codec knows no registry.
          builtins.all (
            field:
            !(builtins.isAttrs refs.${field} && refs.${field} ? coerce)
            || kindOptions.${field}.coerce or false
            || refs.${field}.coerce == null
            || throw "gen-schema: mkInstanceRegistry: refs.${field} has a `coerce' hook, and kind '${kind}' does not declare it. Write `// { coerce = true; }' on the option '${field}' of the kind: its references are then what the hook answers, and a codec does not save them by itself."
          ) (builtins.attrNames refs);

      bindings = builtins.seq _ (
        prelude.mapAttrs (
          field: binding:
          let
            isDeferred =
              builtins.isAttrs binding
              && binding ? deferred
              && (
                binding.deferred == ownMark
                ||
                  binding.deferred == true
                  && throw "gen-schema: mkInstanceRegistry: refs.${field} is bound with `deferred = true', which is not a binding. If the field refers to this registry itself: ownRefs.${field} = { } (with its `coerce', if it has one). If it refers to another registry: refs.${field} = <registry>, or { instances = <registry>; coerce = default: value: …; }"
              );
            norm =
              if builtins.isAttrs binding && binding ? coerce then
                {
                  registry = if isDeferred then null else binding.instances;
                  customCoerce = binding.coerce;
                }
              else
                {
                  registry = if isDeferred then null else binding;
                  customCoerce = null;
                };
            fieldInfo = refFields.${field};
          in
          if isDeferred then
            assert
              fieldInfo.refKind == kind
              || throw "gen-schema: ref field '${field}' on kind '${kind}' refers to kind '${fieldInfo.refKind}': ownRefs.${field} resolves in the registry itself; bind the other registry directly: refs.${field} = <registry>";
            # The raw materials, NOT a pre-built coerceChain: the chain is built inside applyPipeline over the raw
            # instances, which a custom coerce hook receives as its first argument. Inside an instance the field is read
            # over the finished registry, which its collection hands it (`ownRegistry`).
            {
              inherit isDeferred;
              rawCustomCoerce = norm.customCoerce;
              type = fieldInfo.type;
              plain = plainOf field;
              bare = bareTypes.${field};
              applied = appliedElsewhere.${field};
              inside = norm.customCoerce == null && !appliedElsewhere.${field};
            }
          else
            let
              key = saved.keyIn field kind norm.registry fieldInfo.type;
            in
            {
              inherit isDeferred;
              coerceChain = mkCoerceChain false field kind norm.registry norm.customCoerce key fieldInfo.type;
              settle =
                if norm.customCoerce == null then
                  saved.settled (v: saved.marked norm.registry.${key v}) bareTypes.${field} (plainOf field)
                else
                  _: raw: raw;
            }
        ) refs
      );

      immediateBindings = prelude.filterAttrs (_: b: !b.isDeferred) bindings;
      deferredBindings = prelude.filterAttrs (_: b: b.isDeferred) bindings;

      # Re-declare the ref field with its bound type and the coerce `apply` only: the kind's
      # declaration keeps its `default` and `description`, and the engine merges the two
      # declarations field by field, refusing a field both state (nixpkgs' `bothHave`).
      immediateModules = prelude.mapAttrsToList (
        field: b:
        { options, ... }:
        {
          options.${field} = merge.mkOption {
            type = boundTypes.${field};
            apply = raw: b.coerceChain (b.settle options.${field} raw);
          };
        }
      ) immediateBindings;
      # A deferred binding coerces in applyPipeline, over the raw members. Its module binds the type, and gives the
      # instance's own modules the member of the bound registry in the place of a saved reference.
      deferredModules = prelude.mapAttrsToList (
        field: b:
        { options, registryInside, ... }:
        {
          options.${field} = merge.mkOption {
            type =
              if b.applied && b.rawCustomCoerce == null then
                bindRefTypeRefusing
                  "gen-schema: ref field '${field}' on kind '${kind}': a saved reference, and another declaration of this deferred field states an `apply', which would be given the record. Move that `apply' to an option that reads this one, or write the member's key."
                  field
                  kind
                  refFields.${field}.type
              else
                boundTypes.${field};
            ${if b.inside then "apply" else null} = registryInside.${field} options.${field};
          };
        }
      ) deferredBindings;
      settledLater = prelude.filterAttrs (_: b: b.rawCustomCoerce == null && !b.applied) deferredBindings;
    in
    {
      modules = immediateModules ++ deferredModules;
      deferredCoerce = deferredBindings;
      inherit settledLater;
    };

  # OPTIONS FIRST, then the kind: `mkInstanceRegistry { … } kind`,
  # the self-referential idiom reading `mkInstanceRegistry { } config.schema.host`. The options are one
  # closed set, a `prelude.door` refused by name and catchably at `mkInstanceRegistry opts`'s own WHNF,
  # which never reads the kind, so the deferred guard below keeps its timing.
  #
  # The kind-first call `mkInstanceRegistry kindValue { … }` is refused by name at this door, as an
  # unknown `__functor` option, whether the kind comes through the module's own `config` or from a
  # closed evaluation. Through a `let` knot over the SAME evaluation, `eval.config.schema.host`, it aborts
  # uncatchably. Argued impossibility (ADR-0013 form): the option record's WHNF is in
  # the declaration spine `eval.config` waits on, and telling a kind from an options set needs a read
  # of an operand at that WHNF, so the knot on whichever operand is read is the cycle. Reading the
  # first operand (this door) puts the abort on the kind-first order. Reading the second puts it on the
  # options-first order and refuses the supported module-`config` spelling above. Reading neither
  # admits a misspelt option silently on a registry nothing reads. What would have to change: an
  # operand on no knot in either order, which no attrset-valued kind operand can be. Pinned by
  # `pre-l4-registry-call` in `ci/tests-error.nix`.
  mkInstanceRegistry =
    prelude.door
      {
        name = "gen-schema.mkInstanceRegistry";
        optional = [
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
        ];
      }
      (
        o:
        if !(o ? nameOption) || o.nameOption == "schema" || o.nameOption == "caller" then
          kindValue: if o ? ownRefs then ownRegistry kindValue o else mkInstanceRegistryCore kindValue o
        else
          throw "gen-schema.mkInstanceRegistry: unknown nameOption ${builtins.toJSON o.nameOption} (one of [\"schema\",\"caller\"])"
      );
  # A REGISTRY THAT REFERS TO ITSELF, `ownRefs.<field> = { coerce?; }`. Its type is a collection whose instances read
  # it (gen-merge `collectionOf`): a saved reference inside one is its member as the registry hands it out. Stated apart
  # from `refs`, whose values may be other registries: whether a registry is such a collection is asked while registries
  # that bind each other are still being declared, so it must be told without reading a binding. It is the registry
  # without it and the collection laid over that one, so no other registry pays for it.
  ownRegistry =
    kindValue: o:
    let
      refs = o.refs or { };
      bound =
        if !(builtins.isAttrs o.ownRefs) then
          throw "gen-schema: mkInstanceRegistry: `ownRefs' is of type `${builtins.typeOf o.ownRefs}', not a set of the fields that refer to this registry itself: ownRefs.<field> = { }"
        else
          builtins.mapAttrs (
            field: b:
            if refs ? ${field} then
              throw "gen-schema: mkInstanceRegistry: '${field}' is bound in `refs' and in `ownRefs'; a field refers to this registry itself (`ownRefs') or to another (`refs')"
            else if !(builtins.isAttrs b) || builtins.removeAttrs b [ "coerce" ] != { } then
              throw "gen-schema: mkInstanceRegistry: ownRefs.${field} resolves in this registry itself and takes only a `coerce' hook: ownRefs.${field} = { }. Bind another registry directly: refs.${field} = <registry>"
            else if !(prelude.isFunction (b.coerce or (_: null)) || b.coerce == null) then
              throw "gen-schema: mkInstanceRegistry: ownRefs.${field}.coerce is a value of type `${builtins.typeOf b.coerce}', not a hook. Bind another registry directly: refs.${field} = <registry>"
            else
              b // { deferred = ownMark; }
          ) o.ownRefs;
      plain = mkInstanceRegistryCore kindValue (
        builtins.removeAttrs o [ "ownRefs" ] // { refs = refs // bound; }
      );
    in
    plain
    // {
      # no field stated is the registry without the inlet, its type and identity included
      type =
        if bound == { } then
          plain.type
        else
          merge.types.collectionOf {
            finish = plain.apply;
            args = own: {
              registryInside = builtins.mapAttrs (
                field: _:
                let
                  inherit (kindValue) kind;
                  inherit (kindValue.refs.${field}) type;
                  bare = bindRefType field kind type;
                  key = saved.keyIn field kind own.finished type;
                in
                saved.held (v: own.finished.${key v}) (saved.bare bare) (saved.asksNothing type bare)
              ) o.ownRefs;
            };
          } plain.type.nestedTypes.elemType;
      # finished by its type already; stated, so that a second declaration's `apply` is still refused
      apply = if bound == { } then plain.apply else finished: finished;
    };
  # what `ownRegistry` marks its bindings with, which no caller writes
  ownMark = {
    own = true;
  };
  mkInstanceRegistryCore =
    kindValue:
    let
      _guardMsg = "gen-schema: mkInstanceRegistry: expected a kind value carrying a mint-backed mark (`__mint.minted`); got an attrset with no mark";
      # Deferred guard — forced when `kind` is accessed, avoids infinite
      # recursion at option-declaration time when kindValue = eval.config.schema.host.
      # This alone is not enough (a registry with no validators/refs never
      # forces `kind` even once genuinely read) — applyPipeline below carries
      # the unconditional half, forced only at config-fixpoint demand time,
      # which is late enough to read kindValue safely.
      #
      # ★ THE DEFERRAL IS THE CONSTRAINT, NOT THE PREDICATE'S DEPTH, and `isSchemaKind` is written
      # so it costs the staging nothing: its four reads stop at the mark RECORD and never force
      # `minted`, so the preimage's `introspect.options` — a full `evalModuleTree` of the merged
      # kind module — is not run here.
      kind =
        assert isSchemaKind kindValue || throw _guardMsg;
        kindValue.kind;
    in
    {
      extraModules ? [ ],
      refs ? { },
      refinements ? { },
      strict ? kindValue.strict,
      description ? "${kind} instances",
      derive ? null,
      deriveEither ? null,
      # Forwarded VERBATIM to `mkInstanceType` below — the registry builds its element with that
      # constructor, so this is the same thread reaching the same inlet, not a second one. Stated
      # here because a registry is how a consumer declares instances in practice; without it the
      # channel would be published on a constructor most callers never name.
      specialArgs ? { },
      # Forwarded verbatim, like `specialArgs`: one construction serves both doors.
      nameOption ? "schema",
    }:
    assert
      (derive == null || deriveEither == null)
      || throw "gen-schema: mkInstanceRegistry: derive and deriveEither are mutually exclusive";
    let
      # Resolve refs from kindValue — no need to evaluate schema options,
      # the kind value carries pre-computed ref field metadata.
      refFields = if refs == { } then { } else kindValue.refs;
      refResult =
        if refs == { } then
          {
            modules = [ ];
            deferredCoerce = { };
            settledLater = { };
          }
        else
          mkRefBindingModules kind refs refFields kindValue.options (
            if extraModules == [ ] then
              kindValue.options
            else
              (mkInstanceTypeCore kindValue {
                inherit
                  extraModules
                  strict
                  specialArgs
                  nameOption
                  ;
              }).getSubOptions
                [ ]
          );
      allExtraModules = extraModules ++ refResult.modules;

      # every declaration of the instance type's options, for what `derive' returns: it is no definition
      instanceOptions =
        (mkInstanceTypeCore kindValue {
          extraModules = allExtraModules;
          inherit strict specialArgs nameOption;
          inherit (refResult) settledLater;
        }).getSubOptions
          [ ];

      onError =
        if deriveEither != null then
          deriveEither.onError or validate.defaultOnError
        else
          validate.defaultOnError;

      deriveFn =
        if derive != null then
          derive
        else if deriveEither != null then
          instances:
          let
            result = deriveEither.derive instances;
          in
          if result ? right then result.right else onError result.left
        else
          null;

      # The apply pipeline: validate → derive → overlay.
      applyPipeline =
        instances:
        # Unconditional half of the kind-value guard: `apply` runs only at
        # config-fixpoint demand time (safely after the options phase), so
        # asserting here — rather than relying on `kind` being referenced by
        # some conditional branch below — catches a bogus kindValue even for
        # a registry with no validators and no ref bindings, where nothing
        # else in this pipeline would ever force `kindValue.kind`.
        assert isSchemaKind kindValue || throw _guardMsg;
        let
          # Ref binding validation — check for missing bindings (refs == {} but
          # kind declares ref fields). Mirrors mkRefBindingModules error messages.
          refValidation =
            let
              allRefFields = kindValue.refs;
              missingBindings = prelude.filterAttrs (field: _: !(refs ? ${field})) allRefFields;
            in
            if missingBindings != { } then
              let
                missing = builtins.head (prelude.attrNames missingBindings);
                targetKind = missingBindings.${missing}.refKind;
              in
              throw "gen-schema: mkInstanceRegistry: kind '${kind}' has ref field '${missing}' targeting kind '${targetKind}' but no refs.${missing} binding was provided"
            else
              builtins.length refResult.modules; # forces builtins.seq inside mkRefBindingModules

          # Deferred coerce: rebuild coerce chains using raw instances as registry.
          # This breaks self-referential cycles: the coerce hook accesses `instances`
          # (the pre-apply value, already materialized) instead of `config.traits`
          # (the post-apply value, which would re-enter applyPipeline).
          # Runs BEFORE validators so validators see resolved instances, not raw strings.
          coerced =
            if refResult.deferredCoerce == { } then
              entries
            else
              let
                deferredFields = builtins.attrNames refResult.deferredCoerce;
              in
              prelude.mapAttrs (
                name: instance:
                let
                  options = (instances.${name}._identity.settled or (_: { })) null;
                in
                builtins.foldl' (
                  inst: field:
                  inst
                  // {
                    ${field} = chains.${field}.coerce (
                      if options ? ${field} then
                        chains.${field}.settle options.${field} (
                          chains.${field}.fold options.${field} instances.${name}.${field}
                        )
                      else
                        inst.${field} or null
                    );
                  }
                ) instance deferredFields
              ) entries;
          # One chain per FIELD: its inputs are the field and the raw registry, never the
          # instance, so building it per instance rebuilt the resolver's index n times.
          # The registry is the raw instances, NOT the captured binding.instances (which may
          # be config.X, causing cycles). A custom coerce is wrapped to take that registry
          # first: the consumer writes `coerce = registry: default: val: ...` and gen-schema
          # calls `wrappedCoerce default val`.
          chains = builtins.mapAttrs (
            field: binding:
            let
              key = saved.keyIn field kind entries binding.type;
              member = v: entries.${key v};
            in
            {
              fold = saved.fold binding.bare;
              coerce = mkCoerceChain false field kind entries (
                if binding.rawCustomCoerce != null then binding.rawCustomCoerce entries else null
              ) key binding.type;
              settle = saved.settled (v: saved.marked (member v)) binding.bare binding.plain;
              # the field as the registry's own members hold it, before the coercion
              held = saved.held member binding.bare binding.plain;
            }
          ) refResult.deferredCoerce;
          # The raw registry that a deferred binding resolves in: a saved reference in it is its member too. Every form of
          # a member is made from these, so each carries the same `__among' and one member equals itself in all of them.
          entries =
            if refResult.settledLater == { } then
              if answers then
                builtins.mapAttrs (
                  _: i:
                  i
                  // {
                    _identity = i._identity // {
                      __among = among;
                    };
                  }
                ) instances
              else
                instances
            else
              builtins.mapAttrs (
                _: i:
                i
                // builtins.mapAttrs (
                  field: option: chains.${field}.held option (chains.${field}.fold option i.${field})
                ) (i._identity.settled null)
                // {
                  _identity = builtins.removeAttrs i._identity [ "settled" ] // {
                    ${if answers then "__among" else null} = among;
                  };
                }
              ) instances;

          # Refinement pass. A refined TYPE enforces its own refinements whenever its value is demanded
          # (`lib/refined.nix`, `verify`), so this pass checks only the refinements no type carries (the
          # `refinements` argument, or a kind refinement on a field whose type is not refined), and
          # decides WHEN a field is demanded. A field whose every top-level refinement is `lazy`, its
          # type's and the pass's alike, is left unforced and checked at access (§ Chitil 2012), and so
          # is a field carrying a module set (`accessCheckedFields`, below). On any other field one strict
          # refinement makes construction demand it, and its whole conjunction is decided then: on a flat
          # value a demanded field has nothing left to defer (Chitil §7.3).
          typeRefinements = prelude.filterAttrs (_: rs: rs != [ ]) (
            prelude.mapAttrs (
              _: o: if (o._type or null) == "option" && o ? type then refinedLib.getRefinements o.type else [ ]
            ) (kindValue.options or { })
          );
          passRefinements =
            if refinements != { } then
              refinements
            else
              prelude.filterAttrs (f: _: !(typeRefinements ? ${f})) (kindValue.refinements or { });
          refinedFields = builtins.attrNames (typeRefinements // passRefinements);

          # A field carrying a module set at any carried depth is checked at access, whatever its
          # refinements: its value is a module tree whose declarations may read the registry in flight,
          # so demanding it at construction can recurse uncatchably. What a type carries is read through
          # gen-merge's `importedCarried`, which forces no module set, to gen-merge's own walk bound, and
          # `true` at exhaustion: a wrong deferral moves a refusal to the field's read, a wrong demand is
          # an uncatchable abort. A self-referential type (nixpkgs' `types.json` shape) never ends, so it
          # exhausts the bound and is deferred: no type walk tells a cyclic type from a deep one. A field
          # declared as an option group (any attrset not an option record, as gen-merge's declaration
          # walk reads it) carries a module set when an option beneath it does; the group is the kind's
          # own finite declaration, which the module system walks too. Computed once per field, never
          # per instance.
          declCarriesModuleSet =
            o:
            if (o._type or null) == "option" then
              o ? type && refinedLib.carriesModuleSet o.type
            else
              builtins.isAttrs o && builtins.any declCarriesModuleSet (builtins.attrValues o);
          accessCheckedFields = prelude.genAttrs refinedFields (
            f:
            declCarriesModuleSet ((kindValue.options or { }).${f} or null)
            || builtins.all (r: r.lazy or false) (
              (typeRefinements.${f} or [ ]) ++ (passRefinements.${f} or [ ])
            )
          );

          checkFields =
            instanceName: instance:
            builtins.foldl' (
              inst: fieldName:
              let
                refs' = passRefinements.${fieldName} or [ ];
                at = "${kind}:${instanceName}.${fieldName}";
                deferred = accessCheckedFields.${fieldName};
                value = inst.${fieldName} or null;
                failing = builtins.filter (r: !(r.check value)) refs';
              in
              if deferred && inst ? ${fieldName} then
                inst
                // {
                  ${fieldName} = builtins.foldl' (
                    v: r:
                    if v == null then
                      v
                    else
                      builtins.addErrorContext "gen-schema: lazy contract at ${at}: \"${r.message}\"" (
                        if r.check v then v else throw "gen-schema: lazy contract violated at ${at}: ${r.message}"
                      )
                  ) inst.${fieldName} refs';
                }
              else if value == null || failing == [ ] then
                inst
              else
                throw "gen-schema: refinement failed at ${at}\n  check: \"${(builtins.head failing).message}\"\n  value: ${builtins.toJSON value}"
            ) instance refinedFields;
          refinementChecked = if refinedFields == [ ] then coerced else prelude.mapAttrs checkFields coerced;

          # Validators run on refinement-checked instances — deferred ref fields are resolved,
          # so validators can inspect .name, .id_hash etc. on referenced instances.
          vResult =
            if kindValue.validators or [ ] == [ ] then
              null
            else
              let
                r = validate.validateInstances kindValue refinementChecked;
              in
              if r ? right then null else r.left;

          recovery = onError vResult;
          validated =
            if vResult == null then
              refinementChecked
            else
              prelude.mapAttrs (
                name: instance: instance // saved.ownAmong instance (recovery.${name} or { })
              ) refinementChecked;

          derived = if deriveFn == null then { } else deriveFn validated;

          result =
            if derived == { } then
              validated
            else
              import ./derived.nix {
                inherit
                  prelude
                  merge
                  refinedLib
                  kind
                  derived
                  validated
                  checkFields
                  kindValue
                  vResult
                  recovery
                  onError
                  ;
                inherit (validate) validateInstances;
                inherit (saved) ownAmong;
                resolve = builtins.mapAttrs (
                  field: binding:
                  let
                    at = "derive.${field}";
                    members =
                      if binding.deferred or false == ownMark then
                        entries
                      else if binding ? coerce then
                        binding.instances
                      else
                        binding;
                    inherit (refFields.${field}) type;
                    key = saved.keyIn at kind members type;
                    coerce = mkCoerceChain true at kind members (
                      if binding.coerce or null == null then
                        null
                      else if binding.deferred or false == ownMark then
                        binding.coerce members
                      else
                        binding.coerce
                    ) key type;
                    # A container that the binding does not walk is refused where its entry is read, not here.
                    asked = builtins.tryEval (saved.asksNothing type (bindRefType at kind type));
                    plain = extraModules == [ ] && asked.success && asked.value;
                    judged = saved.derived at kind (v: members.${key v}) type plain instanceOptions.${field};
                  in
                  if binding.coerce or null != null then coerce else v: coerce (judged v)
                ) refs;
                declaration =
                  let
                    declared = if allExtraModules == [ ] && specialArgs == { } then kindValue.options else { };
                    complete = instanceOptions;
                  in
                  # A finished entry's options still close over its pre-hook config.
                  if
                    kindValue.__kindContextFree or false
                    && builtins.all (
                      v:
                      builtins.isAttrs v
                      && !(v ? __functor || v ? _module)
                      && !builtins.any (key: builtins.hasAttr key v) merge.moduleSyntax.closure
                    ) extraModules
                  then
                    field: declared.${field} or (complete.${field} or null)
                  else
                    _: null;
              };
          # WHO ELSE HOLDS A MEMBER'S IDENTITY is answered here, from the members before their checks, for a saved reference
          # that is looked up while those run (`saved-reference.nix', `amongOf' and `find'). A strict refinement is the one
          # check that a member runs for itself, so without one there is no answer and a loader reads the members. What
          # recovery and `derive' lay over a member is over it here too; a second recovery, after `derive', is not, and
          # such a registry answers nothing.
          answers =
            !(
              builtins.all (f: accessCheckedFields.${f}) refinedFields
              || (deriveEither != null && deriveEither ? onError) && kindValue.validators or [ ] != [ ]
            );
          among = saved.amongOf kind (
            if vResult == null && deriveFn == null then
              instances
            else
              builtins.mapAttrs (
                n: i:
                i
                // (if vResult == null then { } else recovery.${n} or { })
                // (if deriveFn == null then { } else derived.${n} or { })
              ) instances
          );
        in
        # Force refValidation explicitly — ensures missing-binding errors throw
        # even when no validators or deferred coerce are present.
        builtins.seq refValidation result;
    in
    assert
      refinements == { }
      || (
        if !(builtins.isAttrs refinements) then
          throw "gen-schema: mkInstanceRegistry: refinements is of type `${builtins.typeOf refinements}`, not an attrset of lists of refinement records"
        else
          builtins.all (
            f:
            let
              rs = refinements.${f};
            in
            if builtins.isList rs then
              builtins.isList (refinedLib.normalizeRefinements "mkInstanceRegistry: refinements.${f}" rs)
            else
              throw "gen-schema: mkInstanceRegistry: refinements.${f} is of type `${builtins.typeOf rs}`, not a list of refinement records"
          ) (builtins.attrNames refinements)
      );
    merge.mkOption {
      inherit description;
      # `default` is LAZY in `kind`: `builtins.seq kind { }` is a thunk the option record's WHNF never
      # forces, so building the record against the self-referential idiom
      # `options.hosts = mkInstanceRegistry {} eval.config.schema.host` still needs no `kindValue`
      # (constructing the record reads a config value before `eval`'s options phase has run; an
      # eager guard here recurses infinitely, as measured). A raw `.default` read
      # that bypasses `apply` forces the thunk, so it refuses by name on a non-kind, where it once
      # returned `{ }`. A registry nothing reads costs nothing new, and a registry
      # over a genuine kind still defaults to `{ }`. Every other in-contract read goes through
      # `apply` (below): a name-set read there answers the definitions' names and reads no kind, and
      # an element read carries the unconditional guard.
      default = builtins.seq kind { };
      type = merge.types.attrsOf (
        mkInstanceTypeCore kindValue {
          extraModules = allExtraModules;
          inherit strict specialArgs nameOption;
          inherit (refResult) settledLater;
        }
      );
      # ★ THE NAME SET IS THE DEFINITIONS', as the `mkInstanceType` sibling's is.
      # Every stage of the pipeline maps over `instances` and adds or drops no name, so its output's
      # key set is stated here as the input's rather than read off the pipeline, which reads the kind.
      # A kind decided by the registry's own names (`config.reg ? h1`) therefore composes; every
      # registry-level check still runs, at the first ELEMENT read, where the sibling refuses too.
      # Five refusals fire there and not at a name read: the kind guard, a missing and an extra ref
      # binding, a `deriveEither` left under the default `onError`, and a throwing `derive`.
      # ★ THE OBLIGATION ON EVERY FUTURE STAGE: preserve the name set. A stage that DROPS a name
      # turns that element's read into an `attribute '…' missing` that `tryEval` does not catch;
      # a stage that ADDS one is dropped here silently.
      # Every registry puts its entries at one source position (`saved.made'), one with no strict check too: whether it
      # has one is read off the kind, and the name set is answered without the kind.
      apply =
        instances:
        let
          out = applyPipeline instances;
        in
        saved.made (builtins.attrNames instances) out;
    };
in
{
  inherit mkInstanceType mkInstanceRegistry;
}
