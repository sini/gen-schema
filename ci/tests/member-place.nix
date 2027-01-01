{
  lib,
  genSchema,
  genMerge,
  ...
}:
let
  engines = import ../test-fixtures/member-place.nix { inherit lib genSchema genMerge; };
  check = read: expected: {
    expr = builtins.mapAttrs (_: read) engines;
    expected = {
      gen = expected;
      nixpkgs = expected;
    };
  };
  refused = read: check (c: !(builtins.tryEval (read c)).success) true;
in
{
  flake.tests.member-place = {
    test-immediate = refused (c: c.immediate.foreign.host.tag);
    test-direct = refused (c: c.direct.tag);
    test-deferred = refused (c: c.deferred.api.peer.name);
    test-deferred-own = check (c: c.deferred.ok.peer.name) "web";
    test-mixed = check (c: c.mixed.api.host.tag) "staging";
    test-hook-default = check (c: c.hooked.api.host.tag) "staging";
    test-mixed-prod = check (c: c.mixed.prod.host.tag) "prod";
    test-explicit-keys =
      check
        (c: [
          c.immediate.key.host.tag
          c.mixed.key.host.tag
        ])
        [
          "prod"
          "staging"
        ];
    test-name-shadowed = check (c: c.local.a.host.tag) "a";
    test-name-matches = check (c: c.local.b.host.tag) "b";
    test-hint-wins-over-alias = check (c: c.duplicate.api.host.tag) "own";
    test-ambiguous = refused (c: c.ambiguous.api.host.tag);
    test-name-from-reference = check (c: c.hosts.byName.name) "after-a";
    test-field-from-reference = check (c: c.hosts.byKey.addr) "after-a";
    test-name-from-mixed = check (c: c.prod.other.name) "after-staging";
    test-name-from-renamed = check (c: c.hosts.sibling.name) "after-a";
    test-copy = refused (c: c.view.copy.host.tag);
    test-copy-key = check (c: c.view.key.host.tag) "s1";
    test-union = check (c: c.union.api.host.tag) "s1";
    test-missing = refused (c: c.immediate.missing.host.tag);
    test-own = check (c: c.local.edit.host.tag) "own";
    test-saved-ambiguous = refused (c: c.mixed.saved.host.tag);
    test-saved-single = check (c: c.immediate.saved.host.tag) "prod";
    test-equality = check (c: c.twins.web == c.all.web) false;
    test-mint = check (c: c.twins.web.id_hash == c.all.web.id_hash) true;
    test-distinct = check (c: c.distinct.api.host.name) "web";
    test-alias = check (
      c:
      builtins.length (
        lib.unique [
          c.twins.web
          (c.all // c.twins).web
          c.distinct.api.host
        ]
      )
    ) 1;
    test-reexport = check (
      c:
      builtins.length (
        lib.unique [
          c.twins.web
          c.alias.web
          c.plain.web
        ]
      )
    ) 1;
    test-two-definitions = check (c: c.twice.name) "web";
  };
}
