# La macchina di bottegaos/machine.rkt, proiettata: ogni Service è un servizio utente di systemd.
# La porta arriva al servizio in PORT: è di quella che parla Distinct-ports.
# machine.json lo scrive `racket bottegaos/project.rkt`; non si tocca a mano.
{ lib, ... }:
let machine = builtins.fromJSON (builtins.readFile ./machine.json);
in {
  systemd.user.services = lib.listToAttrs (map (s: {
    inherit (s) name;
    value = {
      wantedBy = [ "default.target" ];
      environment.PORT = toString s.port;
      serviceConfig.ExecStart = s.exec;
    };
  }) machine.services);
}
