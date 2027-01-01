# schema.declarationOf — the type of a field holding a declaration (Neron et al. 2015: a reference
# resolves to a declaration), in two modes.
#
# Deferred: schema.declarationOf "host" → marker type, bound via refs on mkInstanceRegistry
# Direct:   schema.declarationOf config.fleet.hosts → resolved immediately
#
# Both modes accept string keys ("igloo") or instance values (config.fleet.hosts.igloo). A value must
# be a member of the target registry, and resolves to the registry's entry: the door serves that
# entry, never the value it was handed.
#
# The price, enumerated (ADR-0025 item 1's exception clause; warrant ADR-0033, the in-stratum read
# this file shares with `id-hash.nix`): an identity key (including `name`) whose value is computed
# through a declaration-value resolution that must read that key aborts with an uncatchable
# `infinite recursion`. Only unplaced values may need every member's name. A string key reads neither.
{
  prelude,
  merge,
  constructionRelationCore,
  mkRefinedType,
}:
let
  # ── THE CANONICAL-MEMBER PREDICATE ──
  # Check the declaration place before the stamp and identity fields. The stamp alone is
  # not enough: `member // { addr = …; }` keeps the stamp while the key moves. The key values alone
  # are not enough either: a value of another kind can share them, and the stamp's kind tag separates
  # the two. Both are field reads against a stamp minted inside k's own fixpoint, so this is the
  # mint's verdict without minting again (ADR-0034, a comparison mints nothing). Stamps precede
  # field comparisons: a key value is primitive unless the caller owns `name` (`nameOption = "caller"`),
  # where it is any value the mint admits, and a stamp over a function has already refused, so `==`
  # on the key values never meets a function. Keep that operand order. A member without the `_identityKeys`
  # datum is not a gen-schema instance, and comparing its stamp alone would admit an override and
  # drop the edit silently, so it is refused by name.
  #
  # Registry-first, matching `prelude.identifierOf`'s own bind order (its header: the by-hint index is
  # shared by every door and every reference; a door-first binding would rebuild it per reference).
  # That order is why this throws directly rather than through `prelude.identifierOf`'s `refuse`: the
  # calling door is not yet known here, so the message names the library instead.
  isCanonicalOf =
    registry: v: k:
    let
      c = registry.${k};
    in
    if !(c ? _identityKeys) then
      throw "gen-schema: registry member '${k}' carries no _identityKeys; a declaration value resolves only against gen-schema instances (use the identifier '${k}')"
    else
      # `or null` on BOTH sides (gate v1 C1): a hinted value that names a real member but carries no
      # stamp at all (not an override — no stamp) must read as "not this member", not as an
      # `attribute 'id_hash' missing` abort — `builtins.tryEval` does not hold that abort, so an
      # unguarded read here would be uncatchable rather than a by-name refusal.
      placeOf v == placeOf c
      && (v.id_hash or null) == (c.id_hash or null)
      && prelude.all (f: v ? ${f} && v.${f} == c.${f}) c._identityKeys;

  placeOf = v: v._identity.__place or null;
  shown = at: "`" + merge.showOption (prelude.init at) + "'";

  # Index places once per binding. A sibling's name can depend on the reference being resolved.
  memberKey =
    registry:
    let
      isCanonical = isCanonicalOf registry;
      byName =
        prelude.identifierOf
          {
            hint = "name";
            form = declarationForm;
          }
          {
            entries = registry;
            inherit isCanonical;
          };
      byPlace = builtins.groupBy (k: builtins.toJSON (placeOf registry.${k})) (
        builtins.attrNames registry
      );
    in
    door: v:
    let
      at = placeOf v;
      found = builtins.filter (isCanonical v) (byPlace.${builtins.toJSON at} or [ ]);
      n = builtins.unsafeDiscardStringContext v.name;
      there = registry.${n} or null;
      remedy = (
        if there == null then
          "Bind the registry that declares it or write an available key (available: ${prelude.concatStringsSep ", " (builtins.attrNames registry)})"
        else if at != null && placeOf there == at then
          "It was declared there, but an identity field is not the entry's: the value was edited, or `derive` changed the entry. Write the key ${builtins.toJSON n} to select the bound entry"
        else
          "The bound '${n}' ${
            if placeOf there == null then
              "has no declaration place"
            else
              "was declared at ${shown (placeOf there)}"
          }. Bind the registry that declares it or write the key ${builtins.toJSON n} to select the bound entry"
      );
    in
    if !(builtins.isAttrs v && builtins.isString (v.name or null)) then
      byName door v
    else if at == null then
      byName "${door}: missing declaration place for '${n}'. ${remedy}" v
    else if registry ? ${n} && isCanonical v n then
      n
    else if builtins.length found == 1 then
      builtins.head found
    else if found != [ ] then
      throw "${door}: declaration '${n}' at ${shown at} is ambiguous. Write one of the matching keys: ${prelude.concatStringsSep ", " found}"
    else
      throw "${door}: declaration '${n}' declared at ${shown at} is not a member of the registry. ${remedy}";

  # The form named in `prelude.identifierOf`'s own refusals ("a declaration must carry a string 'name' to
  # locate it (expected …)", "expected an identifier … or a declaration (…), got a <type>").
  declarationForm = "an instance with name and id_hash";

  # Resolved ref type with string/instance coercion.
  mkCoercingRefType =
    instances:
    let
      resolve = memberKey instances;
    in
    merge.mkOptionType {
      name = "declarationOf";
      description = "reference to an instance (key or value)";
      check = v: builtins.isString v || builtins.isAttrs v;
      merge =
        loc: defs:
        let
          val = merge.mergeOneOption loc defs;
        in
        if builtins.isString val then
          if instances ? ${val} then
            instances.${val}
          else
            throw "${merge.showOption loc}: reference '${val}' not found in instance registry"
        else
          instances.${resolve (merge.showOption loc) val};
    };

  # Deferred ref — marker type carrying target kind name, in two leaves that differ only in merge.
  # Unbound (what `declarationOf "<kind>"` returns): merge refuses by name, because no scope resolves
  # the reference. Bound: merge passes the raw value through, and the binding resolves it.
  # mkInstanceRegistry detects .refKind, swaps in the bound leaf (bindRefType) and injects resolution.
  #
  # The relation joins bound over unbound for one kind (`bound = a.bound || b.bound`), so the binding's
  # redeclaration wins in either order. Two kinds never reach binOp: gen-merge's declaration path
  # refuses differing functor names first, so binOp's null arm is defence in depth.
  #
  # refKind sits INSIDE the descriptor rather than being stapled on afterwards. mkOptionType
  # completes a type by stamping the protocol onto the record it is handed, and the functor it
  # mints points back at that completed record — so a `// { refKind = …; }` over the finished
  # type leaves every protocol answer, typeMerge's rebuild included, describing a ref WITHOUT
  # its kind. An answer the construction owns has to be present before the completion runs.
  #
  # The construction is the kind name alone, so two `declarationOf "host"`s are one type and merge,
  # and a `declarationOf "host"` against a `declarationOf "user"` is refused (`constructionRelation`).
  mkRef = mkRefRefusing null;
  # `refusal': null, or why a saved reference is refused where the engine judges the value (a binding's own leaf).
  mkRefRefusing =
    refusal: bound: kindName:
    let
      self = merge.mkOptionType {
        name = "declarationOf(${kindName})";
        description = "reference to a ${kindName} instance";
        check =
          if refusal == null then
            v: builtins.isString v || builtins.isAttrs v
          else
            v:
            if v ? __reference && !(v ? id_hash) then
              throw refusal
            else
              builtins.isString v || builtins.isAttrs v;
        merge =
          if bound then
            loc: defs: merge.mergeOneOption loc defs
          else
            loc: _:
            throw "gen-schema: ${merge.showOption loc}: `declarationOf \"${kindName}\"' is unbound here. A deferred declaration resolves only through a registry binding (`refs.<field>' on `mkInstanceRegistry'), so outside one its value is never resolved or checked; bind it, or name the registry directly with `declarationOf <registry>'.";
        refKind = kindName;
        isBoundRef = bound;
        functor = constructionRelationCore "declarationOf(${kindName})" {
          minted.kind = kindName;
          parameters = {
            inherit bound;
            ${if refusal == null then null else "refusal"} = refusal;
          };
          join = a: b: {
            bound = (a.bound or false) || (b.bound or false);
            ${if a ? refusal || b ? refusal then "refusal" else null} = a.refusal or b.refusal;
          };
          rebuild = p: mkRefRefusing (p.refusal or null) (p.bound or false) kindName;
        } self;
      };
    in
    self;

  mkDeferredRef = mkRef false;

  # A container the bind and coerce walks do not know carries a ref they cannot reach: refused by name.
  unwalkedContainer =
    field: kind: t:
    throw "gen-schema: ref field '${field}' on kind '${kind}': its type wraps its declaration in `${t.name or "unknown"}', which the registry binding does not walk (walked: nullOr, listOf, setOf, attrsOf, lazyAttrsOf, refined). Declare the field with one of those.";

  # Rebuild a ref type with every deferred leaf bound, through the wrappers mkCoerceChain walks.
  # A refined node is matched FIRST: mkRefinedType inherits its base's refKind, isSetOf and name, so a
  # later arm would rebuild the bare base and drop the refinement. It is rebuilt over a bound base with
  # the same refinements, which refined's relation accepts against the kind's own declaration.
  bindRefType = bindRefTypeRefusing null;
  bindRefTypeRefusing =
    refusal: field: kind: t:
    let
      et = (t.nestedTypes or { }).elemType or null;
    in
    if t ? __schema then
      mkRefinedType (bindRefTypeRefusing refusal field kind t.__schema.baseType) t.__schema.refinements
    else if (t.refKind or null) != null then
      mkRefRefusing refusal true t.refKind
    else if et == null then
      t
    else if (t.name or "") == "nullOr" then
      merge.types.nullOr (bindRefTypeRefusing refusal field kind et)
    else if t.isSetOf or false then
      setOf (bindRefTypeRefusing refusal field kind et)
    else if (t.name or "") == "listOf" then
      merge.types.listOf (bindRefTypeRefusing refusal field kind et)
    else if (t.name or "") == "attrsOf" then
      merge.types.attrsOf (bindRefTypeRefusing refusal field kind et)
    else if (t.name or "") == "lazyAttrsOf" then
      merge.types.lazyAttrsOf (bindRefTypeRefusing refusal field kind et)
    else
      unwalkedContainer field kind t;

  # Extract refKind from a type, traversing nullOr/listOf wrappers safely.
  # Returns the target kind name string, or null if not a ref type.
  # Recurse through nullOr/listOf wrappers to find the leaf refKind.
  #
  # The element is read through gen-merge's `importedCarried`, its one reader of what a type wraps in
  # either vocabulary: a gen record's `carries`, a foreign record's carrying spellings. A submodule's
  # `nestedTypes`, gen or nixpkgs, is the freeform type of its own module set
  # evaluated, and gen-merge's rule (lib/interface.nix) is that no walk reads such a
  # field: the instance's completion stamp compares `refs` at first import, so a module set reading
  # back into the registry being built would diverge here. The reader answers a submodule with its
  # module set and no element, without the evaluation, so the walk stops there.
  getRefKind =
    type:
    if (type.refKind or null) != null then
      type.refKind
    else
      let
        et = merge.importedCarried "element" type;
      in
      if et != null then getRefKind et else null;

  # First-seen deduplication by id_hash. Shared by setOf (via mkCoerceChain) and toSet.
  # O(n) via groupBy + sort-by-index, preserving first-seen order.
  dedupByHash =
    vals:
    let
      indexed = prelude.imap0 (
        i: v:
        if builtins.isAttrs v && v ? id_hash then
          {
            inherit i v;
            hash = v.id_hash;
          }
        else
          throw "gen-schema: dedupByHash: element missing id_hash — expected an instance"
      ) vals;
      grouped = builtins.groupBy (x: x.hash) indexed;
      firsts = prelude.mapAttrsToList (_: xs: builtins.head xs) grouped;
      sorted = builtins.sort (a: b: a.i < b.i) firsts;
    in
    map (x: x.v) sorted;

  # Set type: deduplicates by id_hash, preserving first-seen order.
  # Only meaningful with ref element types — setOf requires instance refs.
  # The element is stated where a type says what it CARRIES, `nestedTypes.elemType`, so getRefKind
  # traverses through setOf like listOf and gen-merge's boundary reads it into `carries`. The functor
  # is setOf's MERGE relation (name/payload/binOp/type, the shape gen-merge's own listOf/nullOr
  # publish): its payload is what two setOfs merge on, and it is owed because a type that carries
  # something states how two of it merge — without one the boundary refuses it by name.
  #
  # Built THROUGH mkOptionType rather than as `listType // { … }`. An override over an already
  # completed type answers the protocol as its LEFT operand: every field the override does not
  # name is still listOf's, and two of those fields REBUILD it — `functor.type`, which is what a
  # typeMerge over two declarations of the same option returns, and `substSubModules`. Either
  # path hands back a plain listOf with the name, the description and the isSetOf discriminator
  # that instance.nix and codec.nix dispatch on all gone. What setOf borrows from listOf is its
  # VALUE behaviour, named one field at a time below; every answer about setOf's own identity
  # setOf supplies itself.
  setOf =
    elemType:
    assert
      (getRefKind elemType != null)
      || throw "gen-schema: setOf: element type must be a ref type (e.g., setOf (declarationOf \"host\")), got ${elemType.name or "unknown"}";
    let
      listType = merge.types.listOf elemType;
    in
    merge.mkOptionType {
      name = "setOf(${elemType.name})";
      description = "deduplicated set of ${elemType.description or elemType.name} (by id_hash)";
      isSetOf = true;
      # Borrowed deliberately: a set IS a list at value level, so the fold and the membership
      # predicate are listOf's. Naming them keeps setOf tracking listOf if either changes.
      inherit (listType)
        merge
        check
        getSubOptions
        emptyValue
        ;
      # Do NOT set apply here — dedup must run AFTER ref coercion, which happens
      # in mkRefBindingModules' option-level apply. Type-level apply runs before
      # option apply, so strings wouldn't be resolved yet (no id_hash to dedup by).
      # Dedup is handled by mkCoerceChain's setOf branch in instance.nix instead.
      nestedTypes = { inherit elemType; };
      functor = {
        name = "setOf(${elemType.name})";
        payload = { inherit elemType; };
        type = payload: setOf payload.elemType;
        binOp =
          a: b:
          let
            merged =
              if a.elemType ? typeMerge && b.elemType ? functor then
                a.elemType.typeMerge b.elemType.functor
              else
                null;
          in
          if merged == null then null else { elemType = merged; };
      };
      # The sub-protocol pair, which the protocol gates on each other: a consumer only calls
      # substSubModules where getSubModules is non-null, so the two have to agree about whether
      # this type carries a module set. setOf's is its element's, and a rebuild over a
      # replacement set yields a setOf. A ref element carries no modules and answers null to the
      # substitution, so the element is kept rather than substituted away — the assert above
      # requires a ref element, and a null one could not satisfy it.
      getSubModules = elemType.getSubModules or null;
      substSubModules =
        m:
        let
          substituted = if elemType ? substSubModules then elemType.substSubModules m else null;
        in
        setOf (if substituted == null then elemType else substituted);
    };
in
{
  declarationOf =
    target: if builtins.isString target then mkDeferredRef target else mkCoercingRefType target;

  inherit
    getRefKind
    bindRefType
    bindRefTypeRefusing
    unwalkedContainer
    dedupByHash
    setOf
    memberKey
    ;

  # Scan evaluated options for deferred ref types, preserving the option type
  # for coercion chain construction. Returns { fieldName = { refKind; type; }; }.
  #
  # The one judge of the mark `coerce = true', beside `identity = false' on the option record: a boolean, on
  # a reference field of the kind, and the same in every declaration that states it. An option group is not
  # opened, so a mark in one says nothing: no registry binds a field there. The engine keeps the
  # last statement and publishes the earlier ones under `overridden', so none is lost here in silence. A
  # declaration that says nothing agrees with either, and `coerce = false' is the unmarked field, said aloud.
  refsFromOptionsWithTypes =
    opts:
    let
      refFields = prelude.filterAttrs (
        name: opt:
        if opt ? coerce && (opt._type or null) == "option" then
          let
            stated =
              builtins.concatMap (
                earlier: if earlier.declaration ? coerce then [ earlier.declaration.coerce ] else [ ]
              ) (opt.overridden or [ ])
              ++ [ opt.coerce ];
            wrong = builtins.filter (mark: !(builtins.isBool mark)) stated;
            at = "gen-schema: option '${name}' (declared in ${
              builtins.concatStringsSep ", " (prelude.unique (opt.declarations or [ ]))
            })";
          in
          if !(opt ? type) || getRefKind opt.type == null then
            throw "${at}: `coerce' says that a registry's hook resolves a reference, and this option is not a reference field. Remove it."
          else if wrong != [ ] then
            throw "${at}: `coerce' must be true or false, got a ${builtins.typeOf (builtins.head wrong)}"
          else if builtins.elem true stated && builtins.elem false stated then
            throw "${at}: one declaration states `coerce = true' and another `coerce = false'. Declarations of one option, inherited ones included, must agree; leave it out where it does not matter."
          else
            true
        else
          (opt ? type) && (getRefKind opt.type) != null
      ) opts;
    in
    prelude.mapAttrs (_: opt: {
      refKind = getRefKind opt.type;
      type = opt.type;
    }) refFields;

  # Convert a list of instances to a set with O(1) membership by id_hash.
  # Deduplicates by id_hash (first-seen wins), so safe to call on any instance list.
  toSet =
    instances:
    let
      deduped = dedupByHash instances;
      byHash = builtins.listToAttrs (
        map (i: {
          name = i.id_hash;
          value = i;
        }) deduped
      );
    in
    {
      member = # à la Data.Set.member
        x:
        if !(builtins.isAttrs x && x ? id_hash) then
          throw "gen-schema: toSet.member: expected an instance (with id_hash)"
        else
          byHash ? ${x.id_hash};
      toList = deduped;
      length = builtins.length deduped;
    };
}
