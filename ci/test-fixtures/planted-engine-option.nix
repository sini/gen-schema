# The planted gen-merge `introspect-names` (./tests) and `schema-module-namespace` (./tests-error.nix)
# read: gen-merge as the ci lock holds it, publishing one more top-level engine name, `_planted`, and
# one more option under `_module`, `planted`, with gen-schema built over it. Names gen-schema has never
# seen, so a hand-spelled list or filter misses them and one read off gen-merge's publications does
# not. The plant moves the publications only, not what an evaluation serves, so a cell reads where
# gen-schema consults the names: the kind set, the refusal's list, a kind's open paths.
{
  genMerge,
  genGraph,
  genAlgebra,
  genIdentity,
  prelude,
}:
let
  sorted = builtins.sort builtins.lessThan;
  merge = genMerge // {
    engineOptionNames = genMerge.engineOptionNames // {
      submodule = sorted (genMerge.engineOptionNames.submodule ++ [ "_planted" ]);
    };
    engineModuleOptionNames = sorted (genMerge.engineModuleOptionNames ++ [ "planted" ]);
  };
  schema = import ../../lib {
    inherit prelude merge;
    graph = genGraph;
    algebra = genAlgebra;
    identity = genIdentity;
  };
  # The schema of a tree declaring `host`, with `extra` written under its `config`.
  schemaWith =
    extra:
    (merge.evalModuleTree { } [
      {
        options.schema = schema.mkSchemaOption { };
        config.schema.host.options.addr = merge.mkOption { type = merge.types.str; };
      }
      { config.schema = extra; }
    ]).config.schema;
in
{
  inherit merge;
  kindsWith = extra: (schemaWith extra)._kindNames;
  # The open content paths of kind `host` with `extra` merged into its declaration.
  hostSealedWith = extra: builtins.attrNames (schemaWith { host = extra; }).host.__sealed;
}
