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

  # The engine's own `_module` keys as `lib/entry-type.nix` reads them off a given gen-merge. Every
  # formal but `prelude` and `merge` throws, so the reading is shown to consult nothing else.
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
  plantedKinds =
    let
      kinds = planted.kindsWith { _planted.x = 1; };
    in
    builtins.tryEval (builtins.deepSeq kinds kinds);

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
  # The `_module` keys gen-schema admits are gen-merge's publication, at the ci lock's gen-merge.
  flake.tests.introspect-names.test-engine-module-keys-are-gen-merge-s = {
    expr = (entryTypeOver genMerge).engineModuleKeys;
    expected = [
      "args"
      "check"
      "freeformType"
      "specialArgs"
    ];
  };
  # An option gen-merge starts publishing under `_module` is picked up without a gen-schema edit.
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
  # A top-level name gen-merge starts publishing is the engine's at every filter: never a kind, never
  # refused as a reserved one, and never a kind's open content. `_y`, unpublished, is the control.
  flake.tests.introspect-names.test-a-planted-engine-name-is-the-engine-s = {
    expr = {
      kinds = plantedKinds;
      open = planted.hostSealedWith { config._planted = 1; };
      control = planted.hostSealedWith { config._y = 1; };
    };
    expected = {
      kinds = {
        success = true;
        value = [ "host" ];
      };
      open = [ ];
      control = [ "open.config._y" ];
    };
  };
  # The negative: the literal test these filters used before (`n != "_module"`) reads the planted
  # name as no engine name, so it would enumerate or refuse it as a kind, where the published one
  # does not. The mutant runs that revert each filter to it are the build's evidence that the cell
  # above reds.
  flake.tests.introspect-names.test-the-literal-filter-misses-a-planted-engine-name = {
    expr = {
      published = (entryTypeOver planted.merge).isEngineName "_planted";
      literal = !("_planted" != "_module");
    };
    expected = {
      published = true;
      literal = false;
    };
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
