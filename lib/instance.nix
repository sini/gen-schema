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
  unwalkedContainer,
  isCanonicalOf,
  declarationForm,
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
      # Once per TYPE, not once per instance: the operand check and the module value are shared.
      identityModule = mkIdentityModule kindValue identityKeys;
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
            ++ [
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
          config._module.args.${kind} = config;
          # `name` stays an identity key in both modes (the key set closes at the kind boundary above); in
          # caller mode an instance whose modules declare no `name` is refused by name at `id_hash`.
          options = {
            # The closed key set, published beside `id_hash` as a readable datum.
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

  # Build a coercion function matching the nesting structure of a ref type.
  # Walks the type tree at binding time so the runtime dispatch is exact.
  # Supports optional custom coerce hooks for domain-specific resolution.
  mkCoerceChain =
    settled: field: kind: registry: customCoerce: type:
    let
      # One thunk holds both resolvers: a binding that no value reaches builds neither.
      resolvers =
        let
          door = "gen-schema: ref field '${field}' on kind '${kind}'";
          byValue =
            prelude.identifierOf
              {
                hint = "name";
                form = declarationForm;
              }
              {
                entries = registry;
                isCanonical = isCanonicalOf registry;
              }
              door;

          # the referenced kind, under whatever containers and refinements the field declares
          target =
            let
              under = t: t.refKind or (under (merge.importedCarried "element" t));
            in
            under type;
          # A saved value is compared as data. A string's context does not take part, and an int is
          # filed with the float it equals, -0.0 with 0.0; `==` below decides.
          primitive =
            x:
            let
              t = builtins.typeOf x;
            in
            t == "string" || t == "int" || t == "float" || t == "bool" || t == "null";
          fileAs =
            x:
            builtins.unsafeDiscardStringContext (
              builtins.toJSON (if builtins.isInt x || builtins.isFloat x then x + 0.0 else x)
            );
          # A member blocks a load only where it cannot be ruled out. Members are filed by name, then by
          # key set, then by one identity value at a time, each step a lazy index inside the one before:
          # a member is read no further than the first step at which it differs, and a reference costs no
          # scan. Indexes are built at the first saved reference.
          keysOf =
            k:
            let
              c = registry.${k};
            in
            builtins.sort builtins.lessThan (
              if c._identity.keys != [ ] then c._identity.keys else c._identityKeys
            );
          # A field the member declares identity over and does not carry is refused by `id_hash`.
          read =
            k: f:
            registry.${k}.${f} or (builtins.seq registry.${k}.id_hash (
              throw "${door}: registry member '${k}' declares an identity it does not carry"
            ));
          fileBy =
            value: ks: builtins.groupBy (k: fileAs (value k)) (builtins.filter (k: primitive (value k)) ks);
          narrow =
            order: ks:
            if order == [ ] then
              ks
            else
              builtins.mapAttrs (_: narrow (builtins.tail order)) (fileBy (k: read k (builtins.head order)) ks);
          # By key set, then by each of its values but `name', which is filed before it.
          byShape =
            ks:
            builtins.mapAttrs (shape: narrow (builtins.filter (f: f != "name") (builtins.fromJSON shape))) (
              builtins.groupBy (k: builtins.toJSON (keysOf k)) ks
            );
          byName = builtins.mapAttrs (_: byShape) (
            fileBy (k: registry.${k}.name) (
              builtins.filter (
                k:
                (builtins.tryEval (registry.${k}.name or null)).success
                || throw "${door}: the name of registry member '${k}' cannot be read, so it cannot be ruled out. Fix or remove that member."
              ) (builtins.filter (k: registry.${k} ? name) (builtins.attrNames registry))
            )
          );
          # For a record without `name' (keys pinned without it).
          nameless = byShape (builtins.attrNames registry);
          # The members filed under the record's name, key set and values.
          candidates =
            want:
            let
              names = builtins.attrNames want;
              shapes = if want ? name then byName.${fileAs want.name} or { } else nameless;
            in
            builtins.foldl' (
              at: f: if at == [ ] then [ ] else at.${fileAs want.${f}} or [ ]
            ) (shapes.${builtins.toJSON names} or [ ]) (builtins.filter (f: f != "name") names);
          stored =
            v:
            if
              !(
                builtins.attrNames v == [
                  "__reference"
                  "fields"
                  "kind"
                ]
                && v.__reference == 1
                && builtins.isString v.kind
                && builtins.isAttrs v.fields
                && v.fields != { }
                && builtins.all primitive (builtins.attrValues v.fields)
              )
            then
              throw "${door}: malformed saved reference. It is { __reference = 1; kind; fields; }, with `fields' a non-empty set of strings, numbers, booleans or nulls."
            else if v.kind != target then
              throw "${door}: the saved reference is to a ${v.kind}, and this field refers to a ${target}"
            else
              let
                want = v.fields;
                names = builtins.attrNames want;
                # `==' decides: an int is filed with the float it equals, and unequal numbers can share it
                keys = builtins.filter (k: builtins.all (f: read k f == want.${f}) names) (candidates want);
                hit = builtins.head keys;
                what = "the saved reference to ${target} (fields ${builtins.concatStringsSep ", " names})";
              in
              if keys == [ ] then
                throw "${door}: ${what} matches no entry of the bound registry with exactly these identity keys and values. Bind the registry the file was saved from, restore the entry, or save again."
              else if builtins.length keys > 1 then
                throw "${door}: ${what} matches ${toString (builtins.length keys)} entries (${builtins.concatStringsSep ", " keys}). Remove one, or make an identity value differ, and save again."
              else if !(prelude.hasPrefix "${target}:" registry.${hit}.id_hash) then
                throw "${door}: ${what} was looked up in a registry of another kind. Correct refs.${field}."
              else
                hit;
        in
        {
          inherit byValue stored;
        };

      # The refinements a type states over references, asked of what they are to read: true, or the refusal of
      # the first that fails. The type left them to this binding (`refined.nix`, `verify`). Inner ones first,
      # as `verify` asks them, with a `check' added below them in its place, and `out' is read only as far as
      # they read it. The list is made once for a type, never for a value.
      holds =
        t:
        let
          all =
            ty:
            if ty ? __schema then
              all ty.__schema.baseType
              ++ (
                if rewritten ty.__schema.baseType then
                  [
                    {
                      inherit (ty.__schema.baseType) check;
                      message = "not of type `${ty.name or "?"}': the `check' added to it rejects the value";
                    }
                  ]
                else
                  [ ]
              )
              ++ ty.__schema.refinements
            else
              [ ];
          asked = all t;
        in
        out:
        builtins.all (
          r:
          builtins.addErrorContext "gen-schema: refined: while checking the refinement \"${r.message}\"" (
            r.check out
          )
          || throw "gen-schema: ref field '${field}' on kind '${kind}': ${r.message}"
        ) asked;

      # A `check' a wrapper added (`addCheck') over this step of the type, and not below a refinement (`holds').
      # The type asks it of the record, so it is asked again of what the refinements read, where a saved
      # reference is read and nowhere else.
      # A gen type says whether its `check' is still its own. A foreign one does not, so its `check' is its own
      # where the constructor states it at the same place in the source; any doubt answers yes, which only asks more.
      rewritten =
        t:
        t ? check
        && (
          if t ? _checkWitness then
            t.check != t._checkWitness
          else
            (t.functor.payload or null) == null
            ||
              builtins.unsafeGetAttrPos "check" t
              != builtins.unsafeGetAttrPos "check" (t.functor.type t.functor.payload)
        );
      added =
        t: out:
        !(rewritten t)
        || t.check out
        || throw "gen-schema: ref field '${field}' on kind '${kind}': not of type `${t.name or "?"}': the `check' added to it rejects the member";

      defaultCoerce =
        v:
        if builtins.isString v then
          if registry ? ${v} then
            registry.${v}
          else
            throw "gen-schema: ref field '${field}' on kind '${kind}': reference '${v}' not found in instance registry (available: ${builtins.concatStringsSep ", " (builtins.attrNames registry)})"
        else
          registry.${resolvers.byValue v};

      # A saved reference is the record a codec writes: it carries `__reference' and no `id_hash'. Here, and
      # nowhere else, it becomes the member it names, judged by the refinements on the reference itself.
      # Each leaf below tests for the record inline, so an ordinary reference pays no call.
      load =
        w: t: v:
        let
          member = registry.${resolvers.stored v};
        in
        if (w.holds or true) && (!(t ? __schema) || holds t member) && added t member then member else null;

      # A reference on its own. Under a hook, `w.list' says that it stands in a list: the hook then receives
      # [ defaultResult ] and answers a list (1→many expansion supported); elsewhere it receives the default
      # result, and a list is refused. It gets both arguments unread and untested. The kind declares the field
      # `coerce = true', so the field promises what the hook answers, and a codec saves no reference of it by
      # itself (`codec.nix'). What only a hook needs is bound in its branch, so other fields do not pay for it.
      mkLeafCoerce =
        w: t:
        if customCoerce == null then
          if w == null then
            v: if v ? __reference && !(v ? id_hash) then load { } t v else v
          else
            v: if v ? __reference && !(v ? id_hash) then load w t v else defaultCoerce v
        else if w == null then
          v: v
        else
          let
            # What `derive' returned is read here as it is, and a hook is not asked about it: a saved reference
            # would stay a bare record.
            bareRecord = throw "gen-schema: ref field '${field}' on kind '${kind}': a saved reference, and the kind declares this field `coerce = true', so it holds what its hook answers. Return the member itself.";
            hook =
              if w ? list then
                v:
                if settled && builtins.isAttrs v then
                  if v ? __reference && !(v ? id_hash) then [ bareRecord ] else [ v ]
                else
                  let
                    result = customCoerce [ (defaultCoerce v) ] v;
                  in
                  if builtins.isList result then
                    result
                  else
                    throw "gen-schema: ref field '${field}' on kind '${kind}': custom coerce must return a list in listOf/setOf context"
              else
                v:
                if settled && builtins.isAttrs v then
                  if v ? __reference && !(v ? id_hash) then bareRecord else v
                else
                  let
                    result = customCoerce (defaultCoerce v) v;
                  in
                  if builtins.isList result then
                    throw "gen-schema: ref field '${field}' on kind '${kind}': custom coerce returned a list in scalar context (use listOf declarationOf for 1-to-many expansion)"
                  else
                    result;
          in
          # The type passed a saved reference by, for the binding to judge (`refined.nix', `verify'). A hook
          # takes it as it is written, so a refinement on the reference itself is asked of that.
          if t ? __schema then
            v: hook (if v ? __reference && !(v ? id_hash) && holds t v then v else v)
          else
            hook;

      # A reference in a list, as the list it stands for.
      mkListCoerce =
        w: t:
        if customCoerce == null then
          v: [ (if v ? __reference && !(v ? id_hash) then load w t v else defaultCoerce v) ]
        else
          mkLeafCoerce { list = null; } t;

      badShape =
        want: v:
        throw "gen-schema: ref field '${field}' on kind '${kind}': expected ${want}, got ${builtins.typeOf v}";

      # Whether a written value is known to hold no saved reference, so that the refinement reads it as it is.
      # Asked by primitives, at no call per reference, and only of a list or set of plain references, whose
      # definitions the type's fold has read; an entry of the wrong type is still its reader's to refuse, and
      # answers `false', as every other type does. That is always right: the reader then goes through the walk.
      unsaved =
        t:
        let
          et = elemTypeOf t;
          plain = if isNullOr et then elemTypeOf et else et;
          none =
            entries:
            (builtins.tryEval (
              builtins.catAttrs "__reference" (builtins.filter builtins.isAttrs entries) == [ ]
            )).value;
        in
        if isRefLeaf t then
          v: !(v ? __reference)
        else if t ? __schema then
          unsaved (builtins.removeAttrs t [ "__schema" ])
        else if et == null then
          _: false
        else if isNullOr t then
          let
            under = unsaved et;
          in
          v: v == null || under v
        else if et ? __schema || !(isRefLeaf plain) || plain ? __schema then
          _: false
        else if isListOf t || isSetOf t then
          none
        else if (t.name or "") == "attrsOf" then
          v: none (builtins.attrValues v)
        else
          _: false;

      # THE ONE WALK over the field's type: what it does not know is refused by name, whoever walks. `w' says
      # who: `{ }' coerces, `{ holds; }' coerces what `derive' returned under a refinement, which a saved
      # reference forces when it is read, and `null' is the refinement's own reading: the value as written,
      # with each saved reference as its member. No step reads an entry. The refinements and added checks of a
      # hooked field read what is written, saved references included.
      go =
        w: t:
        if isRefLeaf t then
          mkLeafCoerce w t
        else if customCoerce == null && w != null && rewritten t then
          let
            seen = go null t;
            own = builtins.removeAttrs t [ "check" ];
            inside = go w own;
            known = unsaved own;
          in
          builtins.seq inside (
            v: if known v then inside v else go { holds = (w.holds or true) && added t (seen v); } own v
          )
        else if t ? __schema then
          let
            base = builtins.removeAttrs t [ "__schema" ];
            seen = go null base;
            inside = go w base;
            known = unsaved base;
            asks = holds t;
          in
          if customCoerce != null then
            let
              refinesInside =
                t: !(isRefLeaf t) && (t ? __schema || (elemTypeOf t != null && refinesInside (elemTypeOf t)));
              # an inner container's refinement is asked where the outer condition reads that entry; one on the
              # reference itself is the type's
              reads = if refinesInside base then seen else v: v;
            in
            if w == null then
              v: if asks (reads v) then reads v else null
            else if settled then
              inside
            else
              v: if asks (reads v) then inside v else null
          else if w == null then
            v: if asks (seen v) then seen v else null
          else if settled then
            # What `derive' returns is judged where it holds a saved reference, when that reference is read.
            # `inside' is built for its refusal alone, so that it falls where a written value's does.
            builtins.seq inside (v: go { holds = (w.holds or true) && asks (seen v); } base v)
          else
            v: if asks (if known v then v else seen v) then inside v else null
        else
          let
            et = elemTypeOf t;
          in
          if et == null then
            mkLeafCoerce w t
          else
            let
              inner = go w et;
            in
            if isNullOr t then
              v: if v == null then null else inner v
            else if isSetOf t then
              let
                listInner = goList w et;
              in
              v:
              if settled && !builtins.isList v then
                badShape "a list" v
              else if w == null then
                map inner v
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
                listInner = goList w et;
              in
              v:
              if settled && !builtins.isList v then
                badShape "a list" v
              else if w == null then
                map inner v
              else
                builtins.concatMap listInner v
            else
              unwalkedContainer field kind t;

      # List-context walker: produces a list per element for concatMap. A container without a check of
      # its own is spelled out, so that an inner container pays no second call.
      goList =
        w: t:
        if isRefLeaf t then
          mkListCoerce w t
        else if t ? __schema || customCoerce == null && rewritten t then
          let
            whole = go w t;
          in
          builtins.seq whole (v: [ (whole v) ])
        else
          let
            et = elemTypeOf t;
          in
          if et == null then
            v: [ (mkLeafCoerce w t v) ]
          else
            let
              inner = go w et;
            in
            if isNullOr t then
              v: [ (if v == null then null else inner v) ]
            else if isSetOf t then
              let
                listInner = goList w et;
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
              let
                listInner = goList w et;
              in
              v: [
                (if settled && !builtins.isList v then badShape "a list" v else builtins.concatMap listInner v)
              ]
            else
              unwalkedContainer field kind t;
    in
    go { } type;

  # Build extra modules that override deferred ref fields with resolved types.
  # Returns { modules; deferredCoerce; } — immediate modules get the apply-time
  # coerce chain, deferred bindings (deferred = true) skip option-level apply and
  # run their coerce in applyPipeline instead. This avoids infinite recursion when
  # a registry's ref field points back to itself with a custom coerce hook.
  mkRefBindingModules =
    kind: refs: refFields: kindOptions:
    let
      # Validate: every deferred ref field must have a binding.
      # N.B. Missing-binding check is duplicated in applyPipeline.refValidation
      # for the refs == {} case — keep error messages in sync.
      missingBindings = prelude.filterAttrs (field: _: !(refs ? ${field})) refFields;
      extraBindings = prelude.filterAttrs (field: _: !(refFields ? ${field})) refs;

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
          throw "gen-schema: mkInstanceRegistry: refs.${extra} does not match any ref field on kind '${kind}'"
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
            isDeferred = builtins.isAttrs binding && (binding.deferred or false);
            norm =
              if builtins.isAttrs binding && binding ? coerce then
                {
                  registry = binding.instances;
                  customCoerce = binding.coerce;
                }
              else
                {
                  registry = binding;
                  customCoerce = null;
                };
            fieldInfo = refFields.${field};
          in
          if isDeferred then
            # Deferred: store raw materials, NOT a pre-built coerceChain.
            # The chain is rebuilt inside applyPipeline with the raw instances
            # as registry, breaking self-referential cycles where
            # binding.instances = config.traits (the post-apply value).
            # The custom coerce hook receives `registry` as first arg when deferred,
            # so it can resolve against raw instances instead of capturing config.X.
            assert
              (builtins.isAttrs binding && binding ? instances)
              || throw "gen-schema: deferred ref binding for '${field}' on kind '${kind}' requires 'instances' (got: ${builtins.toJSON (builtins.attrNames binding)})";
            {
              inherit isDeferred;
              rawCustomCoerce = norm.customCoerce;
              type = fieldInfo.type;
            }
          else
            {
              inherit isDeferred;
              coerceChain = mkCoerceChain false field kind norm.registry norm.customCoerce fieldInfo.type;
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
        { ... }:
        {
          options.${field} = merge.mkOption {
            type = bindRefType field kind refFields.${field}.type;
            apply = b.coerceChain;
          };
        }
      ) immediateBindings;
      # A deferred binding coerces in applyPipeline, so its module only binds the type.
      deferredModules = prelude.mapAttrsToList (
        field: _:
        { ... }:
        {
          options.${field} = merge.mkOption {
            type = bindRefType field kind refFields.${field}.type;
          };
        }
      ) deferredBindings;
    in
    {
      modules = immediateModules ++ deferredModules;
      deferredCoerce = deferredBindings;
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
          kindValue: mkInstanceRegistryCore kindValue o
        else
          throw "gen-schema.mkInstanceRegistry: unknown nameOption ${builtins.toJSON o.nameOption} (one of [\"schema\",\"caller\"])"
      );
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
          }
        else
          mkRefBindingModules kind refs refFields kindValue.options;
      allExtraModules = extraModules ++ refResult.modules;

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
              instances
            else
              let
                deferredFields = builtins.attrNames refResult.deferredCoerce;
                # One chain per FIELD: its inputs are the field and the raw registry, never the
                # instance, so building it per instance rebuilt the resolver's index n times.
                # The registry is the raw instances, NOT the captured binding.instances (which may
                # be config.X, causing cycles). A custom coerce is wrapped to take that registry
                # first: the consumer writes `coerce = registry: default: val: ...` and gen-schema
                # calls `wrappedCoerce default val`.
                chains = builtins.mapAttrs (
                  field: binding:
                  mkCoerceChain false field kind instances (
                    if binding.rawCustomCoerce != null then binding.rawCustomCoerce instances else null
                  ) binding.type
                ) refResult.deferredCoerce;
              in
              prelude.mapAttrs (
                _name: instance:
                builtins.foldl' (
                  inst: field:
                  let
                    rawValue = inst.${field} or null;
                  in
                  inst // { ${field} = chains.${field} rawValue; }
                ) instance deferredFields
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
              prelude.mapAttrs (name: instance: instance // (recovery.${name} or { })) refinementChecked;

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
                resolve = builtins.mapAttrs (
                  field: binding:
                  mkCoerceChain true "derive.${field}" kind
                    (
                      if binding.deferred or false then
                        instances
                      else if binding ? coerce then
                        binding.instances
                      else
                        binding
                    )
                    (
                      if binding.coerce or null == null then
                        null
                      else if binding.deferred or false then
                        binding.coerce instances
                      else
                        binding.coerce
                    )
                    refFields.${field}.type
                ) refs;
                declaration =
                  let
                    declared = if allExtraModules == [ ] && specialArgs == { } then kindValue.options else { };
                    complete =
                      (mkInstanceTypeCore kindValue {
                        extraModules = allExtraModules;
                        inherit strict specialArgs nameOption;
                      }).getSubOptions
                        [ ];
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
      apply =
        instances:
        let
          out = applyPipeline instances;
        in
        prelude.mapAttrs (name: _: out.${name}) instances;
    };
in
{
  inherit mkInstanceType mkInstanceRegistry;
}
