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
  ownAmong,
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
  isLeaf =
    type:
    let
      name = type.name or "";
      ctor = type.functor.name or name;
    in
    if type ? __schema && refinedLib.isRefined type then
      isLeaf type.__schema.baseType
    else
      (type._protoLeafMerge or false) != false && type ? verify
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
        ];
  check =
    loc: option: value:
    let
      type = option.type;
      reason = if type ? verify then type.verify value else null;
    in
    if option ? apply || !(option ? type) then
      value
    else if type.name or "" == "declarationOf" && !(type ? refKind) then
      if !(type.check value) then
        throw "gen-schema: ${merge.showOption loc}: expected a reference"
      else
        type.merge loc [
          {
            file = "<derive>";
            inherit value;
          }
        ]
    else if !(isLeaf type) then
      value
    else if reason != null then
      throw "gen-schema: ${merge.showOption loc}: ${reason}"
    else if
      type ? verify && (!(type ? _checkWitness) || type.check == type._checkWitness)
      || (type.check.__verifyProjection or type.check) value
    then
      value
    else
      throw "gen-schema: ${merge.showOption loc}: not of type `${type.name}'";
  overlay =
    name: instance:
    let
      patch = ownAmong instance (derived.${name} or { });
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
        if resolve ? ${field} then resolve.${field} value else check loc option value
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
  prelude.mapAttrs (name: instance: instance // ownAmong instance (after.${name} or { })) updated
