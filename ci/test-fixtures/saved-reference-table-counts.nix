# What `saved-reference-table.nix` counts for a member given by value, at gen-schema ceed63cb, before references could
# be saved. A change here is a change to what refinements over ordinary references serve.
{
  test-attrsOf = {
    refused = 272;
    served = 288;
  };
  test-attrsOf-of-attrsOf = {
    refused = 208;
    served = 432;
  };
  test-attrsOf-of-lazyAttrsOf = {
    refused = 208;
    served = 432;
  };
  test-attrsOf-of-listOf = {
    refused = 208;
    served = 432;
  };
  test-attrsOf-of-nullOr = {
    refused = 156;
    served = 484;
  };
  test-attrsOf-of-refined = {
    refused = 208;
    served = 432;
  };
  test-attrsOf-of-setOf = {
    refused = 208;
    served = 432;
  };
  test-attrsOf-of-uniq = {
    refused = 568;
    served = 72;
  };
  test-coercedTo = {
    refused = 105;
    served = 0;
  };
  test-either = {
    refused = 105;
    served = 0;
  };
  test-lazyAttrsOf = {
    refused = 227;
    served = 333;
  };
  test-lazyAttrsOf-of-attrsOf = {
    refused = 142;
    served = 498;
  };
  test-lazyAttrsOf-of-lazyAttrsOf = {
    refused = 142;
    served = 498;
  };
  test-lazyAttrsOf-of-listOf = {
    refused = 142;
    served = 498;
  };
  test-lazyAttrsOf-of-nullOr = {
    refused = 90;
    served = 550;
  };
  test-lazyAttrsOf-of-refined = {
    refused = 142;
    served = 498;
  };
  test-lazyAttrsOf-of-setOf = {
    refused = 142;
    served = 498;
  };
  test-listOf = {
    refused = 292;
    served = 268;
  };
  test-listOf-of-attrsOf = {
    refused = 208;
    served = 432;
  };
  test-listOf-of-lazyAttrsOf = {
    refused = 208;
    served = 432;
  };
  test-listOf-of-listOf = {
    refused = 208;
    served = 432;
  };
  test-listOf-of-nullOr = {
    refused = 156;
    served = 484;
  };
  test-listOf-of-refined = {
    refused = 240;
    served = 400;
  };
  test-listOf-of-setOf = {
    refused = 208;
    served = 432;
  };
  test-listOf-of-uniq = {
    refused = 640;
    served = 0;
  };
  test-nixpkgs-attrsOf = {
    refused = 272;
    served = 288;
  };
  test-nixpkgs-lazyAttrsOf = {
    refused = 221;
    served = 339;
  };
  test-nixpkgs-listOf = {
    refused = 292;
    served = 268;
  };
  test-nixpkgs-nullOr = {
    refused = 34;
    served = 71;
  };
  test-nonEmptyListOf = {
    refused = 410;
    served = 150;
  };
  test-nullOr = {
    refused = 35;
    served = 70;
  };
  test-nullOr-of-attrsOf = {
    refused = 58;
    served = 62;
  };
  test-nullOr-of-lazyAttrsOf = {
    refused = 58;
    served = 62;
  };
  test-nullOr-of-listOf = {
    refused = 58;
    served = 62;
  };
  test-nullOr-of-nullOr = {
    refused = 18;
    served = 102;
  };
  test-nullOr-of-refined = {
    refused = 18;
    served = 102;
  };
  test-nullOr-of-setOf = {
    refused = 58;
    served = 62;
  };
  test-oneOf = {
    refused = 105;
    served = 0;
  };
  test-refined = {
    refused = 79;
    served = 26;
  };
  test-refined-of-attrsOf = {
    refused = 58;
    served = 62;
  };
  test-refined-of-lazyAttrsOf = {
    refused = 58;
    served = 62;
  };
  test-refined-of-listOf = {
    refused = 58;
    served = 62;
  };
  test-refined-of-nullOr = {
    refused = 18;
    served = 102;
  };
  test-refined-of-refined = {
    refused = 82;
    served = 38;
  };
  test-refined-of-setOf = {
    refused = 58;
    served = 62;
  };
  test-setOf = {
    refused = 378;
    served = 182;
  };
  test-setOf-of-refined = {
    refused = 392;
    served = 248;
  };
  test-submodule = {
    refused = 105;
    served = 0;
  };
  test-uniq = {
    refused = 105;
    served = 0;
  };
  test-unique = {
    refused = 105;
    served = 0;
  };
}
