# The bitwarden-backup image, built from nixpkgs with no distro base.
#
#   nix build .#bitwarden-backup && ./result | docker load
{
  lib,
  dockerTools,
  runCommand,
  bashNonInteractive,
  coreutils,
  findutils,
  age,
  age-plugin-yubikey,
  bitwarden-cli,
  cacert,
}:

let
  # Everything backup.sh calls. coreutils covers mktemp, stat, date, cp and cat;
  # find prunes. age finds age-plugin-yubikey through PATH; pcsc-lite comes in
  # through the plugin's closure.
  tools = [
    bashNonInteractive
    coreutils
    findutils
    age
    age-plugin-yubikey
    bitwarden-cli
  ];

  # runCommand skips fixupPhase, so backup.sh keeps its #!/bin/sh shebang and
  # runs unmodified against the /bin/sh below.
  rootfs = runCommand "bitwarden-backup-rootfs" { } ''
    install -Dm0755 ${./backup.sh} $out/usr/local/bin/bitwarden-backup
    install -Dm0644 ${./RECOVERY.md.tmpl} $out/usr/share/bitwarden-backup/RECOVERY.md

    mkdir -p $out/bin $out/etc
    ln -s ${bashNonInteractive}/bin/bash $out/bin/sh

    cat > $out/etc/passwd <<'EOF'
    root:x:0:0:root:/root:/bin/sh
    backup:x:1000:1000:backup:/tmp:/bin/sh
    EOF
    cat > $out/etc/group <<'EOF'
    root:x:0:
    backup:x:1000:
    EOF
  '';
in
dockerTools.streamLayeredImage {
  name = "bitwarden-backup";
  tag = "nix";

  contents = [ rootfs ];

  # No writable /tmp in the image: the runtime mounts one (emptyDir in the
  # cluster, --tmpfs /tmp locally). `created` stays at the fixed default so the
  # build is reproducible and CI can skip pushing an unchanged image.
  config = {
    Entrypoint = [ "/usr/local/bin/bitwarden-backup" ];
    User = "1000:1000";
    WorkingDir = "/tmp";
    Env = [
      "PATH=${lib.makeBinPath tools}"
      "HOME=/tmp"
      "BITWARDENCLI_APPDATA_DIR=/tmp/bw-appdata"
      "SSL_CERT_FILE=${cacert}/etc/ssl/certs/ca-bundle.crt"
      # bw runs on Node, which ignores SSL_CERT_FILE.
      "NODE_EXTRA_CA_CERTS=${cacert}/etc/ssl/certs/ca-bundle.crt"
    ];
  };
}
