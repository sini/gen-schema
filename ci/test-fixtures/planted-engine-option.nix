# The planted gen-merge `introspect-names` (./tests) and `schema-module-namespace` (./tests-error.nix)
# read: gen-merge as the ci lock holds it, with one more `_module` option, `planted`, served over a
# submodule that declares nothing, and gen-schema built over it. An engine option gen-schema has
# never seen, so a hand-spelled `_module` key list omits it and a derived one names it. The plant
# reaches the served option tree only, not an evaluation's own `_module` declarations, so a schema
# writing `_module.planted` still takes the undeclared path: the cells read the list, not admission.
{
  genMerge,
  genGraph,
  genAlgebra,
  genIdentity,
  prelude,
}:
let
  merge = genMerge // {
    types = genMerge.types // {
      submodule =
        m:
        let
          t = genMerge.types.submodule m;
        in
        if m == { } then
          t
          // {
            getSubOptions =
              loc:
              let
                s = t.getSubOptions loc;
              in
              s
              // {
                _module = s._module // {
                  planted = { };
                };
              };
          }
        else
          t;
    };
  };
  schema = import ../../lib {
    inherit prelude merge;
    graph = genGraph;
    algebra = genAlgebra;
    identity = genIdentity;
  };
in
{
  inherit merge;
  # The `_kindNames` of a schema declaring `host`, with `extra` written under its `config`.
  kindsWith =
    extra:
    (merge.evalModuleTree { } [
      {
        options.schema = schema.mkSchemaOption { };
        config.schema.host.options.addr = merge.mkOption { type = merge.types.str; };
      }
      { config.schema = extra; }
    ]).config.schema._kindNames;
}
