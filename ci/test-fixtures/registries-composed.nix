# Two registries put together, and two mixed by hand: the programs that the README section "Putting two registries
# together" speaks of, for both planes. `ways' and `foreign' take the name of `theirs.b': "a" makes it a second member
# of the saved identity, anything else does not.
{
  lib,
  genSchema,
  genMerge,
}:
let
  inherit (genSchema)
    evalSchema
    mkInstanceRegistry
    declarationOf
    schemaFn
    ;
  inherit (genMerge) mkOption evalModuleTree;
  t = genMerge.types;
  engines = {
    gen = modules: evalModuleTree { } modules;
    nixpkgs = modules: lib.evalModules { inherit modules; };
  };
  str =
    default:
    mkOption {
      type = t.str;
      inherit default;
      identity = false;
    };
  kinds = evalSchema { } [
    {
      config.schema = {
        host.options = {
          tag = str "-";
          addr = str "-";
        };
        service.options.host = mkOption { type = declarationOf "host"; };
      };
    }
  ];
  yes = {
    check = _: true;
    message = "yes";
  };
  strict.refinements.tag = [ yes ];
  lazy.refinements.tag = [ (yes // { lazy = true; }) ];
  saved = kind: name: {
    __reference = 1;
    inherit kind;
    fields = { inherit name; };
  };

  ours = {
    a.tag = "ours a";
    b.tag = "ours b";
  };
  theirs = second: {
    a = {
      name = "q";
      tag = "theirs a";
    };
    b = {
      name = second;
      tag = "theirs b";
    };
  };

  # one registry of hosts from several definitions
  made =
    engine: args: definitions:
    engines.${engine} (
      [ { options.hosts = mkInstanceRegistry args kinds.host; } ]
      ++ map (hosts: { config.hosts = hosts; }) definitions
    );
  hostsOf =
    engine: args: definitions:
    (made engine args definitions).config.hosts;
  # what a saved `a' loads from the set `members'
  load =
    engine: members:
    (engines.${engine} [
      {
        options.services = mkInstanceRegistry { refs.host = members; } kinds.service;
        config.services.web.host = saved "host" "a";
      }
    ]).config.services.web.host.tag;

  mixed =
    engine: args: second:
    hostsOf engine args [ ours ] // removeAttrs (hostsOf engine args [ (theirs second) ]) [ "a" ];

  ways = engine: second: {
    overlay = hostsOf engine strict [ (ours // removeAttrs (theirs second) [ "a" ]) ];
    two-modules = hostsOf engine strict [
      { inherit (ours) a; }
      (removeAttrs (theirs second) [ "a" ])
    ];
    force = hostsOf engine strict [
      ours
      { b = genMerge.mkForce (theirs second).b; }
    ];
    definitions =
      (engines.${engine} [
        { options.hosts = mkInstanceRegistry strict kinds.host; }
        (import ./registries-composed-definitions.nix {
          inherit genMerge;
          left = made engine strict [ ours ];
          right = made engine strict [ (theirs second) ];
        })
      ]).config.hosts;
    # definitions that were written under a property come back plain
    definitions-of-properties =
      (engines.${engine} [
        { options.hosts = mkInstanceRegistry strict kinds.host; }
        (import ./registries-composed-definitions.nix {
          inherit genMerge;
          left = made engine strict [
            (genMerge.mkMerge [
              { inherit (ours) a; }
              (genMerge.mkIf true { inherit (ours) b; })
            ])
          ];
          right = made engine strict [ (genMerge.mkIf true (theirs second)) ];
        })
      ]).config.hosts;
    lazy-checks-by-hand = mixed engine lazy second;
  };

  # REGISTRIES THAT REFER TO EACH OTHER: the checked `tag' of `theirs.b' is read off the reader of the saved `a'
  foreign =
    how: engine: second:
    let
      args = if how == "lazy-checks" then lazy else strict;
    in
    (engines.${engine} [
      (
        { config, options, ... }:
        {
          options = {
            ours = mkInstanceRegistry args kinds.host;
            theirs = mkInstanceRegistry args kinds.host;
            both = mkInstanceRegistry args kinds.host;
            services = mkInstanceRegistry {
              refs.host =
                let
                  byHand = config.ours // removeAttrs config.theirs [ "a" ];
                in
                {
                  declarations = config.both;
                  definitions = config.both;
                  by-hand = byHand;
                  lazy-checks = byHand;
                  mapped = builtins.mapAttrs (_: h: h) byHand;
                }
                .${how};
            } kinds.service;
          };
          config = {
            ours = {
              a = { };
              b = { };
            };
            theirs = {
              a.name = "q";
              b = {
                name = second;
                tag = config.services.web.host.name;
              };
            };
            services.web.host = saved "host" "a";
            both =
              if how == "definitions" then
                genMerge.mkMerge (
                  map (d: removeAttrs d [ "b" ]) options.ours.definitions
                  ++ map (d: removeAttrs d [ "a" ]) options.theirs.definitions
                )
              else
                {
                  a = { };
                  b = {
                    name = second;
                    tag = config.services.web.host.name;
                  };
                };
          };
        }
      )
    ]).config;

  # ONE MEMBER, BY EVERY PATH to it in a composed registry: a method, a function field, a deferred and a direct reference
  paths =
    engine:
    let
      fleet = evalSchema { } [
        {
          config.schema = {
            host = {
              options = {
                tag = str "-";
                fn = mkOption {
                  type = t.raw;
                  default = x: x;
                  identity = false;
                };
                peer = mkOption {
                  type = t.nullOr (declarationOf "host");
                  default = null;
                };
                up = mkOption {
                  type = t.raw;
                  default = null;
                  identity = false;
                };
              };
              methods.hi = schemaFn {
                description = "d";
                type = t.raw;
                fn =
                  { tag }:
                  v: tag + v;
              };
            };
            user.options.x = mkOption {
              type = t.nullOr (declarationOf "host");
              default = null;
            };
          };
        }
      ];
      cfg =
        (engines.${engine} [
          (
            { config, ... }:
            {
              options.hosts = mkInstanceRegistry (
                strict
                // {
                  refs.peer = {
                    instances = config.hosts;
                    deferred = true;
                  };
                  derive = is: { d.up = is.a; };
                }
              ) fleet.host;
              options.users = mkInstanceRegistry { refs.x = config.hosts; } fleet.user;
              config.users = {
                key.x = "a";
                saved.x = saved "host" "a";
                value.x = config.hosts.a;
              };
            }
          )
          {
            config.hosts = {
              a.tag = "t";
              d = { };
            };
          }
          {
            config.hosts = {
              k.peer = "a";
              s.peer = saved "host" "a";
            };
          }
        ]).config;
    in
    {
      one = cfg.hosts.a;
      held = [
        cfg.users.key.x
        cfg.users.saved.x
        cfg.users.value.x
        cfg.hosts.k.peer
        cfg.hosts.s.peer
        cfg.hosts.d.up
      ];
    };
in
{
  inherit
    engines
    kinds
    strict
    saved
    ours
    theirs
    made
    hostsOf
    load
    mixed
    ways
    foreign
    paths
    ;
}
