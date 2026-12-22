# A kind that declares an option typed by an instance type embeds that type's identity in its kind mark, and so
# in every entity `id_hash` of the kind. The instance type states the base module
# arguments it refuses from a caller, the stated set enters the type's mint, so the mark and the ids of an
# embedding kind moved once at that landing; a kind embedding no instance type kept its ids. The three
# embedding shapes (direct, `attrsOf`, `mkInstanceRegistry`) and the control are read here against the digests
# they had before the set existed.
{
  genSchema,
  genMerge,
  ...
}:
let
  inherit (genSchema) evalSchema mkInstanceType mkInstanceRegistry;
  T = genMerge.types;
  user =
    (evalSchema { } [ { config.schema.user.options.uname = genMerge.mkOption { type = T.str; }; } ])
    .user;
  kinds = evalSchema { } [
    {
      config.schema.host = {
        options.addr = genMerge.mkOption { type = T.str; };
        options.owner = genMerge.mkOption {
          type = mkInstanceType { } user;
          default.uname = "u";
        };
      };
      config.schema.farm = {
        options.addr = genMerge.mkOption { type = T.str; };
        options.users = genMerge.mkOption {
          type = T.attrsOf (mkInstanceType { } user);
          default = { };
        };
      };
      config.schema.site = {
        options.addr = genMerge.mkOption { type = T.str; };
        options.users = mkInstanceRegistry { } user;
      };
      config.schema.ctl.options.addr = genMerge.mkOption { type = T.str; };
    }
  ];
  idOf =
    k:
    (genMerge.evalModuleTree { } [
      {
        options.x = genMerge.mkOption {
          type = mkInstanceType { } k;
          default = { };
        };
        config.x.addr = "10.0.1.2";
      }
    ]).config.x.id_hash;
  read =
    builtins.mapAttrs
      (_: k: {
        mark = k.__mint.minted;
        id = idOf k;
      })
      {
        inherit (kinds)
          host
          farm
          site
          ctl
          ;
      };
  # before the instance type stated a set (gen-merge parity-sweep 39dde1e, gen-schema 0e14b56)
  before = {
    host = {
      mark = "schemakind:38618acfd494012a4f39d06111423effd8f6cb6bff5dced2a0cfd1985e42cde4";
      id = "host:4a16b56d3e592ce868b387a644523e928cc446f6eee673041d6a3d9041bd9673";
    };
    farm = {
      mark = "schemakind:e4c06d7bcd7e243138fd4fafc4405b463b6a5819926af53b745805b538a82197";
      id = "farm:ff1fd3297671d1e49541473ae68caa83d17518c84fba53bd5a76c16983bc2b11";
    };
    site = {
      mark = "schemakind:c681356b33a707d4daef883df091a097957b2fa3b8efbc1c8f6245bb02726a39";
      id = "site:5c282668c9f807858fd80454ae716be6fb1f2782bad636c2d8ed7516a8f927d6";
    };
    ctl = {
      mark = "schemakind:3f5b55373a1a2b2d7bf0e7d48cb70a9ca8c2029b1c28db33a283607ba937c057";
      id = "ctl:8a14574ebb5fce5b8a03633a1b9d0d320794a261aa3510bd415d9a229d038158";
    };
  };
in
{
  flake.tests.instance-embedding-identity = {
    test-an-embedding-kind-moved-and-the-control-did-not = {
      expr = builtins.mapAttrs (n: r: {
        mark = r.mark != before.${n}.mark;
        id = r.id != before.${n}.id;
      }) read;
      expected = {
        host = {
          mark = true;
          id = true;
        };
        farm = {
          mark = true;
          id = true;
        };
        site = {
          mark = true;
          id = true;
        };
        ctl = {
          mark = false;
          id = false;
        };
      };
    };
    # re-pinned when the instance type came to mint over its construction, so each kind reads the
    # embedded kind's mark; the control is unmoved
    test-the-embedding-kinds-read-their-pinned-digests = {
      expr = read;
      expected = {
        host = {
          mark = "schemakind:6c0807b724cec3515cc1187b80ab50094e64d4081f385e69dd84d4320cb84912";
          id = "host:6df8d75cd76a46862825190348c8f5951f110e054d7ed8b76c7db1bd2328651b";
        };
        farm = {
          mark = "schemakind:9661d6b4839a28c5c52b572343a978af855a63eda462c62f51550a07068ed736";
          id = "farm:ab16c8f0efe68ebe2dcc7496c280239445837c85990a000de494c63a103265bb";
        };
        site = {
          mark = "schemakind:bfbbb431a36869999819b692da6a1a7803b2f070072339a675cdba4bfaa89953";
          id = "site:62fac7f9e8054895c222a05709eb653be5363fe95f93e526542aab99c4e4abf7";
        };
        inherit (before) ctl;
      };
    };
  };
}
