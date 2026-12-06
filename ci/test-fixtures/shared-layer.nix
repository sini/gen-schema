# One layer module FILE, applied in several trees by path (`witness-collision-refusals`).
{ parent, intOpt, ... }:
{
  config.schema.base = {
    inherits = [ parent ];
    options.x = intOpt;
  };
}
