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
  check =
    loc: option: value:
    if option ? apply then
      value
    else if option ? type then
      if refinedLib.carriesModuleSet option.type then
        (merge.evalModuleTree { prefix = prelude.init loc; } [
          {
            options.${prelude.last loc} = merge.mkOption { inherit (option) type; };
            config.${prelude.last loc} = value;
          }
        ]).config.${prelude.last loc}
      else
        merge.mergeDefs loc option.type [
          {
            file = "<derive>";
            inherit value;
          }
        ]
    else if builtins.isAttrs option then
      if builtins.isAttrs value then
        prelude.mapAttrs (key: check (loc ++ [ key ]) (option.${key} or null)) value
      else
        throw "gen-schema: expected a record at ${builtins.concatStringsSep "." loc}"
    else
      value;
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
