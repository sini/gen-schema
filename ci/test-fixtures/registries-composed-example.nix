# `genSchema' and `genMerge' are the `lib' of the two flakes.
{ genSchema, genMerge }:
let
  kinds = genSchema.evalSchema { } [
    {
      config.schema = {
        host.options.tag = genMerge.mkOption {
          type = genMerge.types.str;
          identity = false;
        };
        service.options.host = genMerge.mkOption { type = genSchema.declarationOf "host"; };
      };
    }
  ];
  strict.refinements.tag = [
    {
      check = tag: tag != "";
      message = "a host needs a tag";
    }
  ];

  # two sets of DECLARATIONS, each a plain set
  ours = {
    a.tag = "ours a";
    b.tag = "ours b";
  };
  theirs = {
    a = {
      name = "q";
      tag = "theirs a";
    };
    b = {
      name = "a";
      tag = "theirs b";
    };
  };

  fleet = genMerge.evalModuleTree { } [
    (
      { config, ... }:
      {
        options.hosts = genSchema.mkInstanceRegistry strict kinds.host;
        options.services = genSchema.mkInstanceRegistry { refs.host = config.hosts; } kinds.service;

        # ours, with `b' taken from theirs
        config.hosts = ours // removeAttrs theirs [ "a" ];

        config.services.web.host = {
          __reference = 1;
          kind = "host";
          fields.name = "a";
        };
      }
    )
  ];
in
# Refused: `a' and `b' are both named `a'. Give `theirs.b' another name, and this is "ours a".
fleet.config.services.web.host.tag
