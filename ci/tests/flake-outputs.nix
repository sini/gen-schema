# What the flake exports: the library alone. A flake-parts consumer enters through the gen hub's flake
# module, which composes a gen tree and hands the resolved values to the flake.
_: {
  flake.tests.flake-outputs = {
    test-the-flake-exports-only-lib = {
      expr =
        let
          outputs = (import ../../flake.nix).outputs;
        in
        builtins.attrNames (
          outputs (builtins.mapAttrs (_: _: { lib = null; }) (builtins.functionArgs outputs))
        );
      expected = [ "lib" ];
    };
  };
}
