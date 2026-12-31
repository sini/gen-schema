# A reference saved by several fields. `allow' names every value the file may hold, and it must be
# exactly the target's identity; `domain' says which registry the file belongs to.
{
  kind,
  allow,
  domain,
}:
let
  sorted = builtins.sort builtins.lessThan;
in
{
  encode =
    target:
    let
      keys = if target._identity.keys != [ ] then target._identity.keys else target._identityKeys;
    in
    if sorted keys != sorted allow then
      throw "this ${kind} is identified by ${toString (sorted keys)}, and the file may hold ${toString (sorted allow)}"
    else
      {
        __reference = 1;
        inherit kind domain;
        fields = builtins.listToAttrs (
          map (f: {
            name = f;
            value = target.${f};
          }) allow
        );
      };
  decode =
    saved:
    if (saved.domain or null) != domain then
      throw "saved in domain ${builtins.toJSON (saved.domain or null)}, read in domain ${domain}"
    else
      builtins.removeAttrs saved [ "domain" ];
}
