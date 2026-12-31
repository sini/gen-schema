# A SAVED REFERENCE BECOMES ITS MEMBER. It is the record a codec writes, `{ __reference = 1; kind; fields; }': it carries
# `__reference' and no `id_hash', and each reader tests for that inline, so an ordinary reference pays no call.
#
# A registry's binding puts the member in the record's place in the DEFINITIONS of its field, and then lets the
# field's own type fold and judge them (`settled'). So every refinement and every `check', whoever declared it, sees
# what it sees when the same member is given by value, and nothing here has to know what they are. The type itself
# (`ref.nix', `refined.nix') knows no saved reference.
{
  prelude,
  merge,
  isRefLeaf,
  elemTypeOf,
  isNullOr,
  isAttrsOf,
}:
let
  # The key of the one member of `registry' that a saved reference names.
  keyIn =
    field: kind: registry: type:
    let
      door = "gen-schema: ref field '${field}' on kind '${kind}'";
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
    stored;

  # A value of type `t' with `member' in place of each saved reference, and nothing else moved: a property around an
  # entry stays around it, a value of another shape stays for the type to refuse, and no entry is read.
  withMembers =
    member:
    let
      # inside the properties that a definition may carry, as the engine discharges them
      within =
        f: v:
        if !(v ? _type) then
          f v
        else if v ? content && (v._type == "if" || v._type == "override" || v._type == "order") then
          v // { content = within f v.content; }
        else if v ? contents && v._type == "merge" then
          v // { contents = map (within f) v.contents; }
        else if v ? value && v._type == "definition" then
          v // { value = within f v.value; }
        else
          f v;
      go =
        t:
        let
          et = elemTypeOf t;
          inner = within (go et);
        in
        if isRefLeaf t || et == null then
          v: if v ? __reference && !(v ? id_hash) then member v else v
        else if isNullOr t then
          go et
        else if isAttrsOf t then
          v: if builtins.isAttrs v then builtins.mapAttrs (_: inner) v else v
        else
          v: if builtins.isList v then map inner v else v;
    in
    go;

  # Whether a type is as its constructor made it. A gen type carries its completion stamp, which a `//' copy fails,
  # and a meet of several declarations, stamped itself, publishes a `check' that is not its witness.
  # A foreign one carries none: its `check' and `merge' are its own where the constructor states them at the same
  # places in the source.
  asMade =
    t:
    if t ? __typeSelf then
      merge.types.stampOk t && !(t ? _checkWitness && t.check != t._checkWitness)
    else
      (t.functor.payload or null) != null
      && (
        let
          again = t.functor.type t.functor.payload;
          same = part: builtins.unsafeGetAttrPos part t == builtins.unsafeGetAttrPos part again;
        in
        same "check" && same "merge"
      );
  # A type that is its constructors and refinements and no more, so that rebuilding it from them loses nothing.
  plainlyBuilt =
    t:
    asMade t
    && (
      if t ? __schema then
        plainlyBuilt t.__schema.baseType
      else
        elemTypeOf t == null || plainlyBuilt (elemTypeOf t)
    );
  # Whether a type asks anything of its value that its containers and references do not.
  asks = t: t ? __schema || !(asMade t) || elemTypeOf t != null && asks (elemTypeOf t);

  # A member that a saved reference named is already resolved, and the coercion leaves it as it is: resolving it
  # again would read identity fields nobody needs. It is told from a member given by value by the source position
  # of one attribute, which no refinement sees. The coercion takes the mark off, so it never leaves the field.
  marked = member: member // { inherit (member) id_hash; };
  mark = builtins.unsafeGetAttrPos "id_hash" (marked {
    id_hash = null;
  });
in
{
  inherit keyIn withMembers marked;
  isMarked = v: v ? id_hash && mark != null && builtins.unsafeGetAttrPos "id_hash" v == mark;
  unmarked = member: member // { inherit (member) id_hash; };

  # The kind's type, bound, as the ONE judge of its field, or `null'. The binding declares the field a second time, and
  # gen-merge asks each declaration's type of every definition on its own. Where the kind declares the field once and
  # with a type that is plainly built, the binding's type is that same type. Without a third declaration it judges as
  # a type declared once does: the settled value, whole, however many modules define it (ADR-0039).
  alone =
    bound: option:
    if builtins.length option.declarations == 1 && plainlyBuilt option.type then bound else null;

  # THE SETTLED VALUE OF A BOUND FIELD: `option' is the evaluated option, whose type is every declaration's, joined.
  # That type folds and judges the option's own definitions, each saved reference in them already its member. `raw'
  # is the engine's fold of the same definitions as written. It is not read here; it answers where nothing is
  # defined, and where a definition still carries a property, which the type refuses.
  settled =
    member: alone: option: raw:
    let
      defs = option.definitionsWithLocations;
      type = if alone != null && builtins.length option.declarations == 2 then alone else option.type;
      place = withMembers member type;
    in
    if defs == [ ] || builtins.any (d: d.value ? _type) defs then
      raw
    else
      merge.mergeDefs option.loc type (map (d: d // { value = place d.value; }) defs);

  # What `derive' returns is no definition, and a member it returns by value nobody judges. A saved reference in it is
  # judged when it is read: at each step down to it, the kind's `type', the type of every declaration in `option' and
  # their join are asked of the value with its members in place. One of them alone would not do: the join of a
  # nixpkgs container answers yes for a declaration that says no, beside an entry that throws. Where the
  # kind's type asks nothing and `redeclared' says that nobody else can, the value is left as it is.
  derived =
    field: kind: member: type: redeclared: option:
    let
      asked =
        t: seen:
        let
          reason = if t ? verify then t.verify seen else null;
        in
        if reason != null then
          throw "gen-schema: ref field '${field}' on kind '${kind}': ${reason.message or reason}"
        else
          (t.check.__verifyProjection or t.check) seen
          || throw "gen-schema: ref field '${field}' on kind '${kind}': not of type `${t.name or "?"}'";
      go =
        t: declared: held: v:
        let
          et = elemTypeOf t;
          here = held && builtins.all (d: asked d (withMembers member t v)) declared;
          inner = go et (map elemTypeOf declared) here;
        in
        if isRefLeaf t || et == null then
          if v ? __reference && !(v ? id_hash) then (if here then marked (member v) else null) else v
        else if isNullOr t then
          inner v
        else if isAttrsOf t then
          if builtins.isAttrs v then builtins.mapAttrs (_: inner) v else v
        else if builtins.isList v then
          map inner v
        else
          v;
    in
    if redeclared || asks type then
      go type (
        [
          type
          option.type
        ]
        ++ builtins.concatMap (o: if o.declaration ? type then [ o.declaration.type ] else [ ]) (
          option.overridden or [ ]
        )
      ) true
    else
      v: v;
}
