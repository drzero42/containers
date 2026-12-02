# Nix build of the unifi-backup image (pilot, published as nix-* tags).
# Shares backup.sh and RECOVERY.md.tmpl with the Dockerfile build.
#
#   nix build .#unifi-backup && ./result | docker load
{
  lib,
  dockerTools,
  runCommand,
  bashNonInteractive,
  coreutils,
  findutils,
  gawk,
  age,
  age-plugin-yubikey,
  curl,
  jq,
  cacert,
}:

let
  # Everything backup.sh calls. find prunes, awk reads the TOKEN cookie.
  # age finds age-plugin-yubikey through PATH; pcsc-lite comes in through the
  # plugin's closure.
  tools = [
    bashNonInteractive
    coreutils
    findutils
    gawk
    age
    age-plugin-yubikey
    curl
    jq
  ];

  # runCommand skips fixupPhase, so backup.sh keeps its #!/bin/sh shebang and
  # runs unmodified against the /bin/sh below.
  rootfs = runCommand "unifi-backup-rootfs" { } ''
    install -Dm0755 ${./backup.sh} $out/usr/local/bin/unifi-backup
    install -Dm0644 ${./RECOVERY.md.tmpl} $out/usr/share/unifi-backup/RECOVERY.md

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
  name = "unifi-backup";
  tag = "nix";

  contents = [ rootfs ];

  # No writable /tmp in the image: the runtime mounts one (emptyDir in the
  # cluster, --tmpfs /tmp locally). `created` stays at the fixed default so the
  # build is reproducible and CI can skip pushing an unchanged image.
  config = {
    Entrypoint = [ "/usr/local/bin/unifi-backup" ];
    User = "1000:1000";
    WorkingDir = "/tmp";
    Env = [
      "PATH=${lib.makeBinPath tools}"
      "HOME=/tmp"
      "SSL_CERT_FILE=${cacert}/etc/ssl/certs/ca-bundle.crt"
    ];
  };
}
