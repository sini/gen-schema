{
  lib,
  genSchema,
  genMerge,
  genGraph,
  genAlgebra,
  genIdentity,
  prelude,
  ...
}:
let
  inherit (genSchema) mkSchemaOption;

  # The engine's own names, as `lib/entry-type.nix` derives them over a given gen-merge. Every formal
  # but `prelude` and `merge` throws, so the derivation is shown to read nothing else.
  entryTypeOver =
    merge:
    let
      f = ../../lib/entry-type.nix;
    in
    import f (
      builtins.mapAttrs (n: _: throw "engine-owned names read `${n}'") (builtins.functionArgs (import f))
      // {
        inherit prelude merge;
      }
    );
  planted = import ../test-fixtures/planted-engine-option.nix {
    inherit
      genMerge
      genGraph
      genAlgebra
      genIdentity
      prelude
      ;
  };
  eval = genMerge.evalModuleTree { } [
    {
      options.schema = mkSchemaOption { };
      config.schema.host = {
        options.name = genMerge.mkOption { type = genMerge.types.str; };
      };
      config.schema.user = {
        options.userName = genMerge.mkOption { type = genMerge.types.str; };
      };
    }
  ];

  # A kind declared with a leading underscore used to fully evaluate
  # (config.schema._hidden.kind == "_hidden") while silently vanishing from _kindNames
  # and _topology — an absence-collapse. The `_` prefix is reserved by README
  # convention; the fix enforces that reservation by throwing at declaration instead
  # of silently dropping the name from the introspection surfaces.
  reservedEval = genMerge.evalModuleTree { } [
    {
      options.schema = mkSchemaOption { };
      config.schema._hidden = {
        options.secret = genMerge.mkOption { type = genMerge.types.str; };
      };
    }
  ];
  # `_module` is the engine's namespace, never a kind: a schema whose module
  # states a module argument, which every gen-merge child evaluation positioned under a container holds
  # as nixpkgs' does, enumerates its kinds without it.
  moduleArgsEval = genMerge.evalModuleTree { } [
    {
      options.schema = mkSchemaOption { };
      config.schema.host = {
        options.name = genMerge.mkOption { type = genMerge.types.str; };
      };
      config.schema._module.args.q = 1;
    }
  ];
  reservedKindNamesAttempt = builtins.tryEval (
    builtins.deepSeq reservedEval.config.schema._kindNames reservedEval.config.schema._kindNames
  );
in
{
  # Control: an ordinary, unprefixed kind is present in _kindNames.
  flake.tests.introspect-names.test-control-kind-names = {
    expr = eval.config.schema._kindNames;
    expected = [
      "host"
      "user"
    ];
  };
  # The submodule's own declared introspection options must never be mistaken for
  # user kinds, discriminated by their `internal = true` flag (not a name prefix).
  flake.tests.introspect-names.test-internal-fields-excluded-from-kindNames = {
    expr = builtins.all (n: !(builtins.elem n eval.config.schema._kindNames)) [
      "_kindNames"
      "_topology"
      "_refEdges"
      "_edges"
      "_roots"
      "_leaves"
      "_collectionKeys"
    ];
    expected = true;
  };
  # The `_module` keys gen-schema admits are gen-merge's, read off the locked gen-merge's served
  # option tree, and they are the four nixpkgs' `internalModule` declares.
  flake.tests.introspect-names.test-engine-module-keys-are-derived-from-gen-merge = {
    expr = (entryTypeOver genMerge).engineModuleKeys;
    expected = [
      "args"
      "check"
      "freeformType"
      "specialArgs"
    ];
  };
  # An engine option gen-merge starts serving is picked up without a gen-schema edit.
  flake.tests.introspect-names.test-a-planted-engine-module-option-is-picked-up = {
    expr = (entryTypeOver planted.merge).engineModuleKeys;
    expected = [
      "args"
      "check"
      "freeformType"
      "planted"
      "specialArgs"
    ];
  };
  flake.tests.introspect-names.test-module-args-are-not-a-kind = {
    expr = moduleArgsEval.config.schema._kindNames;
    expected = [ "host" ];
  };
  flake.tests.introspect-names.test-underscore-kind-name-throws = {
    expr = reservedKindNamesAttempt.success;
    expected = false;
  };
}
