# hexcal CLI

Downloads for **hexcal**, the command line tool for the Hexcal app.

`hexcal` lets you, your scripts and your AI coding agents work with Hexcal desk products from a terminal: check devices, move the Hexcal Elevate desk to a saved position, set Hexcal Studio's light, change what Studio's keys do, show an agent's state on the light, and get step-by-step help with pairing, Wi-Fi and Home Assistant. It talks only to the Hexcal app running on the same computer, so the app must be installed. Product details: [hexcal.com](https://www.hexcal.com).

## Requirements

- The Hexcal app, version 1.0.2 or later, installed on the same computer ([download](https://github.com/hexcal-official/hexcal-app-releases/releases)). When it isn't running, `hexcal` opens it in the background, without a window, and waits up to 30 seconds until it is ready (`--wait` changes that, `--no-launch` turns it off). If the app can't be opened, `hexcal` says why; open it yourself once and run the command again.
- **macOS**: a Mac with Apple silicon (M1 or later). Intel Macs are not supported.
- **Windows (beta)**: Windows 10 or 11, 64-bit (x64).

## Install

macOS (Terminal):

```sh
curl -fsSL https://raw.githubusercontent.com/hexcal-official/hexcal-cli-releases/main/install.sh | sh
```

Windows (PowerShell):

```powershell
irm https://raw.githubusercontent.com/hexcal-official/hexcal-cli-releases/main/install.ps1 | iex
```

Neither needs administrator rights. The script downloads the latest release, checks it, and installs `hexcal` for your user only:

| System | Installed to | PATH |
|---|---|---|
| macOS | `~/.local/bin/hexcal` | Adds a marked line to `~/.zshrc` (or `~/.bash_profile` for bash) unless the folder is already on your PATH |
| Windows | `%LOCALAPPDATA%\Programs\HexcalCLI\hexcal.exe` | Adds the folder to your user PATH |

Open a new terminal afterwards, then run:

```sh
hexcal doctor
```

It checks each step between `hexcal` and the Hexcal app and says what to do about anything that fails.

**Behind a proxy**: the install command and `hexcal self-update` don't read the system's proxy settings. Set `HTTPS_PROXY` in that terminal first: `export HTTPS_PROXY=http://127.0.0.1:8080` on macOS, `$env:HTTPS_PROXY = 'http://127.0.0.1:8080'` on Windows, with your proxy's address.

## First commands

```sh
hexcal devices list                                             # the ids used below
hexcal keys get <studio>                                        # what each Studio key does
hexcal keys set <studio> save short --script work-mode.sh --name "Work mode"
hexcal desk move 72cm
hexcal desk stop
```

- **Keys go by the names printed on them**: `mode`, `save`, `fave`, `range`, `intst-down`, `intst-up`, `temp-down`, `temp-up`, each with a `short` or `long` press. Numbers are not accepted.
- **`--script`** puts a script on a key, or in a saved action with `hexcal library save`: `.sh` or `.applescript` on macOS, `.ps1` on Windows. The app keeps and runs its own copy, once you have confirmed it on the **Keys** page. `hexcal` also files a copy for you to read and edit, and says where; after editing it, run the command again and confirm it again.
- **`hexcal desk stop`** waits until the desk is at rest, then says at what height. If it fails, stop the desk with the buttons on its panel.

`hexcal --help`, or `--help` after any command, lists the rest.

## Install options


| Setting | What it does |
|---|---|
| `HEXCAL_VERSION=0.1.0` | Install that version instead of the latest one |
| `HEXCAL_INSTALL_DIR=<folder>` | Install somewhere else |
| `HEXCAL_REQUIRE_SIGNATURE=1` | Stop unless the signature can be checked (see below) |
| `HEXCAL_NO_MODIFY_PATH=1` (Windows) or `--no-modify-path` (macOS) | Print the PATH step instead of doing it |

On macOS, pass an option to the script like this:

```sh
curl -fsSL https://raw.githubusercontent.com/hexcal-official/hexcal-cli-releases/main/install.sh | HEXCAL_VERSION=0.1.0 sh -s -- --no-modify-path
```

## What the install script checks

Nothing is installed unless every check that can run passes:

- **SHA-256**: the downloaded binary must match its line in the release's `SHA256SUMS`.
- **Signature**: `SHA256SUMS` is signed with Hexcal's [minisign](https://jedisct1.github.io/minisign/) key. The script checks it with `minisign` if it is installed (on macOS, OpenSSL 3 or later also works) and says plainly when it could not check it. Install minisign first (`brew install minisign`, or `winget install jedisct1.minisign` on Windows) to have it checked, and set `HEXCAL_REQUIRE_SIGNATURE=1` to make it required.
- **Code signature (macOS)**: the binary must be signed with Hexcal's Apple certificate. This check always runs.
- The binary must run and report the expected version.

On Windows without minisign, only the SHA-256 check runs, so the download is trusted as much as the GitHub release it comes from (the same as the Hexcal app's Windows installer, which is not code-signed yet). Install minisign and set `HEXCAL_REQUIRE_SIGNATURE=1` if you want the signature checked as well. `hexcal self-update` always checks the signature, with the key built into `hexcal`.

## Download by hand

Each release has these files:

| File | What it is |
|---|---|
| `hexcal-<version>-darwin-aarch64` | macOS (Apple silicon) |
| `hexcal-<version>-windows-x86_64.exe` | Windows x64 (beta) |
| `SHA256SUMS`, `SHA256SUMS.sig` | Checksums of the binaries and install scripts, and their signature |
| `*.sig` | A signature per binary, used by `hexcal self-update` |
| `install.sh`, `install.ps1` | The install scripts of that version |

To check a download yourself, compare its checksum with its line in `SHA256SUMS`:

```sh
shasum -a 256 hexcal-0.1.0-darwin-aarch64
```

```powershell
Get-FileHash .\hexcal-0.1.0-windows-x86_64.exe -Algorithm SHA256
```

and check `SHA256SUMS` with minisign (macOS shown; the `.sig` file is base64-encoded):

```sh
base64 -D -i SHA256SUMS.sig -o SHA256SUMS.minisig
minisign -V -P RWSeOxPSZmFbgffXMxhDlewcWKR4JavqN0fTjZ7ud4BMBSwzL8kroWnp -m SHA256SUMS -x SHA256SUMS.minisig
```

Then rename the binary to `hexcal` (`hexcal.exe` on Windows) and put it in a folder on your PATH. On macOS, make it executable with `chmod +x hexcal`; a file downloaded with a browser also needs `xattr -d com.apple.quarantine hexcal`, because macOS blocks downloaded command line tools that are not notarized. On Windows, a file downloaded with a browser may need `Unblock-File .\hexcal.exe` before it runs.

## Updates

```sh
hexcal self-update
```

downloads the latest release, checks its signature with the key built into `hexcal` and its SHA-256, and only then replaces itself. It never installs an older version than the one you have. `hexcal self-update --check` only says whether a newer version exists.

If `hexcal` says the Hexcal app is too old or too new for it, update the app from inside the app, or run `hexcal self-update`.

## Uninstall

```sh
hexcal uninstall
```

removes `hexcal` and the PATH line the install script added for it (a PATH entry that was there before is kept). The Hexcal app and its settings are not touched, and neither are the script copies that `--script` filed; `hexcal` says where they are.

## Release notes

Each release's changes are listed on the [Releases page](https://github.com/hexcal-official/hexcal-cli-releases/releases).
