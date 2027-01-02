# Hoisted `tailImports` in `mkInstanceTypeCore` preserves distinct instance names/args,
# strict/non-strict, extraModules/priorities/imports, caller mode, lazy unread siblings,
# type marks, and denied `specialArgs` (`config`, `options`).
{
  lib,
  genSchema,
  genMerge,
  ...
}:
let
  inherit (genSchema) evalSchema mkInstanceType mkInstanceRegistry;
  inherit (genMerge) mkOption evalModuleTree;

  schema =
    evalSchema
      {
        specialArgs = {
          env = "prod";
        };
      }
      [
        {
          config.schema.host = {
            imports = [
              (
                { env, ... }:
                {
                  options.env = mkOption {
                    type = genMerge.types.str;
                    default = env;
                  };
                }
              )
            ];
            options.addr = mkOption { type = genMerge.types.str; };
          };
        }
      ];

  extraSub = {
    options.role = mkOption {
      type = genMerge.types.str;
      default = "worker";
    };
  };

  extraMod = {
    imports = [ extraSub ];
    options.tag = mkOption {
      type = genMerge.types.str;
      default = "base";
    };
  };

  callerNameMod =
    { name, ... }:
    {
      options.name = mkOption {
        type = genMerge.types.str;
        default = name;
      };
    };

  mkReg =
    opts: defs:
    evalModuleTree { } [
      { options.hosts = mkInstanceRegistry opts schema.host; }
      { hosts = defs; }
    ];

  strictReg =
    mkReg
      {
        strict = true;
        specialArgs = {
          env = "staging";
        };
        extraModules = [ extraMod ];
      }
      {
        h1 = {
          addr = "10.0.0.1";
          tag = lib.mkOverride 50 "high-prio";
          role = "leader";
        };
        h2 = {
          addr = "10.0.0.2";
          tag = "normal";
        };
      };

  nonStrictReg =
    mkReg
      {
        strict = false;
        specialArgs = {
          env = "dev";
        };
      }
      {
        h1 = {
          addr = "10.0.1.1";
          extraFreeform = "kept";
        };
        h2 = {
          addr = throw "poison-unread-sibling";
        };
      };

  callerReg =
    mkReg
      {
        nameOption = "caller";
        specialArgs = {
          env = "prod";
        };
        extraModules = [ callerNameMod ];
      }
      {
        alpha.addr = "10.0.2.1";
        beta.addr = "10.0.2.2";
      };

  strictType = mkInstanceType { strict = true; } schema.host;
  nonStrictType = mkInstanceType { strict = false; } schema.host;
  strictBad = evalModuleTree { } [
    {
      options.hosts = mkInstanceRegistry {
        strict = true;
        specialArgs = {
          env = "prod";
        };
      } schema.host;
    }
    {
      hosts.h1 = {
        addr = "10.0.0.1";
        unknownKey = 1;
      };
    }
  ];

  deniedConfig = builtins.tryEval (
    builtins.deepSeq (mkInstanceType {
      specialArgs = {
        config = { };
      };
    } schema.host) null
  );
  deniedOptions = builtins.tryEval (
    builtins.deepSeq (
      (mkInstanceType {
        specialArgs = {
          options = { };
        };
      } schema.host).merge
        [ "h" ]
        [
          {
            file = "t";
            value = {
              addr = "10.0.0.1";
            };
          }
        ]
    ) null
  );
in
{
  flake.tests.instance-tail-imports-hoist = {
    test-distinct-instances-keep-own-names-args-and-priorities = {
      expr = {
        h1 = {
          inherit (strictReg.config.hosts.h1)
            name
            addr
            env
            tag
            role
            ;
        };
        h2 = {
          inherit (strictReg.config.hosts.h2)
            name
            addr
            env
            tag
            role
            ;
        };
        distinctHashes = strictReg.config.hosts.h1.id_hash != strictReg.config.hosts.h2.id_hash;
      };
      expected = {
        h1 = {
          name = "h1";
          addr = "10.0.0.1";
          env = "staging";
          tag = "high-prio";
          role = "leader";
        };
        h2 = {
          name = "h2";
          addr = "10.0.0.2";
          env = "staging";
          tag = "normal";
          role = "worker";
        };
        distinctHashes = true;
      };
    };

    test-nonstrict-freeform-and-lazy-unread-sibling = {
      expr = {
        inherit (nonStrictReg.config.hosts.h1)
          name
          addr
          env
          extraFreeform
          ;
      };
      expected = {
        name = "h1";
        addr = "10.0.1.1";
        env = "dev";
        extraFreeform = "kept";
      };
    };

    test-strict-rejects-unknown-key-control = {
      expr = (builtins.tryEval (builtins.deepSeq strictBad.config.hosts.h1.addr null)).success;
      expected = false;
    };

    test-caller-mode-binds-distinct-names = {
      expr = {
        a = callerReg.config.hosts.alpha.name;
        b = callerReg.config.hosts.beta.name;
        distinct = callerReg.config.hosts.alpha.id_hash != callerReg.config.hosts.beta.id_hash;
      };
      expected = {
        a = "alpha";
        b = "beta";
        distinct = true;
      };
    };

    test-type-marks-preserved = {
      expr = {
        strictMarked = (strictType.__mint.minted or null) != null;
        nonStrictMarked = (nonStrictType.__mint.minted or null) != null;
      };
      expected = {
        strictMarked = true;
        nonStrictMarked = true;
      };
    };

    test-denied-special-args-refused = {
      expr = {
        configDenied = deniedConfig.success;
        optionsDenied = deniedOptions.success;
      };
      expected = {
        configDenied = false;
        optionsDenied = false;
      };
    };
  };
}
