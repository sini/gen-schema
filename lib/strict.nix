# mkStrictModule — closed-world instance schemas.
#
# Sets a kind's `_module.freeformType` to a type whose merge always throws, so
# any key not declared as an option is rejected, naming the declared keys. This turns
# the module system's open (freeform) default into a closed record for instances
# that opt into `strict` (see instance.nix).
#
# WHERE THE BLAMED NAME COMES FROM. A freeform type is merged at its LEVEL, not at a key: the
# engine calls `merge prefix defs`, nixpkgs' raw `freeformType.merge` protocol, with `prefix` the
# instance's own location and each def's value rooted at that level. So `path` never names a key
# (its last segment is the instance, and at a root evaluation it is `[ ]`), and the key lives only
# in the values. It is read back against this level's own `options` tree: a name is part of a
# capture path's ancestry exactly when the tree declares it as a GROUP, and the first name the tree
# does not declare IS the key — the engine's own capture rule, applied to the tree it descended.
# Keys undeclared inside a submodule nested under the kind are captured at that submodule's level,
# not this one, and are refused there.
#
# Relocated from gen-algebra/module so gen-schema owns its full module-system
# surface; gen-algebra is the pure algebra root.
{
  prelude,
  merge,
  constructionRelationCore,
  isOptionDecl,
}:
let
  # unmatchedPaths : options -> value -> [ [ name ] ] — every capture path in `v` under `opts`.
  unmatchedPaths =
    opts: v:
    builtins.concatMap (
      n:
      let
        o = opts.${n} or null;
      in
      if o == null then
        [ [ n ] ]
      else if !(isOptionDecl o) && builtins.isAttrs v.${n} then
        map (p: [ n ] ++ p) (unmatchedPaths o v.${n})
      else
        [ ]
    ) (builtins.attrNames v);

  # A path rendered as Nix SOURCE, so a printed key reads as the one attribute path it names. Each
  # segment follows nixpkgs' `showOption`/`escapeNixIdentifier` rule: bare when it is an identifier
  # and not a keyword, else a string literal — `renderValue`'s JSON string with `$` escaped, which
  # is nixpkgs' `escapeNixString`. The rule is applied here rather than read off `merge.showOption`,
  # whose rendering is the refusal's display: a key holding a dot must print as one quoted segment,
  # or it would read as a nested option instead of the one it names.
  keywords = [
    "assert"
    "else"
    "if"
    "in"
    "inherit"
    "let"
    "or"
    "rec"
    "then"
    "with"
  ];
  renderSegment =
    s:
    if builtins.match "[a-zA-Z_][a-zA-Z0-9_'-]*" s != null && !(builtins.elem s keywords) then
      s
    else
      builtins.replaceStrings [ "$" ] [ "\\$" ] (prelude.renderValue s);
  renderPath = p: builtins.concatStringsSep "." (map renderSegment p);

in
{
  mkStrictModule =
    kind:
    { options, ... }:
    {
      # gen-merge reads `_module` only from `config` (top-level `_module` is dropped as
      # non-config on a structured module), so this must live under `config`.
      #
      # Built on every evaluation of this module, so a module imported twice meets a second record:
      # `constructionRelation` merges the two when they are strict for one kind.
      config._module.freeformType = merge.mkDefault (
        let
          self = merge.mkOptionType {
            name = "strict";
            functor = constructionRelationCore "strict" { minted.kind = kind; } self;
            merge =
              path: decls:
              let
                walked = prelude.unique (builtins.concatMap (d: unmatchedPaths options d.value) decls);
                # Capture always leaves a path, so the walk is empty only if it and the engine
                # disagree; the refusal then names the defs' top-level names rather than nothing.
                keys =
                  if walked != [ ] then
                    walked
                  else
                    prelude.unique (
                      builtins.concatMap (
                        d: if builtins.isAttrs d.value then map (n: [ n ]) (builtins.attrNames d.value) else [ ]
                      ) decls
                    );
                files = prelude.unique (map (d: d.file) decls);
                shown =
                  if keys == [ ] then
                    "a definition"
                  else
                    builtins.concatStringsSep ", " (map (k: "\"${renderPath k}\"") keys);
                verb = if builtins.length keys > 1 then "are" else "is";
                at = if path == [ ] then "" else "instance at ${merge.showOption path}, ";
                # Every option leaf a definition may set at this level, descending declared groups.
                # `_module` is the module system's namespace, not the kind's (the kind's own
                # `options` view drops it too). An option that is `readOnly` with a default takes no
                # definition (`id_hash`, `_identityKeys`), so it is not offered as a key; `internal`
                # is presentation only and filters nothing. `go` is bound here, not at file scope,
                # and is a name the library already interns, so the success path allocates no thunk
                # and no symbol for it (the process plane pins the thunks).
                go =
                  opts:
                  builtins.concatMap (
                    n:
                    let
                      o = opts.${n};
                    in
                    if isOptionDecl o then
                      if (o.readOnly or false) && o ? default then [ ] else [ [ n ] ]
                    else if builtins.isAttrs o then
                      map (p: [ n ] ++ p) (go o)
                    else
                      [ ]
                  ) (builtins.attrNames opts);
                declared = map renderPath (go (builtins.removeAttrs options [ "_module" ]));
              in
              # The remedy names no path. Where a kind's declaration is writable (`schema.<kind>`,
              # `den.schema.<kind>`, or nowhere for a framework-private kind) is known only to the
              # mount's owner. No input this refusal may read without parsing rendered declaration
              # text tells the mounts apart, and the default mount and a private kind present
              # byte-identical inputs (den-hoag-nmgj5).
              throw (
                "STRICT MODE: ${shown} ${verb} not declared on ${kind} (${at}defined in ${builtins.concatStringsSep ", " files})."
                + "\nDeclared keys on ${kind}: ${
                  if declared == [ ] then "none" else builtins.concatStringsSep ", " declared
                }."
                + "\nFix: declare the missing option on ${kind}'s schema if you own it, or use one of the declared keys."
              );
          };
        in
        self
      );
    };
}
