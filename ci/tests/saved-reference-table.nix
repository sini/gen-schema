# A refinement judges a saved reference as the member it names, whatever stands between the two, whoever
# gave the value, bound or not, and reads nothing more. The table is generated: every constructor alone,
# every pair the binding walks, times where the refinement sits, the value, its origin and what is read.
# The oracle is the same program with the member given by value. `served' and `refused' count its answers
# as gen-schema gave them before references could be saved, so the oracle itself cannot move unseen.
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
    setOf
    refined
    ;
  t = genMerge.types;
  n = lib.types;
  opt = type: genMerge.mkOption { inherit type; };
  ref = declarationOf "host";
  poison = throw "UNREAD";

  kindsOf = kindsWith { };
  kindsWith =
    mark: type:
    evalSchema { } [
      {
        config.schema.host.options.tags = genMerge.mkOption {
          type = t.listOf t.str;
          default = [ ];
        };
        config.schema.use.options = {
          x = opt type // mark;
          seed = genMerge.mkOption {
            type = t.int;
            default = 1;
          };
        };
      }
    ];
  hosts =
    (genMerge.evalModuleTree { } [
      {
        options.r = mkInstanceRegistry { } (kindsOf ref).host;
        config.r = {
          a = { };
          b = { };
        };
      }
    ]).config.r;
  forms = {
    value = name: hosts.${name};
    string = name: name;
    saved = name: {
      __reference = 1;
      kind = "host";
      fields = { inherit name; };
    };
  };

  judge =
    check: type:
    refined type {
      inherit check;
      message = "REJECT";
    };

  # A constructor: its type over an element, a value of it around one entry, and that entry again.
  # `more' adds a second entry, `size' reads the container and no entry.
  attrs = type: {
    inherit type;
    wrap = x: { inherit x; };
    more = x: z: { inherit x z; };
    get = c: c.x or null;
    size = c: builtins.length (builtins.attrNames c);
    empty = { };
  };
  list = type: {
    inherit type;
    wrap = x: [ x ];
    more = x: z: [
      x
      z
    ];
    get = c: if c == [ ] then null else builtins.head c;
    size = builtins.length;
    empty = [ ];
  };
  same = type: {
    inherit type;
    wrap = x: x;
    get = x: x;
  };
  walked = {
    attrsOf = attrs t.attrsOf;
    lazyAttrsOf = attrs t.lazyAttrsOf;
    listOf = list t.listOf;
    nullOr = same t.nullOr;
    refined = same (judge (_: true));
  };
  constructors = walked // {
    setOf = list setOf;
    nixpkgs-attrsOf = attrs n.attrsOf;
    nixpkgs-lazyAttrsOf = attrs n.lazyAttrsOf;
    nixpkgs-listOf = list n.listOf;
    nixpkgs-nullOr = same n.nullOr;
    # refused by name at the binding, or no reference field at all
    nonEmptyListOf = list n.nonEmptyListOf;
    either = same (e: t.either e t.int);
    oneOf = same (
      e:
      t.oneOf [
        t.int
        e
        t.bool
      ]
    );
    coercedTo = same (e: n.coercedTo n.int toString e);
    uniq = same n.uniq;
    unique = same (n.unique { message = "U"; });
    submodule = {
      type = e: t.submodule { options.x = opt e; };
      wrap = x: { inherit x; };
      get = c: c.x or null;
    };
  };
  pairs =
    lib.concatMap (
      a:
      map (b: [
        a
        b
      ]) (builtins.attrNames walked ++ [ "setOf" ])
    ) (builtins.attrNames walked)
    ++ [
      [
        "setOf"
        "refined"
      ]
      # refused by name where the container is, not where its entry is read
      [
        "listOf"
        "uniq"
      ]
    ];
  shapes = map (c: [ c ]) (builtins.attrNames constructors) ++ pairs;

  through =
    shape: f: x:
    lib.foldr f x shape;
  typeOf = shape: through shape (c: constructors.${c}.type) ref;
  wrapOf = shape: through shape (c: constructors.${c}.wrap);
  getOf =
    shape: x: builtins.foldl' (e: c: if e == null then null else constructors.${c}.get e) x shape;
  nameOf =
    x:
    if x == null then
      "null"
    else if builtins.isAttrs x then
      x.name or "no name"
    else
      builtins.toJSON x;
  # reads the watched entry, and rejects it where it is `name', given as a member or as a key
  not =
    name: shape: c:
    let
      e = getOf shape c;
    in
    e == null || (if builtins.isAttrs e then e.name or "" else e) != name;

  valuesOf =
    shape: v:
    let
      top = constructors.${builtins.head shape};
      inner = wrapOf (builtins.tail shape);
    in
    {
      good = wrapOf shape (v "a");
      rejected = wrapOf shape (v "b");
      null = wrapOf shape null;
    }
    // lib.optionalAttrs (top ? more) {
      inherit (top) empty;
      good-unread = top.more (inner (v "a")) poison;
      rejected-unread = top.more (inner (v "b")) poison;
      good-ill-typed = top.more (inner (v "a")) 5;
      rejected-mixed = top.more (inner (v "b")) (inner "a");
    };
  placesOf =
    shape:
    let
      type = typeOf shape;
      top = constructors.${builtins.head shape};
      inner = builtins.tail shape;
    in
    {
      none = type;
      outer = judge (not "b" shape) type;
      reads = judge (not "nobody" shape) type;
      checked = n.addCheck type (not "b" shape);
      checked-under = judge (_: true) (n.addCheck type (not "b" shape));
    }
    // lib.optionalAttrs (inner != [ ]) {
      inner = top.type (judge (not "b" inner) (typeOf inner));
      checked-inner = top.type (n.addCheck (typeOf inner) (not "b" inner));
      both = judge (not "nobody" shape) (top.type (judge (not "b" inner) (typeOf inner)));
    };

  field =
    opts: type: defs:
    (genMerge.evalModuleTree { } (
      [
        {
          options.u =
            mkInstanceRegistry opts
              (kindsWith (if (opts.refs.x or { }) ? coerce then { coerce = true; } else { }) type).use;
          config.u.v.seed = 2;
        }
      ]
      ++ map (x: { config.u.v = { inherit x; }; }) defs
    )).config.u.v.x;
  plain =
    type: defs:
    (genMerge.evalModuleTree { } (
      [ { options.x = opt type; } ] ++ map (x: { config = { inherit x; }; }) defs
    )).config.x;
  hook = {
    instances = hosts;
    coerce = d: _: d;
  };
  # `alone': outside a binding, where a pair says nothing that its outer constructor does not
  originsOf =
    alone: type: v:
    {
      written = field { refs.x = hosts; } type [ v ];
      derived = field {
        refs.x = hosts;
        derive = _: { v.x = v; };
      } type [ ];
      hooked = field { refs.x = hook; } type [ v ];
      hooked-derived = field {
        refs.x = hook;
        derive = _: { v.x = v; };
      } type [ ];
    }
    // lib.optionalAttrs alone {
      unbound = field { } type [ v ];
      plain = plain type [ v ];
    };
  # a deferred binding resolves in its own registry, whose members are the values
  deferred =
    form: shape: type: which:
    (genMerge.evalModuleTree { } [
      (
        { config, ... }:
        {
          options.r =
            mkInstanceRegistry
              {
                refs.x = {
                  instances = config.r;
                  deferred = true;
                };
              }
              (evalSchema { } [
                {
                  config.schema.host.options.x = genMerge.mkOption {
                    type = t.nullOr type;
                    default = null;
                  };
                }
              ]).host;
          config.r = {
            a = { };
            b = { };
            v.x = (valuesOf shape (if form == "value" then name: config.r.${name} else forms.${form})).${which};
          };
        }
      )
    ]).config.r.v.x;

  attempt =
    e:
    let
      r = builtins.tryEval (builtins.deepSeq e e);
    in
    if r.success then r.value else "REFUSED";

  # { "<place> <value> <origin> <read>" = answer; }
  answers =
    form: shape:
    let
      top = constructors.${builtins.head shape};
      values = valuesOf shape forms.${form};
      readers = {
        entry = out: nameOf (getOf shape out);
      }
      // lib.optionalAttrs (top ? size) { inherit (top) size; };
    in
    lib.concatMapAttrs (
      place: type:
      lib.concatMapAttrs (
        which: v:
        lib.concatMapAttrs (
          origin: out:
          lib.mapAttrs' (read: f: {
            name = "${place} ${which} ${origin} ${read}";
            value = attempt (f out);
          }) readers
        ) (originsOf (builtins.length shape == 1) type v // { deferred = deferred form shape type which; })
      ) values
    ) (placesOf shape);

  # A hooked field promises no member for a saved reference, so there the table compares nothing; its answers
  # by value are counted with the rest, and so held to what they were.
  # What `derive' returns by value nobody judges. A saved reference in it is judged when it is read: its
  # entry then answers as the written one does. A set reads its members to compare them. A `check' that
  # `addCheck' put on the type is asked of a saved reference at the same moment, so a reader of the size
  # alone gets the answer of the type without that `check'.
  expected =
    shape: byValue:
    let
      written =
        key:
        byValue.${
          builtins.replaceStrings
            [
              "rejected-unread"
              "hooked-derived"
              "derived"
              " size"
            ]
            [
              "rejected"
              "written"
              "written"
              " entry"
            ]
            key
        };
      reads = key: lib.hasSuffix " entry" key || builtins.head shape == "setOf";
    in
    lib.mapAttrs (
      key: answer:
      if
        lib.hasInfix "rejected" key
        && (lib.hasInfix "derived " key || lib.hasPrefix "checked" key)
        && reads key
        && answer != "REFUSED"
        && written key == "REFUSED"
      then
        "REFUSED"
      else if
        lib.hasPrefix "checked" key
        && !(lib.hasPrefix "checked-under" key)
        && lib.hasInfix "rejected" key
        && lib.hasSuffix " size" key
        && !(lib.hasInfix "derived " key)
        && (if lib.hasInfix " plain " key then lib.hasPrefix "checked " key else !(reads key))
      then
        byValue.${"none " + lib.concatStringsSep " " (builtins.tail (lib.splitString " " key))}
      else
        answer
    ) byValue;

  row =
    shape:
    let
      byValue = answers "value" shape;
      saved = answers "saved" shape;
      want = expected shape byValue;
      refused = builtins.length (builtins.filter (a: a == "REFUSED") (builtins.attrValues byValue));
    in
    {
      wrong = builtins.filter (key: !(lib.hasInfix " hooked" key) && saved.${key} != want.${key}) (
        builtins.attrNames want
      );
      inherit refused;
      served = builtins.length (builtins.attrNames byValue) - refused;
    };

  counts = import ../test-fixtures/saved-reference-table-counts.nix;

  # Two modules, each giving a part. A refinement is asked of the settled value, never of one definition
  # (ADR-0039), so a part that fails alone does not refuse the whole.
  sizeIs = p: c: p (builtins.length (if builtins.isList c then c else builtins.attrNames c));
  parts = v: {
    attrs = [
      { x = v "a"; }
      { y = v "b"; }
    ];
    list = [
      [ (v "a") ]
      [ (v "b") ]
    ];
  };
  split =
    form: type: which:
    let
      v = forms.${form};
      defs = (parts v).${which};
      none = if which == "list" then [ ] else { };
      ask = p: defs: attempt (sizeIs (x: x) (field { refs.x = hosts; } (judge (sizeIs p) type) defs));
    in
    {
      both-needed = ask (s: s == 2) defs;
      too-many = ask (s: s < 2) defs;
      nothing-defined = ask (s: s > 0) [ ];
      nothing-defined-unbound = attempt (sizeIs (x: x) (plain (judge (sizeIs (s: s > 0)) type) [ ]));
    };
in
{
  flake.tests.saved-reference-table =
    builtins.listToAttrs (
      map (shape: rec {
        name = "test-${builtins.concatStringsSep "-of-" shape}";
        value = {
          expr = row shape;
          expected = {
            wrong = [ ];
          }
          // counts.${name};
        };
      }) shapes
    )
    // {
      test-the-table-is-whole = {
        expr = builtins.length shapes;
        expected = builtins.length (builtins.attrNames counts);
      };
      test-a-part-from-each-module = {
        expr = lib.genAttrs (builtins.attrNames forms) (form: [
          (split form (t.attrsOf ref) "attrs")
          (split form (t.lazyAttrsOf ref) "attrs")
          (split form (t.listOf ref) "list")
          (split form (setOf ref) "list")
        ]);
        expected = lib.genAttrs (builtins.attrNames forms) (
          _:
          builtins.genList (_: {
            both-needed = 2;
            too-many = "REFUSED";
            nothing-defined = "REFUSED";
            nothing-defined-unbound = "REFUSED";
          }) 4
        );
      };
    };
}
