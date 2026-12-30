{
  prelude,
  merge,
  refinedLib,
  kind,
  declarations,
  hasExtras,
  typeRefinements,
  derived,
  validated,
  checkFields,
  validateInstances,
  kindValue,
  vResult,
  onError,
}:
let
  check =
    loc: option: value:
    if option ? type then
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
  strictExtra =
    field:
    let
      o = declarations.${field} or null;
    in
    hasExtras
    && !(typeRefinements ? ${field})
    && o ? type
    && builtins.any (r: !(r.lazy or false)) (refinedLib.getRefinements o.type)
    && !(refinedLib.carriesModuleSet o.type);
  overlay =
    name: instance:
    let
      patch = derived.${name} or { };
      typed = prelude.mapAttrs (field: check [ kind name field ] (declarations.${field} or null)) patch;
      forced = builtins.filter strictExtra (builtins.attrNames patch);
    in
    if patch == { } then
      instance
    else
      builtins.foldl' (out: f: builtins.seq typed.${f} out) (instance // (checkFields name typed)) forced;
  updated = prelude.mapAttrs overlay validated;
  changed = prelude.filterAttrs (n: _: (derived.${n} or { }) != { }) updated;
  outcome = validateInstances kindValue changed;
  failures = builtins.filter (f: vResult == null || !(builtins.elem f vResult)) (outcome.left or [ ]);
  recovery = onError failures;
in
if kindValue.validators or [ ] == [ ] || failures == [ ] then
  updated
else
  prelude.mapAttrs (name: instance: instance // (recovery.${name} or { })) updated
