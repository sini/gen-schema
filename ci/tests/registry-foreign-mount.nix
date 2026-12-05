# A REGISTRY MOUNTED IN NIXPKGS' `lib.evalModules`: the crossings that serve (den-hoag-glzkb).
#
# `mkInstanceRegistry` returns an option DECLARATION (`merge.mkOption { … }`, `_type = "option"`), and
# its type is the record's `.type`. The type carries nixpkgs' option-type protocol, so it mounts in a
# nixpkgs `lib.mkOption`'s `type` slot and serves; the declaration does not carry it, because it is not
# a type. The refusals of a declaration placed in a `type` slot, on both engines, are pinned in
# `ci/tests-error.nix` (`registry-in-a-type-slot`), because `tryEval` discards their messages.
{
  lib,
  genSchema,
  genMerge,
  ...
}:
let
  schema = genSchema.evalSchema { } [
    { config.schema.node.options.addr = genMerge.mkOption { type = genMerge.types.str; }; }
  ];
  reg = genSchema.mkInstanceRegistry { } schema.node;
in
{
  flake.tests.registry-foreign-mount = {
    # The registry's TYPE in a nixpkgs declaration: no `apply` runs, so the registry's pipeline does
    # not; that is the slot's meaning (a type, not a declaration).
    test-registry-type-mounts-in-nixpkgs = {
      expr =
        (lib.evalModules {
          modules = [
            { options.nodes = lib.mkOption { type = reg.type; }; }
            { config.nodes.n1.addr = "10.0.0.1"; }
          ];
        }).config.nodes.n1.addr;
      expected = "10.0.0.1";
    };
    test-a-registry-is-a-declaration-not-a-type = {
      expr = [
        reg._type
        (reg ? deprecationMessage)
        reg.type.deprecationMessage
      ];
      expected = [
        "option"
        false
        null
      ];
    };
  };
}
