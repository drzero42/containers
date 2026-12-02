{
  description = "Nix-built container images (pilot: unifi-backup)";

  # Renovate's nix manager keeps flake.lock current (weekly lockFileMaintenance)
  # and proposes release-branch bumps for this ref.
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";

  outputs =
    { nixpkgs, ... }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
    in
    {
      packages.${system} = {
        unifi-backup = pkgs.callPackage ./images/unifi-backup/default.nix { };
        # Run through `nix run .#skopeo` in CI so CI and local runs share the
        # version pinned by flake.lock.
        inherit (pkgs) skopeo;
      };
    };
}
