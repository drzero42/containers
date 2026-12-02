# bitwarden-backup

Container image that logs into Bitwarden by API key, exports the vault to
JSON, encrypts it to one or more [age](https://age-encryption.org/)
recipients, writes the ciphertext to a mounted backup directory, prunes
old backups, and refreshes a `RECOVERY.md` next to them. Designed to run
as a Kubernetes CronJob.

Output filename pattern: `${FILENAME_PREFIX}-YYYY-MM-DD.json.age`
(default prefix `bitwarden`). Same-day reruns overwrite — that's the
intentional refresh story.

## Image

- Registry: `ghcr.io/drzero42/bitwarden-backup`
- Built with Nix (`default.nix`): no distro base, only `bw`, `age`,
  `age-plugin-yubikey`, bash, coreutils and findutils from nixpkgs
- User: UID 1000, GID 1000 (non-root)
- Supports `readOnlyRootFilesystem: true`. The image ships no `/tmp`: mount
  one (an `emptyDir` in Kubernetes, `--tmpfs /tmp:mode=1777` with Docker)
- ENTRYPOINT runs the backup script with no arguments

## Environment variables

Secrets accept **either** the plain env var **or** the `*_FILE` form
(path to a file containing the value, typically a mounted Kubernetes
Secret volume). Setting both forms is an error. The file form is
preferred for k8s deployments — values aren't visible in `ps` or
`/proc/<pid>/environ` and rotate without restarting the pod.

### Required

| Variable | Secret? | Description |
|---|---|---|
| `BW_SERVER` | no | Bitwarden server URL (e.g. `https://vault.bitwarden.eu` or a self-hosted URL) |
| `BW_CLIENTID` / `BW_CLIENTID_FILE` | yes | API client ID from your Bitwarden account (Settings → Security → Keys → API key) |
| `BW_CLIENTSECRET` / `BW_CLIENTSECRET_FILE` | yes | API client secret from the same API key |
| `BW_PASSWORD` / `BW_PASSWORD_FILE` | yes | Account master password — needed to unlock the vault session |
| `BACKUP_DIR` | no | Path inside the container where the ciphertext and `RECOVERY.md` are written; mount a PVC or hostPath here |
| `BITWARDEN_AGE_RECIPIENTS` | no | Whitespace-separated list of age recipients — software keys (`age1...`) and/or YubiKey keys (`age1yubikey1...`); at least one required. See [age recipients](#age-recipients). |

### Optional

| Variable | Default | Description |
|---|---|---|
| `BW_APPID` | _(unset)_ | A fixed device identifier (UUID) so Bitwarden stops emailing "New Device Logged In" on every run. See [Avoiding nightly "new device" emails](#avoiding-nightly-new-device-emails). Not a secret — a plain env var, no Secret mount needed. |
| `RETENTION_DAYS` | `30` | Delete `${FILENAME_PREFIX}-*.json.age` files in `BACKUP_DIR` older than this |
| `FILENAME_PREFIX` | `bitwarden` | Filename stem; full name is `<prefix>-YYYY-MM-DD.json.age` |
| `MIN_PLAINTEXT_BYTES` | `1024` | Minimum size of the bw export before we'll encrypt — guards against a truncated/empty export silently overwriting yesterday's good backup |

## age recipients

`BITWARDEN_AGE_RECIPIENTS` accepts software age keys (`age1...`) and/or
YubiKey-backed keys (`age1yubikey1...`) — the image bundles
[`age-plugin-yubikey`](https://github.com/str4d/age-plugin-yubikey) so the
latter resolve. A single `.age` file is produced regardless of how many
recipients you list, and **any one** of them can decrypt it (age wraps the
file key per recipient — it does not encrypt multiple times).

A typical hardware setup lists **two** YubiKey recipients — a primary and a
backup key — so either can recover the vault:

```sh
BITWARDEN_AGE_RECIPIENTS="age1yubikey1qprimary... age1yubikey1qbackup..."
```

Encryption needs **no** YubiKey attached: the recipient string contains the
public key, and the plugin wraps the file key against it in software. That is
what lets the CronJob run unattended. The physical key (plus PIN/touch) is
required only at **decryption** time — see `RECOVERY.md`.

### Generating a recipient

#### Software key

Generate a keypair with age's own tool:

```sh
age-keygen -o key.txt     # writes the private key to key.txt; prints "Public key: age1…"
```

Put the printed `age1…` public key in `BITWARDEN_AGE_RECIPIENTS`. Keep `key.txt`
(the private identity) **off the cluster** and safe — it decrypts the backups
(see `RECOVERY.md`), and anyone who has it can read the entire vault.

#### YubiKey

Generate the recipient on the machine where the YubiKey is plugged in — not in
the image. You need `age-plugin-yubikey` installed and the YubiKey's PIV
application enabled (PIV rides the smart-card / CCID interface), plus a running
PC/SC daemon (`pcscd`):

```sh
# One-time, if PIV is disabled (YubiKey 5 series; the FIDO-only Security Key
# series has no PIV applet and cannot be used here):
ykman config usb --enable PIV
ykman info                       # confirm: PIV → Enabled

# Create an age identity in a PIV slot and print its recipient:
age-plugin-yubikey --generate    # prompts for PIN/touch policy; prints "Recipient: age1yubikey1…"

# …or list recipients already set up on the inserted key:
age-plugin-yubikey --list
```

Repeat on each YubiKey you want able to decrypt, then list all the printed
`age1yubikey1…` values (space-separated) in `BITWARDEN_AGE_RECIPIENTS`.

## Avoiding nightly "new device" emails

Bitwarden sends a "New Device Logged In" email on every login that presents a
device identifier it hasn't seen before, and there's no account setting to turn
the notification off. The `bw` CLI stores its device id (`global_applicationId_appId`)
in `data.json` inside `BITWARDENCLI_APPDATA_DIR`. Because the recommended setup
uses a memory-backed `/tmp` that's wiped between runs, every CronJob run starts
with an empty app-data dir, mints a **fresh** device id, and trips a fresh email
— so you get one every night, which trains you to ignore the alert entirely.

Set `BW_APPID` to a fixed UUID and every run looks like the **same** device: you
get one email the first time, then silence. Any "new device" email after that is
once again a real signal worth investigating.

Generate a UUID once and keep it with your other config (it is not a secret —
without the client id/secret and master password it unlocks nothing):

```sh
uuidgen                              # or: cat /proc/sys/kernel/random/uuid
# e.g. 123e4567-e89b-12d3-a456-426614174000
```

Then pass it as `BW_APPID`. Leaving it unset preserves the old per-run-device
behavior (a new email every run).

## Local run

```sh
docker run --rm --tmpfs /tmp:mode=1777 \
  -e BW_SERVER=https://vault.bitwarden.eu \
  -e BW_APPID="$BW_APPID" \
  -e BW_CLIENTID="$BW_CLIENTID" \
  -e BW_CLIENTSECRET="$BW_CLIENTSECRET" \
  -e BW_PASSWORD="$BW_PASSWORD" \
  -e BACKUP_DIR=/backup \
  -e BITWARDEN_AGE_RECIPIENTS="age1abc...xyz" \
  -v "$(pwd)/backups:/backup" \
  ghcr.io/drzero42/bitwarden-backup:latest
```

After the run completes, `./backups/` contains the day's
`bitwarden-YYYY-MM-DD.json.age` and a `RECOVERY.md` with decryption
instructions.

## Kubernetes (CronJob)

Sketch — adapt to your secret-mounting conventions:

```yaml
apiVersion: batch/v1
kind: CronJob
metadata:
  name: bitwarden-backup
spec:
  schedule: "0 3 * * *"
  jobTemplate:
    spec:
      template:
        spec:
          restartPolicy: OnFailure
          securityContext:
            runAsUser: 1000
            runAsGroup: 1000
            fsGroup: 1000
          containers:
            - name: bitwarden-backup
              image: ghcr.io/drzero42/bitwarden-backup:2026-05-23-1@sha256:...
              env:
                - name: BW_SERVER
                  value: "https://vault.bitwarden.eu"
                - name: BW_APPID
                  value: "123e4567-e89b-12d3-a456-426614174000" # your own fixed UUID
                - name: BW_CLIENTID_FILE
                  value: /secrets/bw-clientid
                - name: BW_CLIENTSECRET_FILE
                  value: /secrets/bw-clientsecret
                - name: BW_PASSWORD_FILE
                  value: /secrets/bw-password
                - name: BACKUP_DIR
                  value: /backup
                - name: BITWARDEN_AGE_RECIPIENTS
                  value: "age1abc... age1def..."
              securityContext:
                readOnlyRootFilesystem: true
                allowPrivilegeEscalation: false
                capabilities:
                  drop: ["ALL"]
              volumeMounts:
                - name: secrets
                  mountPath: /secrets
                  readOnly: true
                - name: backup
                  mountPath: /backup
                - name: tmp
                  mountPath: /tmp
          volumes:
            - name: secrets
              secret:
                secretName: bitwarden-backup-creds
            - name: backup
              persistentVolumeClaim:
                claimName: bitwarden-backups
            - name: tmp
              emptyDir:
                medium: Memory
```

Pin by `tag@sha256:<digest>` — date-N tags are mutable enough to bump
across rebuilds, the digest is not.

## Recovery

Each run refreshes a `RECOVERY.md` inside `BACKUP_DIR` with step-by-step
decryption instructions. In short, with an age identity whose public key
was listed in `BITWARDEN_AGE_RECIPIENTS`:

```sh
age -d -i your.key -o vault.json bitwarden-YYYY-MM-DD.json.age
```

The resulting `vault.json` imports into any Bitwarden vault (web vault →
Tools → Import data → "Bitwarden (json)").

## Behavior

The entrypoint emits `==> step N: <label>` lines to stderr so a failure
is unambiguous in CronJob logs:

| Step | What |
|---|---|
| 1 | Resolve `*_FILE` inputs, validate required env, set defaults |
| 2 | `mktemp` plaintext tempfile, install EXIT/INT/TERM trap to delete it (memory-backed `/tmp` recommended so the plaintext never touches disk) |
| 3 | Seed a fixed device id into `data.json` when `BW_APPID` is set (avoids nightly "new device" emails), then `bw config server` |
| 4 | `bw login --apikey` (reads `BW_CLIENTID`/`BW_CLIENTSECRET` from env) |
| 5 | `bw unlock --passwordenv BW_PASSWORD --raw` → capture session |
| 6 | `bw sync` |
| 7 | `bw --raw export --format json` → plaintext tempfile (no `--password` — it would leak the master password via `/proc/<pid>/cmdline`) |
| 8 | Sanity check: plaintext ≥ `MIN_PLAINTEXT_BYTES` |
| 9 | `age -r <key> -r <key> -o <out>.json.age` |
| 10 | Prune `${FILENAME_PREFIX}-*.json.age` files older than `RETENTION_DAYS` |
| 11 | Refresh `${BACKUP_DIR}/RECOVERY.md` from the image-baked template |
| 12 | `bw logout` |

Any required-input error emits `must be set` on stderr — CI smoke-tests
the image by running it with no env vars and grepping for that string.
