{
  lib,
  genSchema,
  genMerge,
  ...
}:
let
  inherit (genSchema)
    evalSchema
    mkSchemaOption
    mkInstanceRegistry
    mkCodec
    schemaFn
    ;

  schema =
    evalSchema
      {
        schemaOption = mkSchemaOption {
          collections.tags = {
            default = [ ];
          };
        };
      }
      [
        {
          config.schema.host = {
            options.addr = genMerge.mkOption { type = genMerge.types.str; };
            options.role = genMerge.mkOption {
              type = genMerge.types.str;
              default = "worker";
            };
            tags = [ "server" ];
            methods.label = schemaFn {
              description = "Label";
              type = genMerge.types.str;
              fn = { name, addr, ... }: "${name}:${addr}";
            };
          };
        }
      ];

  eval = genMerge.evalModuleTree { } [
    {
      options.hosts = mkInstanceRegistry { } schema.host;
      config.hosts.igloo = {
        addr = "10.0.1.1";
        role = "web";
      };
      config.hosts.yurt = {
        addr = "10.0.1.2";
      };
    }
  ];

  codec = mkCodec {
    excludeFields = [ "tags" ];
  } schema.host;

  encoded = codec.encode eval.config.hosts.igloo;
  encodedYurt = codec.encode eval.config.hosts.yurt;
  allEncoded = codec.encodeAll eval.config.hosts;
  decoded = codec.decode {
    addr = "10.0.1.1";
    role = "web";
  };
  decodedExtra = codec.decode {
    addr = "10.0.1.1";
    role = "web";
    unknown = "dropped";
  };

  jsonStr = codec.json.serialize eval.config.hosts.igloo;
  roundTripped = codec.json.deserialize jsonStr;
  allJson = codec.json.serializeAll eval.config.hosts;
  allRoundTripped = codec.json.deserializeAll allJson;
in
{
  flake.tests.codec-basic = {
    test-author-name-round-trip = {
      expr =
        let
          load =
            hosts:
            (genMerge.evalModuleTree { } [
              {
                options.hosts = mkInstanceRegistry { } schema.host;
                config.hosts = hosts;
              }
            ]).config.hosts;
          before = load {
            a = {
              name = "authored";
              addr = "A";
            };
          };
          after = load (codec.decodeAll (codec.encodeAll before));
        in
        [
          after.a.name
          (before.a.id_hash == after.a.id_hash)
        ];
      expected = [
        "authored"
        true
      ];
    };
    # An exclusion of `name` holds in both directions, whichever way it is written.
    test-excluded-name-is-not-kept = {
      expr =
        map
          (
            o:
            let
              c = mkCodec o schema.host;
              a = {
                name = "authored";
                addr = "A";
              };
            in
            [
              (c.encodeAll { inherit a; }).a
              (c.decodeAll { inherit a; }).a
            ]
          )
          [
            { excludeFields = [ "name" ]; }
            { fields.name.exclude = true; }
          ];
      expected =
        let
          row = [
            { addr = "A"; }
            { addr = "A"; }
          ];
        in
        [
          row
          row
        ];
    };
    test-encode-has-user-fields = {
      expr = encoded;
      expected = {
        addr = "10.0.1.1";
        role = "web";
      };
    };
    test-encode-strips-name = {
      expr = encoded ? name;
      expected = false;
    };
    test-encode-strips-id-hash = {
      expr = encoded ? id_hash;
      expected = false;
    };
    test-encode-strips-methods = {
      expr = encoded ? label;
      expected = false;
    };
    test-encode-strips-collections = {
      expr = encoded ? tags;
      expected = false;
    };
    test-encode-includes-defaults = {
      expr = encodedYurt.role;
      expected = "worker";
    };
    test-encode-all = {
      expr = builtins.attrNames allEncoded;
      expected = [
        "igloo"
        "yurt"
      ];
    };
    test-encode-all-values = {
      expr = allEncoded.igloo;
      expected = {
        addr = "10.0.1.1";
        role = "web";
      };
    };
    test-decode-passthrough = {
      expr = decoded;
      expected = {
        addr = "10.0.1.1";
        role = "web";
      };
    };
    test-decode-drops-unknown = {
      expr = decodedExtra;
      expected = {
        addr = "10.0.1.1";
        role = "web";
      };
    };
    test-json-serialize = {
      expr = builtins.fromJSON jsonStr;
      expected = {
        addr = "10.0.1.1";
        role = "web";
      };
    };
    test-json-roundtrip = {
      expr = roundTripped;
      expected = {
        addr = "10.0.1.1";
        role = "web";
      };
    };
    test-json-serialize-all = {
      expr = builtins.fromJSON allJson;
      expected = {
        igloo = {
          addr = "10.0.1.1";
          role = "web";
        };
        yurt = {
          addr = "10.0.1.2";
          role = "worker";
        };
      };
    };
    test-json-deserialize-all = {
      expr = allRoundTripped;
      expected = {
        igloo = {
          addr = "10.0.1.1";
          role = "web";
        };
        yurt = {
          addr = "10.0.1.2";
          role = "worker";
        };
      };
    };
    test-serialize-matches-json-convenience = {
      expr =
        let
          jsonFmt = {
            encode = builtins.toJSON;
            decode = builtins.fromJSON;
          };
        in
        codec.serialize jsonFmt eval.config.hosts.igloo;
      expected = jsonStr;
    };
    test-decode-missing-fields = {
      expr = codec.decode { addr = "10.0.1.1"; };
      expected = {
        addr = "10.0.1.1";
      };
    };
  };
}
