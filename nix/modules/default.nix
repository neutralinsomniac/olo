self: {
  imports = [
    (import ./desktop.nix self)
    (import ./login.nix self)
    (import ./armada.nix self)
    (import ./armadad.nix self)
    (import ./pool-host.nix self)
  ];
}
