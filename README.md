# nex

nex is the review node of the i7n Platform: the part of the platform that
runs on your own machine. It runs as one background process per user account
and is driven by the `nex` command.

This repository holds the released nex binaries, the manifest of the latest
release and the install script. It holds no source code.

## Install and register

A Workspace in the i7n Platform console shows the install command for your
machine, with the Workspace's id and a registration token:

```bash
curl -fsSL https://raw.githubusercontent.com/i7n-inc/nex-releases/main/install.sh | sh -s -- --workspace <workspace id> --token <token>
```

Copy it from the console and run it. The token works once and for 15
minutes; treat it as a password. The script needs no sign-in and no root.
It:

1. reads [`version.json`](version.json), the manifest of the latest release;
2. downloads the binary for your machine from that release;
3. checks the binary against the SHA-256 in the manifest, and installs
   nothing when they differ;
4. puts `nex` in `~/.local/bin`;
5. starts nex in the background (`nex start`), unless it already runs;
6. registers your machine as a review node for the Workspace
   (`nex register`).

The node is then pending on the Workspace until it is approved in the
console. Add `~/.local/bin` to your `PATH` if it is not there, then see
where the node stands:

```bash
nex status
```

When the registration fails, nex says why and what to do, and the script
stops the daemon it started and removes the folders it created
(`~/.local/share/i7n` and `~/.config/i7n`), so nothing is left behind but
`nex` itself. It changes nothing that was on your machine before: a folder
that was already there stays, with everything in it. Run the install command
again with a new token.

To register the same machine for another Workspace, run that Workspace's
install command, or `nex register --workspace <workspace id> --token <token>`.
The Workspace is added to the same node.

nex does not start again by itself after a restart of the machine: run
`nex start`.

## Install only

Without a Workspace and a token the script installs nex, or moves it to the
latest release, and does nothing else:

```bash
curl -fsSL https://raw.githubusercontent.com/i7n-inc/nex-releases/main/install.sh | sh
nex --version
```

To install into another folder, set `NEX_INSTALL_DIR`:

```bash
curl -fsSL https://raw.githubusercontent.com/i7n-inc/nex-releases/main/install.sh | NEX_INSTALL_DIR="$HOME/bin" sh
```

## Upgrade

```bash
nex upgrade
```

It shows the installed version and reads [`version.json`](version.json).
When the latest release is newer, it downloads the binary for your machine,
checks it against the SHA-256 in the manifest, replaces the installed `nex`
and, if nex was running, starts it again. When there is nothing newer it
says that nex is up to date and changes nothing. It needs no sign-in and no
root, and your machine stays registered.

When the download fails or does not match the manifest, the installed
version stays in place and running, and `nex upgrade` says what went wrong.
nex never upgrades by itself: it changes only when you run `nex upgrade` or
the install script.

## Supported machines

| Operating system | Processor | Binary |
| --- | --- | --- |
| Linux | amd64 (x86_64) | `nex-linux-amd64` |
| Linux | arm64 (aarch64) | `nex-linux-arm64` |
| macOS | amd64 (Intel) | `nex-darwin-amd64` |
| macOS | arm64 (Apple silicon) | `nex-darwin-arm64` |

## What a release holds

Every release is named after its version, for example `v2.1.4-i001`, and
holds the four binaries above and `checksums.txt`, their SHA-256 checksums.
`version.json` names the latest release:

```json
{
  "version": "v2.1.4-i001",
  "releasedAt": "2026-12-23T22:10:04Z",
  "checksums": {
    "linux-amd64": "<SHA-256>",
    "linux-arm64": "<SHA-256>",
    "darwin-amd64": "<SHA-256>",
    "darwin-arm64": "<SHA-256>"
  }
}
```

To check a binary you downloaded by hand, compare its SHA-256 with the one in
`checksums.txt` of the same release.

## Licence

nex is proprietary software. Copyright (c) Devashish Meena. All rights
reserved.
