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
  # A saved value is compared as data. A string's context does not take part, and an int is
  # filed with the float it equals, -0.0 with 0.0; `==` below decides.
  primitive =
    x:
    let
      t = builtins.typeOf x;
    in
    t == "string" || t == "int" || t == "float" || t == "bool" || t == "null";
  # The identity a member declares, as keys and values.
  keysOf = c: if c._identity.keys != [ ] then c._identity.keys else c._identityKeys;
  identityOf =
    c:
    builtins.listToAttrs (
      map (name: {
        inherit name;
        value = c.${name};
      }) (keysOf c)
    );
  # A field the member declares identity over and does not carry is refused by `id_hash`.
  readIn =
    door: registry: k: f:
    registry.${k}.${f} or (builtins.seq registry.${k}.id_hash (
      throw "${door}: registry member '${k}' declares an identity it does not carry"
    ));
  # The keys of the members of `registry' filed where the identity `want' is, a set of identity keys and values. Every
  # member that holds exactly `want' is among them.
  filing =
    door: registry:
    let
      fileAs =
        x:
        builtins.unsafeDiscardStringContext (
          builtins.toJSON (if builtins.isInt x || builtins.isFloat x then x + 0.0 else x)
        );
      # A member blocks a load only where it cannot be ruled out. Members are filed by name, then by
      # key set, then by one identity value at a time, each step a lazy index inside the one before:
      # a member is read no further than the first step at which it differs, and a reference costs no
      # scan. Indexes are built at the first saved reference.
      read = readIn door registry;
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
          builtins.groupBy (k: builtins.toJSON (builtins.sort builtins.lessThan (keysOf registry.${k}))) ks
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
    in
    candidates;
  # The keys of the members that hold exactly `want'. `==' decides, on the wanted values and each member's own: an int is
  # filed with the float it equals, and unequal numbers can share it.
  matching =
    door: registry:
    let
      file = filing door registry;
      value = readIn door registry;
    in
    want:
    builtins.filter (k: builtins.all (f: value k f == want.${f}) (builtins.attrNames want)) (file want);
  namesOf = registry: builtins.hashString "sha256" (builtins.toJSON (builtins.attrNames registry));
  # The members as a registry hands them out. `listToAttrs' files each under the source position of its `value', which an
  # entry that is written into the registry, or rebuilt by `mapAttrs', does not have.
  made =
    names: members:
    builtins.listToAttrs (
      map (name: {
        inherit name;
        value = members.${name};
      }) names
    );
  madePos = builtins.unsafeGetAttrPos "a" (made [ "a" ] { a = null; });

  # `builtins.toJSON' prints a set with a `__toString' as its answer. One value for all.
  unprinted = _: "";
  # WHAT A REGISTRY SAYS OF ITS MEMBERS' IDENTITIES, one value that each of them carries, from the members before their
  # checks: `names', of which entries it speaks, and `matching', the keys of those that hold a wanted identity. It is
  # behind a function, so that printing, comparing or forcing a member whole asks nothing: one registry's value equals
  # itself, and `derive' may do all of that to the members it is given.
  amongOf =
    kind: members:
    let
      answer = {
        names = namesOf members;
        matching = matching "gen-schema: registry of kind '${kind}'" members;
      };
    in
    {
      __toString = unprinted;
      __functor = _: _: answer;
    };
  # What is laid over a member brings no such answer from another registry: the member keeps its own, or has none.
  ownAmong =
    own: patch:
    if patch ? _identity then
      patch
      // {
        _identity =
          if builtins.isAttrs patch._identity then
            builtins.removeAttrs patch._identity [
              "__among"
              "__place"
            ]
            // builtins.intersectAttrs {
              __among = null;
              __place = null;
            } own._identity
          else
            patch._identity;
      }
    else
      patch;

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
      names = namesOf registry;
      scan = matching door registry;
      # A finished member of a registry with strict checks runs them first, and one of them may be what asks here. So the
      # entry whose key is the wanted name is read first, for what its registry says (`__among'), and no other is opened to
      # rule it out. The key is no more than where to ask: the answer is over every member, compared in full. It counts
      # only for the registry that gave it: the bound one has the same keys, and each entry stands where a registry puts
      # it (`made'). An entry of another registry can still stand there, so the one that the answer names is compared
      # again as it is bound. Anywhere else every member is read, and so where the answer is nobody or a name cannot be
      # read, for the member or the refusal that is true of this registry.
      asMade =
        madePos != null
        && builtins.all (k: builtins.unsafeGetAttrPos k registry == madePos) (builtins.attrNames registry);
      find =
        want:
        let
          asked = builtins.tryEval (
            let
              c = registry.${want.name} or { };
              among = c._identity.__among null;
            in
            if
              builtins.isString (want.name or null) && c ? _identity.__among && among.names == names && asMade
            then
              let
                keys = among.matching want;
              in
              if
                keys != [ ] && (builtins.length keys > 1 || identityOf registry.${builtins.head keys} == want)
              then
                keys
              else
                null
            else
              null
          );
        in
        if asked.success && asked.value != null then asked.value else scan want;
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
            keys = find want;
            hit = builtins.head keys;
            what = "the saved reference to ${target} (fields ${builtins.concatStringsSep ", " (builtins.attrNames want)})";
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

  # Whether a type is its containers and references and nothing more. Then it asks nothing that tells a saved
  # reference from its member: both are attribute sets. `bound' is the type the binding rebuilt from the same
  # constructors. A `check' or `verify' that a wrapper replaced (`addCheck', a `//' copy, a meet of several
  # declarations) stands at another place in the source than the constructor's. A foreign container is compared with
  # what its own functor builds, since the binding builds a gen one in its place. Any doubt answers no.
  asksNothing =
    t: bound:
    let
      twin =
        if t ? typeMergeRel then
          bound
        else if (t.functor.payload or null) == null then
          { }
        else
          t.functor.type t.functor.payload;
      same = part: builtins.unsafeGetAttrPos part t == builtins.unsafeGetAttrPos part twin;
    in
    !(t ? __schema)
    && same "check"
    && same "verify"
    && (isRefLeaf t || elemTypeOf t == null || asksNothing (elemTypeOf t) (elemTypeOf bound));

  # A member that a saved reference named is already resolved, and the coercion leaves it as it is: resolving it
  # again would read identity values of members that the reference ruled out. It is told from a member given by value
  # by the source position of one attribute, which no refinement sees. The coercion takes the mark off, so it never
  # leaves the field.
  marked = member: member // { inherit (member) id_hash; };
  mark = builtins.unsafeGetAttrPos "id_hash" (marked {
    id_hash = null;
  });
  isMarked = v: v ? id_hash && mark != null && builtins.unsafeGetAttrPos "id_hash" v == mark;

  # Whether the engine's own fold of a field is its settled value: no definition of it shows a saved reference. This is
  # answered only where asking opens no more than that fold does. One reference is opened by it, and a list and an
  # `attrsOf' open every entry to drop the disabled ones; a lazy set does not, nor does a container open what is inside
  # its entries' own. There, and beside an entry that carries a property, the answer is no.
  writtenOut =
    bound:
    let
      one = t: isRefLeaf t || isNullOr t && one (elemTypeOf t);
      et = elemTypeOf bound;
      entry = v: !(v ? __reference && !(v ? id_hash) || v ? _type);
      shows =
        if one bound then
          entry
        else if et == null || !(one et) || isNullOr bound then
          null
        else if (bound.name or "") == "attrsOf" then
          v: !(builtins.isAttrs v) || builtins.all entry (builtins.attrValues v)
        else if isAttrsOf bound then
          null
        else
          v: !(builtins.isList v) || builtins.all entry v;
    in
    if shows == null then
      _: false
    else
      option: builtins.all (d: shows d.value) option.definitionsWithLocations;

  # The field's type with nothing but its containers and references.
  bare =
    t:
    let
      et = elemTypeOf t;
    in
    if t ? __schema then
      bare t.__schema.baseType
    else if isRefLeaf t || et == null then
      t
    else if isNullOr t then
      merge.types.nullOr (bare et)
    else if (t.name or "") == "lazyAttrsOf" then
      merge.types.lazyAttrsOf (bare et)
    else if isAttrsOf t then
      merge.types.attrsOf (bare et)
    else
      merge.types.listOf (bare et);
  # The engine may hand back a judged value whose attribute sets it rebuilt, and then the mark is gone. `kept' is the
  # same definitions folded by the bare type, which rebuilds none: where `judged' holds an instance, and only there,
  # the instance at the same place in `kept' says whether it was loaded.
  withMarks =
    let
      go =
        t:
        let
          et = elemTypeOf t;
          inner = go et;
        in
        if isRefLeaf t || et == null then
          judged: kept: if judged ? id_hash && isMarked kept then kept else judged
        else if isNullOr t then
          judged: kept: if judged == null then null else inner judged kept
        else if isAttrsOf t then
          judged: kept: builtins.mapAttrs (name: v: inner v kept.${name}) judged
        else
          judged: kept:
          builtins.genList (i: inner (builtins.elemAt judged i) (builtins.elemAt kept i)) (
            builtins.length judged
          );
    in
    go;
in
rec {
  inherit
    isMarked
    bare
    amongOf
    ownAmong
    made
    unprinted
    keyIn
    marked
    asksNothing
    ;
  unmarked = member: member // { inherit (member) id_hash; };

  # THE SETTLED VALUE OF A BOUND FIELD: `option' is the evaluated option, whose type is every declaration's, joined.
  # That type folds and judges the option's own definitions, each saved reference in them already its member. `raw'
  # is the engine's fold of the same definitions as written, by the same type. It answers where a definition still
  # carries a property, which the type refuses, and where the kind's one declaration and the binding's are all there
  # are and ask nothing (`plain'): the coercion then resolves the record. Elsewhere it is not read. `bound' is the kind's bare type, bound.
  settled =
    member: bound: plain:
    let
      asWritten = writtenOut bound;
      place = withMembers member bound;
    in
    option: raw:
    let
      defs = option.definitionsWithLocations;
      members = map (d: d // { value = place d.value; }) defs;
    in
    if
      plain && builtins.length option.declarations == 2
      || builtins.any (d: d.value ? _type) defs
      || asWritten option
    then
      raw
    else
      withMarks bound (merge.mergeDefs option.loc option.type members) (
        let
          folded = merge.mergeDefs option.loc bound members;
          written = (builtins.head members).value;
        in
        # One definition of a set is its own fold, but for an entry under a property. `withMarks' reads entries alone.
        if isAttrsOf bound && builtins.length members == 1 && builtins.isAttrs written then
          builtins.mapAttrs (name: v: if v ? _type then folded.${name} else v) written
        else
          folded
      );

  # The engine's fold of an evaluated option's definitions as written. `value' is what the instance holds: the same,
  # where no saved reference is in it, or where nobody defined the field and the engine refuses it.
  fold =
    bound:
    let
      asWritten = writtenOut bound;
    in
    option: value:
    if option.definitionsWithLocations == [ ] || asWritten option then
      value
    else
      merge.mergeDefs option.loc option.type option.definitionsWithLocations;

  # The settled value as a reader meets it that no coercion follows: every saved reference is its member.
  held =
    member: bound: plain:
    let
      asWritten = writtenOut bound;
      place = withMembers member bound;
      settle = settled member bound plain;
    in
    option: raw: if asWritten option then raw else place (settle option raw);

  # What `derive' returns is no definition, and a member it returns by value nobody judges. A saved reference in it is
  # judged when it is read: at each step down to it, the type of every declaration in `option' is asked of the value
  # with its members in place. `type' is the kind's own, which the coercion walks too. Their join would not do: that
  # of a nixpkgs container answers yes for a declaration that says no, beside an entry that throws. Where
  # the one type there is asks nothing (`plain'), the value is left as it is.
  derived =
    field: kind: member: type: plain: option:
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
    if plain then
      v: v
    else
      go type (
        [ type ]
        ++ builtins.concatMap (o: if o.declaration ? type then [ o.declaration.type ] else [ ]) (
          option.overridden or [ ]
        )
      ) true;
}
