{
  lib,
  genSchema,
  genMerge,
  ...
}:
let
  schema = genSchema.evalSchema { } [
    {
      config.schema.host = {
        options.addr = genMerge.mkOption { type = genMerge.types.str; };
      };
    }
  ];

  eval = genMerge.evalModuleTree { } [
    {
      options.hosts = genSchema.mkInstanceRegistry {
        extraModules = [
          {
            options.computed = genMerge.mkOption {
              type = genMerge.types.str;
              internal = true;
            };
            options.rank = genMerge.mkOption { type = genMerge.types.int; };
          }
        ];
        derive = _instances: {
          igloo = {
            computed = "from-derive";
            rank = 5;
          };
        };
      } schema.host;
      config.hosts.igloo = {
        addr = "10.0.1.1";
        computed = "from-instance";
        rank = 1;
      };
    }
  ];
in
{
  flake.tests."derive-priority" = {
    test-derive-wins = {
      expr = eval.config.hosts.igloo.computed;
      expected = "from-derive";
    };
    test-derived-int-wins = {
      expr = eval.config.hosts.igloo.rank;
      expected = 5;
    };
  };
}
