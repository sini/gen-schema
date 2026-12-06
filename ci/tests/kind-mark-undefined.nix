# The mark's `undefined` tag at a KEPT COLLECTION (den-hoag-0pwbu, arm (i)): a collection value that
# throws catchably at WHNF has no value to identify, so gen-algebra's `preimageTagOf` tags it
# `{ undefined = true; }`. It enters the mark as that tag, never the sealed map, so `kindEq` decides
# two such kinds one kind and never forces the throw; a throw against a value separates by mark.
# A lambda is not valueless: it stays sealed and refused by name, the boundary of the class.
# The stamp-door twins of the first two cells are `kind-value-swap`'s throwing-slot cells.
{
  genSchema,
  genMerge,
  ...
}:
let
  inherit (genSchema) mkSchemaOption kindEq;
  T = genMerge.types;
  decides = e: (builtins.tryEval e).success;
  # one kind `k` keeping the raw collection `c` in its identity, `c` defined as `v`
  keptAs =
    v:
    (genMerge.evalModuleTree { } [
      { options.schema = mkSchemaOption { collections.c.type = T.raw; }; }
      { config.schema.k.c = v; }
    ]).config.schema.k;
  thrown = keptAs (throw "a");
in
{
  flake.tests.kind-mark-undefined = {
    test-two-throws-at-a-kept-collection-are-one-kind = {
      expr = kindEq thrown (keptAs (throw "b"));
      expected = true;
    };
    test-a-throw-at-a-kept-collection-is-itself = {
      expr = kindEq thrown thrown;
      expected = true;
    };
    test-a-throw-against-a-value-separates = {
      expr = kindEq thrown (keptAs 1);
      expected = false;
    };
    # two literals of one text, so only the construction differs
    test-a-lambda-twin-is-still-refused = {
      expr = decides (kindEq (keptAs (x: x)) (keptAs (x: x)));
      expected = false;
    };
  };
}
