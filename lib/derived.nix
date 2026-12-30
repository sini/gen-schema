{
  prelude,
  merge,
  refinedLib,
  kind,
  declaration,
  resolve,
  derived,
  validated,
  checkFields,
  validateInstances,
  kindValue,
  vResult,
  recovery,
  onError,
}:
let
  leafNames = {
    bool = [ "bool" ];
    boolByOr = [ "boolByOr" ];
    int = [
      "int"
      "intBetween"
      "unsignedInt"
      "positiveInt"
      "signedInt8"
      "signedInt16"
      "signedInt32"
      "unsignedInt8"
      "unsignedInt16"
      "unsignedInt32"
    ];
    float = [ "float" ];
    str = [
      "string"
      "str"
    ];
    nonEmptyStr = [ "nonEmptyStr" ];
    singleLineStr = [ "singleLineStr" ];
    separatedString = [ "separatedString" ];
    path = [
      "path"
      "pathLike"
    ];
    package = [ "package" ];
    fileset = [ "fileset" ];
    attrs = [ "attrs" ];
    optionDeclaration = [ "optionDeclaration" ];
    optionType = [ "optionType" ];
    luaInline = [ "luaInline" ];
    either = [
      "numberBetween"
      "numberNonnegative"
      "numberPositive"
    ];
    unique = [ "pkgs" ];
  };
  checked =
    loc: r:
    if r.reason == null then r.value else throw "gen-schema: ${merge.showOption loc}: ${r.reason}";
  record =
    loc: options: value:
    if builtins.isAttrs value then
      prelude.mapAttrs (key: check (loc ++ [ key ]) (options.${key} or null)) value
    else
      throw "gen-schema: expected a record at ${merge.showOption loc}";
  check =
    loc: option: value:
    if option ? apply then
      value
    else if option ? type then
      checked loc (judge loc option.type value)
    else if builtins.isAttrs option then
      record loc option value
    else
      value;
  # The two fields let a union choose on the head without entering the children.
  judge =
    loc: type: value:
    let
      name = type.name or "";
      ctor = type.functor.name or name;
      element = merge.importedCarried "element" type;
      ok = {
        reason = null;
        inherit value;
      };
      invalid = {
        reason = "not of type `${name}'";
      };
      admit = type.check.__verifyProjection or type.check;
      valid = if type ? verify then type.verify value else null;
      leaf =
        if valid != null then
          { reason = valid; }
        else if type ? verify && (!(type ? _checkWitness) || type.check == type._checkWitness) then
          ok
        else if admit value then
          ok
        else
          invalid;
      child = at: v: checked at (judge at element v);
      descend =
        result:
        if !(admit value) then
          invalid
        else
          {
            reason = valid;
            value = result;
          };
      choose =
        choices:
        if choices == [ ] then
          invalid
        else
          let
            trial = judge loc (builtins.head choices) value;
          in
          if trial.reason == null then trial else choose (builtins.tail choices);
    in
    if type ? refKind then
      if builtins.isString value || builtins.isAttrs value then ok else invalid
    else if name == "declarationOf" && ctor == name then
      if admit value then
        {
          reason = null;
          value = type.merge loc [
            {
              file = "<derive>";
              inherit value;
            }
          ];
        }
      else
        invalid
    else if name == "coercedTo" && ctor == name && type ? nestedTypes.finalType then
      judge loc type.nestedTypes.finalType value
    else if name == "unique" && ctor == name && element != null then
      judge loc element value
    else if name == "nullOr" && ctor == name && element != null then
      if value == null then ok else judge loc element value
    else if name == "either" && ctor == name && type ? nestedTypes.left && type ? nestedTypes.right then
      choose (merge.importedCarried "alternatives" type)
    else if name == "submodule" && ctor == name && type ? getSubOptions then
      if builtins.isAttrs value then
        {
          reason = null;
          value = record loc (type.getSubOptions loc) value;
        }
      else
        invalid
    else if (name == "listOf" && ctor == name || type.isSetOf or false) && element != null then
      descend (prelude.imap0 (i: child (loc ++ [ (toString i) ])) value)
    else if
      builtins.elem name [
        "attrsOf"
        "lazyAttrsOf"
      ]
      && ctor == "attrsWith"
      && element != null
    then
      descend (builtins.mapAttrs (k: child (loc ++ [ k ])) value)
    else if type ? __schema && refinedLib.isRefined type then
      let
        base = judge loc type.__schema.baseType value;
        failure = prelude.findFirst (r: !(r.check base.value)) null type.__schema.refinements;
      in
      if base.reason != null then
        base
      else if failure == null then
        base
      else
        { reason = failure.message; }
    else if
      type._protoLeafMerge or false && type ? verify
      || builtins.elem name (leafNames.${ctor} or [ ])
      || ctor == "enum" && (type.functor.payload or { }) ? values
      || ctor == "strMatching" && prelude.hasPrefix "strMatching " name
      ||
        prelude.hasPrefix "passwdEntry " name
        && builtins.elem ctor [
          "str"
          "nonEmptyStr"
          "strMatching"
          "singleLineStr"
          "separatedString"
        ]
    then
      leaf
    else
      ok;
  overlay =
    name: instance:
    let
      patch = derived.${name} or { };
      typed = prelude.mapAttrs (
        field: value:
        let
          loc = [
            "derive"
            kind
            name
            field
          ];
          option = declaration field;
        in
        if resolve ? ${field} then
          resolve.${field} (check loc (removeAttrs option [ "apply" ]) value)
        else
          check loc option value
      ) patch;
    in
    if patch == { } then instance else instance // (checkFields name typed);
  updated = prelude.mapAttrs overlay validated;
  changed = prelude.filterAttrs (n: _: (derived.${n} or { }) != { }) updated;
  outcome = validateInstances kindValue changed;
  # Recovery can clear an input failure that the overlay then introduces again.
  repaired = prelude.filterAttrs (n: _: (recovery.${n} or { }) != { }) (
    builtins.intersectAttrs changed validated
  );
  stillFailing = (validateInstances kindValue repaired).left or [ ];
  failures = builtins.filter (
    f:
    vResult == null
    || !(builtins.elem f vResult)
    || (repaired ? ${f.name} && !(builtins.elem f stillFailing))
  ) (outcome.left or [ ]);
  after = onError failures;
in
if kindValue.validators or [ ] == [ ] || failures == [ ] then
  updated
else
  prelude.mapAttrs (name: instance: instance // (after.${name} or { })) updated
