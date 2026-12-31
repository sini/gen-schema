# One field, declared one to three times: by its kind, or the later declarations by a registry's `extraModules',
# each with a refinement, an `addCheck', both, or neither. Every declaration judges every definition, whichever
# of them stated the condition, and a member given by a saved reference is judged as the same member given by key
# (`saved-reference-table.nix' has the member given by value). What each program serves is pinned from gen-schema
# ceed63cb, before references could be saved (`ci/test-fixtures/saved-reference-declarations-answers.json`), so
# nothing is served that it refused, and nothing refused that it served.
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
    declarationOf
    refined
    ;
  t = genMerge.types;
  n = lib.types;
  ref = declarationOf "host";
  kindOf =
    declarations:
    evalSchema { } (
      [ { config.schema.host = { }; } ] ++ map (d: { config.schema.use = d; }) declarations
    );
  hosts =
    (genMerge.evalModuleTree { } [
      {
        options.r = mkInstanceRegistry { } (kindOf [ ]).host;
        config.r = {
          a = { };
          b = { };
          c = { };
        };
      }
    ]).config.r;
  forms = {
    string = name: name;
    saved = name: {
      __reference = 1;
      kind = "host";
      fields = { inherit name; };
    };
  };

  # A condition reads a member's name, or the key where the reference is written by key. A record has neither, so
  # a condition that saw one would abort the evaluation instead of answering.
  nameOf = x: if builtins.isString x then x else x.name;
  names = v: map nameOf (if builtins.isList v then v else builtins.attrValues v);
  without = name: v: !(builtins.elem name (names v));
  atMostTwo = v: builtins.length (names v) <= 2;
  only =
    check: type:
    refined type {
      inherit check;
      message = "m";
    };

  declared =
    shape:
    let
      many = t.${shape};
      foreign = n.${shape};
    in
    {
      plain = many ref;
      refined-b = only (without "b") (many ref);
      refined-size = only atMostTwo (many ref);
      checked-c = n.addCheck (many ref) (without "c");
      refined-over-checked = only (without "b") (n.addCheck (many ref) (without "c"));
      checked-over-refined = n.addCheck (only (without "b") (many ref)) (without "c");
      replaced-over-refined = only (without "b") (many ref) // {
        check = without "c";
      };
      replaced = many ref // {
        check = without "c";
      };
      nixpkgs-checked = n.addCheck (foreign ref) (without "c");
      refined-twice = only (without "b") (only atMostTwo (many ref));
      refined-entry = many (only (x: nameOf x != "b") ref);
    };
  values = [
    [ "a" ]
    [ "b" ]
    [ "c" ]
    [
      "a"
      "a"
      "a"
    ]
  ];
  shaped =
    shape: form: v:
    if shape == "listOf" then
      map form v
    else
      builtins.listToAttrs (
        lib.imap0 (i: x: {
          name = "k${toString i}";
          value = form x;
        }) v
      );

  # One evaluation per program: a member of the registry for each value in each form.
  declarationsOf =
    shape:
    let
      types = declared shape;
    in
    map (name: {
      options.x = genMerge.mkOption { type = types.${name}; };
    });
  answers =
    kind: later: shape:
    let
      registry =
        (genMerge.evalModuleTree { } [
          {
            options.u = mkInstanceRegistry (
              {
                refs.x = hosts;
              }
              // lib.optionalAttrs (later != [ ]) { extraModules = later; }
            ) kind;
            config.u = builtins.listToAttrs (
              lib.concatMap (
                form:
                lib.imap0 (i: v: {
                  name = "${form}${toString i}";
                  value.x = shaped shape forms.${form} v;
                }) values
              ) (builtins.attrNames forms)
            );
          }
        ]).config.u;
      served =
        name:
        let
          out = names registry.${name}.x;
          r = builtins.tryEval (builtins.deepSeq out out);
        in
        if r.success then "y" else "-";
    in
    builtins.mapAttrs (
      form: _: lib.concatStrings (lib.imap0 (i: _: served "${form}${toString i}") values)
    ) forms;
  kindsOfDeclaration = builtins.attrNames (declared "listOf");
  # "<first> [<second> [<third>]] [extra]" = "<served or refused, for each value>";
  programs =
    shape: first:
    let
      # shared by every program whose later declarations are the registry's
      alone = (kindOf (declarationsOf shape [ first ])).use;
      choices = [
        [ first ]
      ]
      ++ lib.concatMap (
        second:
        [
          [
            first
            second
          ]
        ]
        ++ map (third: [
          first
          second
          third
        ]) kindsOfDeclaration
      ) kindsOfDeclaration;
    in
    builtins.listToAttrs (
      lib.concatMap (
        chosen:
        let
          declarations = declarationsOf shape chosen;
          name = lib.concatStringsSep " " chosen;
        in
        [
          {
            inherit name;
            value = answers (kindOf declarations).use [ ] shape;
          }
          {
            name = "${name} extra";
            value = answers alone (builtins.tail declarations) shape;
          }
        ]
      ) choices
    );
  # Only the programs that serve something are pinned; every other one serves nothing.
  pinned = lib.importJSON ../test-fixtures/saved-reference-declarations-answers.json;
  row =
    shape: first:
    let
      all = programs shape first;
      wanted = name: pinned.${shape}.${name} or "----";
    in
    {
      programs = builtins.length (builtins.attrNames all);
      served = builtins.length (builtins.filter (a: a.string != "----") (builtins.attrValues all));
      moved = lib.filterAttrs (
        name: a: builtins.any (form: a.${form} != wanted name) (builtins.attrNames forms)
      ) all;
    };
in
{
  flake.tests.saved-reference-declarations = builtins.listToAttrs (
    lib.concatMap
      (
        shape:
        map (first: {
          name = "test-${shape}-${first}";
          value = {
            expr = row shape first;
            expected = {
              programs = 2 * (1 + 11 + 11 * 11);
              served = builtins.length (
                builtins.filter (name: builtins.head (lib.splitString " " name) == first) (
                  builtins.attrNames pinned.${shape}
                )
              );
              moved = { };
            };
          };
        }) kindsOfDeclaration
      )
      [
        "listOf"
        "attrsOf"
      ]
  );
}
