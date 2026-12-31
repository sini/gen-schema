# A refined type over references, as it is WRITTEN: outside any registry it answers every reader itself, with
# what its refinement rejects as well as with what it accepts. Only a type that a registry has bound leaves
# its judgement to the binding.
#
# Every shape goes through every reader, once with a value the refinement rejects and once with one it
# accepts, and each choice between types has another side that takes the rejected value, so a lost answer
# shows as another value or another branch and not only as a refusal. The answers are pinned from before
# references could be saved (`ci/test-fixtures/refined-reference-as-written-answers.json`); `control' holds
# no reference.
{
  lib,
  genSchema,
  genMerge,
  ...
}:
let
  inherit (genSchema)
    evalSchema
    mkInstanceRegistry
    mkCodec
    declarationOf
    setOf
    refined
    checkRefinements
    ;
  t = genMerge.types;
  n = lib.types;
  opt = type: genMerge.mkOption { inherit type; };
  ref = declarationOf "host";
  only =
    check: type:
    refined type {
      inherit check;
      message = "ONE";
    };
  one = v: builtins.length v == 1;
  lists = type: {
    inherit type;
    rejected = [
      "a"
      "b"
    ];
    accepted = [ "a" ];
    other = t.listOf t.str;
  };
  shapes = {
    listOf = lists (only one (t.listOf ref));
    attrsOf = {
      type = only (v: builtins.length (builtins.attrNames v) == 1) (t.attrsOf ref);
      rejected = {
        x = "a";
        y = "b";
      };
      accepted.x = "a";
      other = t.attrsOf t.str;
    };
    lazyAttrsOf = {
      type = only (v: v ? x) (t.lazyAttrsOf ref);
      rejected.y = "b";
      accepted.x = "a";
      other = t.lazyAttrsOf t.str;
    };
    nullOr = lists (only (v: v == null || one v) (t.nullOr (t.listOf ref)));
    setOf = lists (only one (setOf ref));
    nixpkgs-listOf = lists (only one (n.listOf ref));
    twice = lists (only (_: true) (only one (t.listOf ref)));
    reference = {
      type = only (v: v != "b") ref;
      rejected = "b";
      accepted = "a";
      other = t.str;
    };
    control = lists (only one (t.listOf t.str));
  };

  answer =
    e:
    let
      r = builtins.tryEval (builtins.deepSeq e e);
    in
    if r.success then r.value else "THROWS";
  # the two answers a type gives without being merged
  asked = type: v: {
    check = answer (type.check v);
    verify = if type ? verify then answer (type.verify v == null) else "none";
  };
  option =
    type: x:
    (genMerge.evalModuleTree { } [
      {
        options.x = opt type;
        config = { inherit x; };
      }
    ]).config.x;
  nixpkgsOption =
    type: x:
    (lib.evalModules {
      modules = [
        {
          options.x = lib.mkOption { inherit type; };
          config = { inherit x; };
        }
      ];
    }).config.x;
  convert = to: type: n.coercedTo type (_: "CONVERTED") to;

  readers =
    p: other:
    let
      either = t.either p other;
      kind = evalSchema { } [
        {
          config.schema.host = { };
          config.schema.use.options.x = opt either;
        }
      ];
      codec = mkCodec { } kind.use;
    in
    {
      # asked as a type, on its own and inside another
      itself = asked p;
      either = asked either;
      either-right = asked (t.either other p);
      nixpkgs-either = asked (n.either p other);
      oneOf = asked (
        t.oneOf [
          t.int
          p
        ]
      );
      nullOr = asked (t.nullOr p);
      nixpkgs-nullOr = asked (n.nullOr p);
      uniq = asked (n.uniq p);
      refined = asked (only (_: true) p);
      addCheck = asked (n.addCheck p (_: true));
      intersection = asked (
        t.intersection [
          p
          t.any
        ]
      );
      union = asked (
        t.union [
          p
          t.int
        ]
      );
      tuple = v: asked (t.tuple [ p ]) [ v ];
      struct = v: asked (t.struct "S" { f = p; }) { f = v; };
      checkedListOf = v: asked (t.checkedListOf p) [ v ];
      listOf = v: asked (t.listOf p) [ v ];
      joined = asked (p.typeMerge p.functor);
      coercedTo = v: answer ((convert n.str p).check v);
      # chosen by, in an option
      option-either = v: answer (option either v);
      option-either-right = v: answer (option (t.either other p) v);
      option-nixpkgs-either = v: answer (option (n.either p other) v);
      option-oneOf =
        v:
        answer (
          option (t.oneOf [
            t.int
            p
            other
          ]) v
        );
      option-coercedTo = v: answer (option (convert (t.either t.str other) p) v);
      option-listOf = v: answer (option (t.listOf either) [ v ]);
      option-submodule = v: answer (option (t.submodule { options.f = opt either; }) { f = v; });
      option-functionTo = v: answer (option (n.functionTo either) (_: v) 1);
      nixpkgs-option-either = v: answer (nixpkgsOption (n.either p other) v);
      nixpkgs-option-coercedTo = v: answer (nixpkgsOption (convert (n.either n.str other) p) v);
      nixpkgs-option-listOf =
        v:
        let
          r = answer (nixpkgsOption (n.listOf p) [ v ]);
        in
        if r == "THROWS" then r else "served";
      # the library's own readers
      verifyValue = v: answer (genMerge.verifyValue p v == null);
      mergeDefs =
        v:
        answer (
          genMerge.mergeDefs [ "x" ] either [
            {
              file = "f";
              value = v;
            }
          ]
        );
      checkRefinements = v: answer (map (f: f.message) (checkRefinements "x" p v));
      encode = v: answer (codec.encode { x = v; });
      decode = v: answer (codec.decode { x = v; });
      instance =
        v:
        answer
          (genMerge.evalModuleTree { } [
            {
              options.u = mkInstanceRegistry { } kind.use;
              config.u.a.x = v;
            }
          ]).config.u.a.x;
    };
  answers =
    {
      type,
      rejected,
      accepted,
      other,
    }:
    builtins.mapAttrs (_: read: {
      rejected = read rejected;
      accepted = read accepted;
    }) (readers type other);
  pinned = lib.importJSON ../test-fixtures/refined-reference-as-written-answers.json;
in
{
  flake.tests.refined-reference-as-written =
    lib.mapAttrs' (shape: s: {
      name = "test-${shape}";
      value = {
        expr = answers s;
        expected = pinned.${shape};
      };
    }) shapes
    // {
      # Two declarations as written are met as before: only a join that a registry binds has one judge.
      test-two-declarations-meet =
        let
          pair = v: builtins.length v == 2;
          size =
            types:
            answer (
              builtins.length
                (genMerge.evalModuleTree { } (
                  map (type: { options.x = opt type; }) types
                  ++ [
                    { config.x = [ "a" ]; }
                    { config.x = [ "b" ]; }
                  ]
                )).config.x
            );
          two = only pair (t.listOf ref);
        in
        {
          expr = [
            (size [ two ])
            (size [
              two
              (only pair (t.listOf ref))
            ])
            (size [
              two
              (t.listOf ref)
            ])
          ];
          expected = [
            2
            "THROWS"
            "THROWS"
          ];
        };
    };
}
