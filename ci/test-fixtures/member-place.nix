{
  lib,
  genSchema,
  genMerge,
}:
let
  inherit (genSchema) mkInstanceRegistry declarationOf;
  inherit (genMerge) mkOption;
  t = genMerge.types;
  kinds = genSchema.evalSchema { } [
    {
      config.schema = {
        host.options = {
          tag = mkOption {
            type = t.str;
            identity = false;
            default = "same";
          };
          addr = mkOption {
            type = t.str;
            default = "-";
          };
        };
        node.options.peer = mkOption {
          type = t.nullOr (declarationOf "node");
          default = null;
        };
        custom.options.host = mkOption { type = declarationOf "host"; } // {
          coerce = true;
        };
        link.options.host = mkOption { type = declarationOf "host"; };
      };
    }
  ];
  registry = mkInstanceRegistry { } kinds.host;
  run =
    eval:
    eval [
      (
        { config, ... }:
        let
          bound = members: mkInstanceRegistry { refs.host = members; } kinds.link;
          both = config.prod // {
            staging-web = config.staging.web;
          };
          nodes =
            instances:
            mkInstanceRegistry {
              refs.peer = {
                deferred = true;
                inherit instances;
              };
            } kinds.node;
          after = key: "after-" + config.local.${key}.host.tag;
          saved = {
            __reference = 1;
            kind = "host";
            fields = {
              name = "web";
              addr = "-";
            };
          };
        in
        {
          options = {
            prod = registry;
            staging = registry;
            all = registry;
            hosts = registry;
            twins = registry;
            alias = mkOption { type = t.attrsOf t.raw; };
            plain = mkOption { type = lib.types.anything; };
            twice = mkOption {
              type = genMerge.mkOptionType {
                name = "equal";
                check = _: true;
                merge = lib.options.mergeEqualOption;
              };
            };
            direct = mkOption { type = declarationOf config.prod; };
            immediate = bound config.prod;
            deferred = nodes config.deferred;
            other = nodes config.other;
            hooked = mkInstanceRegistry {
              refs.host = {
                instances = both;
                coerce = default: _: default;
              };
            } kinds.custom;
            mixed = bound both;
            local = bound config.hosts;
            view = bound config.all;
            union = bound (config.prod // config.staging);
            duplicate = bound (config.hosts // { alias = config.hosts.own; });
            ambiguous = bound {
              x = config.prod.web;
              y = config.prod.web;
            };
            distinct = bound config.twins;
          };
          config = {
            prod.web.tag = "prod";
            staging.web.tag = "staging";
            staging.s1.tag = "s1";
            all.s1.tag = config.staging.s1.tag;
            hosts = {
              a = {
                name = "b";
                tag = "a";
              };
              b.tag = "b";
              ordinary.tag = "a";
              own.tag = "own";
              renamed = {
                name = "z";
                tag = "a";
              };
              sibling.name = after "renamed";
              byName.name = after "ordinary";
              byKey.addr = after "ordinary";
              unread.name = throw "sibling name";
              unread.tag = throw "sibling payload";
            };
            prod.other.name = "after-" + config.mixed.api.host.tag;
            twins.web = { };
            all.web = { };
            alias = config.twins;
            plain = config.twins;
            direct = config.staging.web;
            immediate = {
              foreign.host = config.staging.web;
              missing.host = removeAttrs config.prod.web [ "_identity" ];
              absent.host = config.staging.s1;
              saved.host = saved;
              key.host = "web";
            };
            deferred.web = { };
            other.web = { };
            deferred.api.peer = config.other.web;
            deferred.ok.peer = config.deferred.web;
            hooked.api.host = config.staging.web;
            mixed = {
              api.host = config.staging.web;
              prod.host = config.prod.web;
              saved.host = saved;
              key.host = "staging-web";
            };
            local = {
              a.host = config.hosts.a;
              b.host = config.hosts.b;
              ordinary.host = config.hosts.ordinary;
              own.host = config.hosts.own;
              renamed.host = config.hosts.renamed;
              edit.host = config.hosts.own // {
                tag = throw "edited payload";
              };
            };
            view.copy.host = config.staging.s1;
            view.key.host = "s1";
            union.api.host = config.staging.s1;
            duplicate.api.host = config.hosts.own;
            ambiguous.api.host = config.prod.web;
            distinct.api.host = builtins.head (
              builtins.filter (m: m == config.twins.web) (
                lib.unique [
                  config.all.web
                  config.twins.web
                ]
              )
            );
          };
        }
      )
      ({ config, ... }: { config.twice = config.twins.web; })
      ({ config, ... }: { config.twice = config.alias.web; })
    ];
in
{
  gen = run (modules: (genMerge.evalModuleTree { } modules).config);
  nixpkgs = run (modules: (lib.evalModules { inherit modules; }).config);
}
