# First-class mixins (§ Bracha 1990).
# Mixins operate on record-algebra records, not NixOS modules.
{
  prelude,
  record,
}:
let
  # OPTIONS FIRST, then `define`: `mkMixin { requires?; provides?;
  # kinds?; name?; } define`. The optional fields leave for one closed options set, a `prelude.door`
  # refused by name and catchably at `mkMixin opts`'s own WHNF; `define`, the one required field, is
  # the subject and positional, last.
  mkMixin = prelude.door {
    name = "gen-schema.mkMixin";
    optional = [
      "requires"
      "provides"
      "kinds"
      "name"
    ];
  } (o: define: mkMixinCore o define);
  mkMixinCore =
    o: define:
    let
      requires = o.requires or [ ];
      provides = o.provides or [ ];
      kinds = o.kinds or null;
      name = o.name or "anonymous";
    in
    {
      __isMixin = true;
      __direction = "smalltalk";
      inherit
        requires
        provides
        kinds
        name
        ;
      delta = parent: record.fromAttrs (define parent);
    };

  beta =
    mixin:
    assert mixin ? __isMixin;
    if mixin ? members then
      throw "gen-schema.beta: a composed mixin has no Beta direction; apply `beta` to each member that must lose to the fields already there"
    else
      mixin // { __direction = "beta"; };

  # A composition keeps its members and `applyMixin` applies them in turn, so each is held to its own
  # `kinds`, `requires` and direction over the record the earlier ones left. `requires`, `provides`
  # and `kinds` here are a summary of the members' declarations; nothing is checked against them.
  composeMixins =
    mixins:
    let
      computeEffective =
        builtins.foldl'
          (
            acc: m:
            let
              unsatisfied = builtins.filter (r: !(builtins.elem r acc.provided)) m.requires;
            in
            {
              provided = acc.provided ++ m.provides;
              required = acc.required ++ unsatisfied;
            }
          )
          {
            provided = [ ];
            required = [ ];
          }
          mixins;
    in
    {
      __isMixin = true;
      __isComposed = true;
      requires = computeEffective.required;
      provides = computeEffective.provided;
      kinds = builtins.foldl' (
        acc: m:
        if m.kinds == null then
          acc
        else if acc == null then
          m.kinds
        else
          builtins.filter (k: builtins.elem k m.kinds) acc
      ) null mixins;
      name = "composed";
      members = mixins;
    };

  applyMixin =
    mixin: kindRecord: kindName:
    if mixin ? members then
      builtins.foldl' (r: m: applyMixin m r kindName) kindRecord mixin.members
    else if mixin.kinds != null && !(builtins.elem kindName mixin.kinds) then
      throw "gen-schema: mixin '${mixin.name}' constrained to kinds [${builtins.concatStringsSep " " mixin.kinds}], got '${kindName}'"
    else if !(record.satisfies mixin.requires kindRecord) then
      throw "gen-schema: mixin '${mixin.name}' requires [${
        builtins.concatStringsSep " " (builtins.filter (l: !(record.has l kindRecord)) mixin.requires)
      }], which kind '${kindName}' does not have where the mixin is applied"
    # Beta: kind (parent) controls — kind fields take precedence over mixin's
    else if mixin.__direction == "beta" then
      record.combine {
        left = kindRecord;
        right = mixin.delta kindRecord;
      }
    # Smalltalk: mixin (child) wins — mixin fields override kind's
    else
      record.mixin mixin.delta kindRecord;
in
{
  inherit
    mkMixin
    beta
    composeMixins
    applyMixin
    ;
}
