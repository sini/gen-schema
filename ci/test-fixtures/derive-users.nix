{
  genSchema,
  lib,
  assignIds,
  config,
}:
{
  options.fleet.users = genSchema.mkInstanceRegistry {
    derive =
      users:
      let
        uids = assignIds {
          min = 1000;
          max = 60000;
        } users;
      in
      lib.mapAttrs (name: _: { uid = uids.${name}; }) users;
    extraModules = [
      {
        options.uid = lib.mkOption {
          type = lib.types.int;
          readOnly = true;
          internal = true;
        };
      }
    ];
  } config.schema.user;
}
