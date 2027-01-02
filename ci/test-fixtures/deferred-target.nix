{ genSchema, genMerge }:
let
  inherit (genSchema) evalSchema mkInstanceRegistry declarationOf;
  inherit (genMerge) types mkOption evalModuleTree;
  kinds =
    target: hooked:
    evalSchema { } [
      {
        config.schema = {
          a.options.x =
            mkOption {
              type = types.nullOr (declarationOf target);
              default = null;
            }
            // {
              coerce = hooked;
            };
          b.options.tag = mkOption {
            type = types.listOf types.str;
            default = [ "other" ];
          };
        };
      }
    ];
  saved = kind: name: {
    __reference = 1;
    inherit kind;
    fields = { inherit name; };
  };
  read =
    {
      target ? "b",
      deferred ? true,
      # the binding `refs.x = { deferred = true; … }`, which is refused
      old ? false,
      hooked ? false,
      form ? "key",
      key ? "same",
      supply ? null,
      own ? false,
      strict ? false,
    }:
    let
      k = kinds target hooked;
      r =
        (evalModuleTree { } [
          (
            { config, ... }:
            let
              registry =
                if supply != null then
                  supply null
                else if own then
                  config.a
                else
                  config.b;
              binding =
                if deferred then
                  (
                    if old then
                      {
                        instances = registry;
                        deferred = true;
                      }
                    else
                      { }
                  )
                  // (
                    if hooked then
                      {
                        coerce =
                          _: _: _:
                          throw "HOOK RAN";
                      }
                    else
                      { }
                  )
                else
                  registry;
            in
            {
              options.a = mkInstanceRegistry (
                {
                  ${if deferred && !old then "ownRefs" else "refs"}.x = binding;
                  extraModules = [
                    ({ config, ... }: {
                      options.inside = mkOption {
                        type = types.listOf types.str;
                        default = config.x.tag or [ "local" ];
                      };
                    })
                  ];
                }
                // (
                  if strict then
                    {
                      refinements.x = [
                        {
                          check = _: true;
                          message = "ok";
                        }
                      ];
                    }
                  else
                    { }
                )
              ) k.a;
              options.b =
                if target == "a" then
                  mkInstanceRegistry {
                    refs.x = { };
                    extraModules = [
                      {
                        options.tag = mkOption {
                          type = types.listOf types.str;
                          default = [ "other" ];
                        };
                      }
                    ];
                  } k.a
                else
                  mkInstanceRegistry { } k.b;
              config.a = {
                same.x =
                  {
                    inherit key;
                    value = config.b.same;
                    saved = saved target key;
                  }
                  .${form};
                local.name = "renamed";
              };
              config.b = {
                same = { };
                remote = { };
              };
            }
          )
        ]).config.a.same;
    in
    {
      outside = r.x.tag or [ "local" ];
      inside = r.inside;
      name = r.x.name;
    };
in
{
  inherit read;
}
