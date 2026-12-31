{
  genMerge,
  left,
  right,
}:
{
  config.hosts = genMerge.mkMerge (
    map (d: removeAttrs d [ "b" ]) left.options.hosts.definitions
    ++ map (d: removeAttrs d [ "a" ]) right.options.hosts.definitions
  );
}
