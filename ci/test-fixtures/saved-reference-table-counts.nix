# What `saved-reference-table.nix` counts for a member given by value, at gen-schema ceed63cb, before references could
# be saved. A change here is a change to what refinements over ordinary references serve.
{
  test-attrsOf = {
    refused = 154;
    served = 182;
  };
  test-attrsOf-of-attrsOf = {
    refused = 124;
    served = 276;
  };
  test-attrsOf-of-lazyAttrsOf = {
    refused = 124;
    served = 276;
  };
  test-attrsOf-of-listOf = {
    refused = 124;
    served = 276;
  };
  test-attrsOf-of-nullOr = {
    refused = 90;
    served = 310;
  };
  test-attrsOf-of-refined = {
    refused = 124;
    served = 276;
  };
  test-attrsOf-of-setOf = {
    refused = 124;
    served = 276;
  };
  test-coercedTo = {
    refused = 63;
    served = 0;
  };
  test-either = {
    refused = 63;
    served = 0;
  };
  test-lazyAttrsOf = {
    refused = 122;
    served = 214;
  };
  test-lazyAttrsOf-of-attrsOf = {
    refused = 79;
    served = 321;
  };
  test-lazyAttrsOf-of-lazyAttrsOf = {
    refused = 79;
    served = 321;
  };
  test-lazyAttrsOf-of-listOf = {
    refused = 79;
    served = 321;
  };
  test-lazyAttrsOf-of-nullOr = {
    refused = 45;
    served = 355;
  };
  test-lazyAttrsOf-of-refined = {
    refused = 79;
    served = 321;
  };
  test-lazyAttrsOf-of-setOf = {
    refused = 79;
    served = 321;
  };
  test-listOf = {
    refused = 166;
    served = 170;
  };
  test-listOf-of-attrsOf = {
    refused = 124;
    served = 276;
  };
  test-listOf-of-lazyAttrsOf = {
    refused = 124;
    served = 276;
  };
  test-listOf-of-listOf = {
    refused = 124;
    served = 276;
  };
  test-listOf-of-nullOr = {
    refused = 90;
    served = 310;
  };
  test-listOf-of-refined = {
    refused = 144;
    served = 256;
  };
  test-listOf-of-setOf = {
    refused = 124;
    served = 276;
  };
  test-nixpkgs-attrsOf = {
    refused = 154;
    served = 182;
  };
  test-nixpkgs-lazyAttrsOf = {
    refused = 122;
    served = 214;
  };
  test-nixpkgs-listOf = {
    refused = 166;
    served = 170;
  };
  test-nixpkgs-nullOr = {
    refused = 18;
    served = 45;
  };
  test-nonEmptyListOf = {
    refused = 242;
    served = 94;
  };
  test-nullOr = {
    refused = 18;
    served = 45;
  };
  test-nullOr-of-attrsOf = {
    refused = 34;
    served = 41;
  };
  test-nullOr-of-lazyAttrsOf = {
    refused = 34;
    served = 41;
  };
  test-nullOr-of-listOf = {
    refused = 34;
    served = 41;
  };
  test-nullOr-of-nullOr = {
    refused = 9;
    served = 66;
  };
  test-nullOr-of-refined = {
    refused = 9;
    served = 66;
  };
  test-nullOr-of-setOf = {
    refused = 34;
    served = 41;
  };
  test-oneOf = {
    refused = 63;
    served = 0;
  };
  test-refined = {
    refused = 45;
    served = 18;
  };
  test-refined-of-attrsOf = {
    refused = 34;
    served = 41;
  };
  test-refined-of-lazyAttrsOf = {
    refused = 34;
    served = 41;
  };
  test-refined-of-listOf = {
    refused = 34;
    served = 41;
  };
  test-refined-of-nullOr = {
    refused = 9;
    served = 66;
  };
  test-refined-of-refined = {
    refused = 49;
    served = 26;
  };
  test-refined-of-setOf = {
    refused = 34;
    served = 41;
  };
  test-setOf = {
    refused = 217;
    served = 119;
  };
  test-setOf-of-refined = {
    refused = 236;
    served = 164;
  };
  test-submodule = {
    refused = 63;
    served = 0;
  };
  test-uniq = {
    refused = 63;
    served = 0;
  };
  test-unique = {
    refused = 63;
    served = 0;
  };
}
