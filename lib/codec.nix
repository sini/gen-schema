# Codec — serialize/deserialize kind instances.
#
# mkCodec builds per-field encoders/decoders from schema introspection.
# Built-in internals (name, id_hash) and collection keys (methods, validators,
# parent, kind, mixins, refinements) are excluded automatically, except that the
# registry functions keep a name that differs from its key. Additional
# fields can be excluded via excludeFields. Remaining fields get identity
# transforms unless overridden via the fields spec or types registry.
{
  prelude,
  isSchemaKind,
}:
let
  # Does value v structurally inhabit type t? Used ONLY for codec either/oneOf branch
  # selection. nixpkgs `t.check` was `v -> bool`, but the gen stack splits this: gen-types
  # leaf checkers expose `verify` (v -> null|err) with a CURRIED `check`, while gen-merge
  # structural types (listOf/attrsOf/submodule) carry no scalar predicate at all — so a raw
  # `t.check v` no longer discriminates. This walks the structural shape instead.
  inhabits =
    t: v:
    let
      tn = t.name or "";
    in
    if t ? verify then
      t.verify v == null
    else if tn == "listOf" then
      builtins.isList v
    else if tn == "attrsOf" || tn == "lazyAttrsOf" || tn == "submodule" then
      builtins.isAttrs v
    else if tn == "nullOr" then
      (
        let
          et = (t.nestedTypes or { }).elemType or null;
        in
        v == null || (et != null && inhabits et v)
      )
    else if tn == "either" then
      (
        let
          l = (t.nestedTypes or { }).left or null;
          r = (t.nestedTypes or { }).right or null;
        in
        (l != null && inhabits l v) || (r != null && inhabits r v)
      )
    else if t ? check then
      t.check v
    else
      true;

  builtinCollections = [
    "methods"
    "validators"
    "parent"
    "kind"
    "mixins"
    "refinements"
  ];
  builtinInternals = [
    "name"
    "id_hash"
  ];

  json = {
    encode = builtins.toJSON;
    decode = builtins.fromJSON;
  };

  # OPTIONS FIRST, then the kind: `mkCodec { fields?; types?;
  # excludeFields?; } kind`. The options are one closed set, a `prelude.door` refused by name and
  # catchably at `mkCodec opts`'s own WHNF; the kind value is the subject, last.
  mkCodec = prelude.door {
    name = "gen-schema.mkCodec";
    optional = [
      "fields"
      "types"
      "excludeFields"
    ];
  } (o: kindValue: mkCodecCore kindValue o);
  mkCodecCore =
    kindValue:
    {
      fields ? { },
      types ? { },
      excludeFields ? [ ],
    }:
    assert
      isSchemaKind kindValue
      || throw "gen-schema: mkCodec: expected a kind value carrying a mint-backed mark (`__mint.minted`); got an attrset with no mark";
    let
      kind = kindValue.kind;
      kindOptions = kindValue.options;

      allExcluded = builtinInternals ++ builtinCollections ++ excludeFields;

      # Methods are excluded via the shared `internal` marker (set by mkMethodsModule in
      # methods.nix) — the same per-option flag id-hash.nix's isPrimitiveOption reads for
      # the same purpose, so a method is dropped here by the SAME representation renderDocs
      # uses to skip it, not by a separately re-derived name list.
      resolvedFields = builtins.filter (
        n: !(builtins.elem n allExcluded) && !(kindOptions.${n}.internal or false)
      ) (builtins.attrNames kindOptions);

      # Validate fields spec — force evaluation to surface errors early
      _ =
        builtins.deepSeq
          (prelude.mapAttrsToList (
            name: spec:
            if (spec.exclude or false) then
              null
            else if !(builtins.elem name resolvedFields) then
              throw "gen-schema: codec: field '${name}' in fields spec is not a declared option on kind '${kind}'"
            else
              null
          ) fields)
          (
            # A field declared `coerce = true' holds what a registry's hook answers, which no saved reference can
            # promise. Decided from the kind, before an instance or a file is read; `refs' judges the mark.
            builtins.all (
              name:
              !(kindOptions.${name} ? coerce)
              || !(kindValue.refs ? ${name} && kindOptions.${name}.coerce)
              || fields.${name}.exclude or false
              || (fields.${name} or { }) ? encode && fields.${name} ? decode
              || throw "gen-schema: codec: ref field '${name}' on kind '${kind}' is declared `coerce = true', so it holds what a registry's hook answers, and its references are not saved by themselves. Give this field its own encode and decode, or exclude it (README, \"Fields with a hook\")."
            ) resolvedFields
          );

      # Walk a type tree to build encoder/decoder.
      # Handles: ref auto-detect, type-registered codecs, wrapper traversal.
      mkTypeEncoder =
        name: type:
        let
          typeName = type.name or "";
          et = (type.nestedTypes or { }).elemType or null;
        in
        # Ref leaf — always takes priority. A reference is saved automatically only where `name' is the
        # target's whole declared identity: the saved record then holds nothing a bare name did not. Every
        # other target is refused here, by name, before any of its values is read. Encode never reads
        # `id_hash`. Decode checks the record's shape and kind and hands it on; the registry binding
        # resolves it (`instance.nix`).
        if (type.refKind or null) != null then
          let
            door = "gen-schema: codec: ref field '${name}' on kind '${kind}'";
          in
          {
            # What decides without a value of the target decides first: the key set refuses before any value
            # is read, `name' included, and the message names fields, never what they hold.
            encode =
              v:
              let
                keys = if v._identity.keys != [ ] then v._identity.keys else v._identityKeys;
                # `article` is bound on the refusal path only: a file-level binding is a thunk on every load.
                article = t: if builtins.match "[aeiou].*" t != null then "an ${t}" else "a ${t}";
                nameless =
                  got:
                  throw "${door}: the referenced value carries no string 'name' (got ${got}); a reference encodes as its referent's string name";
              in
              if !(builtins.isAttrs v) then
                nameless (article (builtins.typeOf v))
              else if !(v ? _identity && v ? _identityKeys) then
                if v ? name then
                  throw "${door}: the referenced value declares no identity, so nothing says that its name identifies it. Refer to a gen-schema instance, or give this field its own encode and decode."
                else
                  nameless "no 'name'"
              else if keys != [ "name" ] then
                throw "${door}: the ${type.refKind} it refers to is identified by ${builtins.concatStringsSep ", " keys}, and a reference is saved automatically only when `name' is its whole declared identity. Give this field its own encode and decode, naming each value that may be saved (README, \"Saved references\")."
              else if !(builtins.isString (v.name or null)) then
                nameless (if v ? name then article (builtins.typeOf v.name) else "no 'name'")
              else
                {
                  __reference = 1;
                  kind = type.refKind;
                  fields = { inherit (v) name; };
                };
            decode =
              v:
              if
                builtins.isAttrs v
                &&
                  builtins.attrNames v == [
                    "__reference"
                    "fields"
                    "kind"
                  ]
                && v.__reference == 1
                && v.kind == type.refKind
                && builtins.isAttrs v.fields
              then
                v
              else
                throw "${door}: ${
                  if builtins.isString v then "the bare name \"${v}\" is" else "this value is"
                } not a saved reference to ${type.refKind}. A saved reference is { \"__reference\": 1, \"kind\": \"${type.refKind}\", \"fields\": { … } }: save the file again from the original configuration, or, after checking which ${type.refKind} is meant, write that record.";
          }
        # Type-registered codec — direct match
        else if types ? ${typeName} then
          {
            encode = types.${typeName}.encode;
            decode = types.${typeName}.decode or (v: v);
          }
        # nullOr wrapper — recurse into elemType
        else if typeName == "nullOr" && et != null then
          let
            inner = mkTypeEncoder name et;
          in
          {
            encode = v: if v == null then null else inner.encode v;
            decode = v: if v == null then null else inner.decode v;
          }
        # listOf wrapper — map over elemType
        else if typeName == "listOf" && et != null then
          let
            inner = mkTypeEncoder name et;
          in
          {
            encode = v: map inner.encode v;
            decode = v: map inner.decode v;
          }
        # attrsOf / lazyAttrsOf wrapper — mapAttrs over elemType
        else if
          builtins.elem typeName [
            "attrsOf"
            "lazyAttrsOf"
          ]
          && et != null
        then
          let
            inner = mkTypeEncoder name et;
          in
          {
            encode = v: prelude.mapAttrs (_: inner.encode) v;
            decode = v: prelude.mapAttrs (_: inner.decode) v;
          }
        # setOf wrapper — map (setOf is a list at value level)
        else if (type.isSetOf or false) && et != null then
          let
            inner = mkTypeEncoder name et;
          in
          {
            encode = v: map inner.encode v;
            decode = v: map inner.decode v;
          }
        # either / oneOf — check-based dispatch, left-biased
        else if typeName == "either" then
          let
            left = (type.nestedTypes or { }).left or null;
            right = (type.nestedTypes or { }).right or null;
            leftCodec = if left != null then mkTypeEncoder name left else null;
            # Type `t' read from a file beside the branch `o'. A bare string is no saved reference, so where `t' has
            # one it is the text that `o' takes at the same place. Decided where that string is read, so that no
            # neighbour of it is.
            decodeBeside =
              t: o:
              let
                et = (t.nestedTypes or { }).elemType or null;
                inner = decodeBeside et (if o == null then null else (o.nestedTypes or { }).elemType or null);
                whole = (mkTypeEncoder name t).decode;
                tn = t.name or "";
              in
              if (t.refKind or null) != null then
                v:
                if !(builtins.isString v) then
                  whole v
                else if o != null && inhabits o v then
                  (mkTypeEncoder name o).decode v
                else
                  v
              else if et == null || types ? ${tn} then
                whole
              else if tn == "listOf" || t.isSetOf or false then
                map inner
              else if tn == "attrsOf" || tn == "lazyAttrsOf" then
                prelude.mapAttrs (_: inner)
              else if tn == "nullOr" then
                v: if v == null then null else decodeBeside et o v
              else
                whole;
            rightCodec = if right != null then mkTypeEncoder name right else null;
          in
          {
            encode =
              v:
              if left != null && inhabits left v then
                leftCodec.encode v
              else if right != null && inhabits right v then
                rightCodec.encode v
              else
                throw "gen-schema: codec: no matching branch for either/oneOf on field '${name}'";
            decode =
              v:
              if left != null && inhabits left v then
                decodeBeside left right v
              else if right != null && inhabits right v then
                decodeBeside right null v
              else
                v; # decode is lenient
          }
        # No match — identity
        else
          {
            encode = v: v;
            decode = v: v;
          };

      mkFieldCodec =
        name:
        let
          spec = fields.${name} or { };
        in
        if spec ? exclude && spec.exclude then
          null
        else if spec ? encode then
          {
            encode = spec.encode;
            decode = spec.decode or (v: v);
          }
        else if spec ? fields then
          # Recursive: build sub-codec for nested submodule.
          # NOTE: ref auto-detection is NOT applied to sub-fields — only custom
          # encode/decode and exclude. If a sub-field is a ref, provide an explicit encoder.
          let
            subFields = spec.fields;
            subFieldNames = builtins.filter (
              n:
              let
                s = subFields.${n} or { };
              in
              !(s.exclude or false)
            ) (builtins.attrNames subFields);
          in
          {
            encode =
              v:
              prelude.foldl' (
                acc: n:
                let
                  subSpec = subFields.${n} or { };
                  encoder = if subSpec ? encode then subSpec.encode else (x: x);
                in
                if v ? ${n} then acc // { ${n} = encoder v.${n}; } else acc
              ) { } subFieldNames;
            decode =
              v:
              prelude.foldl' (
                acc: n:
                let
                  subSpec = subFields.${n} or { };
                  decoder = if subSpec ? decode then subSpec.decode else (x: x);
                in
                if v ? ${n} then acc // { ${n} = decoder v.${n}; } else acc
              ) { } subFieldNames;
          }
        else
          # Walk the type tree for ref auto-detect, type-registered codecs, and wrappers
          let
            opt = kindOptions.${name} or null;
          in
          if opt != null && opt ? type then
            mkTypeEncoder name opt.type
          else
            {
              encode = v: v;
              decode = v: v;
            };

      fieldCodecs = builtins.listToAttrs (
        builtins.concatMap (
          name:
          let
            fc = mkFieldCodec name;
          in
          if fc == null then
            [ ]
          else
            [
              {
                inherit name;
                value = fc;
              }
            ]
        ) resolvedFields
      );

      activeFields = builtins.attrNames fieldCodecs;

      # `name` has no field codec, so an exclusion of it is read here.
      excludesName = builtins.elem "name" excludeFields || (fields.name.exclude or false);

      # The key restores a default name, so only an override is written: losing it would change the id.
      encode = encoder null;
      encoder =
        key: instance:
        prelude.foldl'
          (
            acc: name:
            if instance ? ${name} then
              acc // { ${name} = fieldCodecs.${name}.encode instance.${name}; }
            else
              acc
          )
          (
            if key != null && !excludesName && (instance.name or key) != key then
              { inherit (instance) name; }
            else
              { }
          )
          activeFields;

      decode = decoder null;
      decoder =
        key: attrs:
        prelude.foldl'
          (
            acc: name:
            if attrs ? ${name} then acc // { ${name} = fieldCodecs.${name}.decode attrs.${name}; } else acc
          )
          (if key != null && !excludesName && attrs ? name then { inherit (attrs) name; } else { })
          activeFields;

      encodeAll = prelude.mapAttrs encoder;
      decodeAll = prelude.mapAttrs decoder;

      serialize = fmt: instance: fmt.encode (encode instance);
      deserialize = fmt: raw: decode (fmt.decode raw);
      serializeAll = fmt: registry: fmt.encode (encodeAll registry);
      deserializeAll = fmt: raw: decodeAll (fmt.decode raw);
    in
    builtins.seq _ {
      inherit
        encode
        decode
        encodeAll
        decodeAll
        serialize
        deserialize
        serializeAll
        deserializeAll
        ;
      json = {
        serialize = serialize json;
        deserialize = deserialize json;
        serializeAll = serializeAll json;
        deserializeAll = deserializeAll json;
      };
    };
in
{
  inherit mkCodec;
}
