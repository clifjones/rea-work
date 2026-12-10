# REA Workspace DevContainer

A container that **installs REA** (npm package [`rea-agents`](https://github.com/morluto/rea))
and wires it into Claude Code. The workspace itself holds the projects you reverse engineer.
The REA source is not checked out here.

## What it provides

- **Node.js 24** (from the `typescript-node:24` image). REA requires `^24.22.1`.
- **Python 3.12**, used by some of REA's helper tooling.
- **Claude Code** CLI (`ghcr.io/anthropics/devcontainer-features/claude-code`) and the
  `anthropic.claude-code` VS Code extension. The host's `~/.claude` is bind-mounted to
  `/home/node/.claude`, so login, settings, memory and the REA skill are shared with the host.
- **Ghidra 12.2** with **JDK 25** (the `java` feature). `install-ghidra.sh` downloads the
  release once, checks its SHA-256, and extracts it into the `/opt/ghidra` named volume.
  `GHIDRA_INSTALL_DIR` points at it.
- **Optional REA analysis engines** that REA uses but never bundles or auto-installs.
  `install-tools.sh` installs them into the `/opt/rea-tools` named volume and
  `devcontainer.json` points REA at each through a `REA_*` environment variable:

  | Tool | Pinned | Unlocks | Variable |
  | --- | --- | --- | --- |
  | jadx-headless-mcp | 0.8.0 | Android APK/DEX decompilation | `REA_JADX_MCP_JAR` |
  | apktool | 3.0.3 | Android resource decoding | `REA_APKTOOL_COMMAND` |
  | binwalk | 3.1.0 | firmware signature scanning | `REA_BINWALK_COMMAND` |
  | Unblob | 26.6.4 | firmware extraction | `REA_UNBLOB_COMMAND` |
  | WABT | 1.0.42 | WebAssembly disassembly | `REA_WABT_BIN_DIRECTORY` |
  | pwntools | 4.15.0 | ELF layout / core-dump diagnostics | `REA_PWNTOOLS_PYTHON` |
  | Wakaru | 1.14.0 | JavaScript source recovery / unminify | `REA_WAKARU_COMMAND` |
  | TShark | distro 4.x | recorded packet-capture analysis | (on `PATH`) |

  binwalk v3 has no prebuilt binary, so the **Rust** feature is present and
  `install-tools.sh` builds it with `cargo install` (the slow part of the first
  create). REA still bundles its own rizin, Frida, GDB and browser/Electron
  capture, so those need nothing here.

## Bootstrap (`postCreateCommand`)

1. `install-ghidra.sh` installs Ghidra. It skips this step if the volume already has it.
2. `install-tools.sh` installs the optional analysis engines listed above into
   `/opt/rea-tools`. Each step is skipped when its pinned output already exists, so
   it is slow only on the first create.
3. `setup-rea.sh` does three things:
   - runs `npm install -g rea-agents@latest`, which puts `rea` on PATH;
   - runs `rea setup --client claude_code --yes`, which registers the `rea` MCP server at user
     scope in `~/.claude.json` and installs the `reverse-engineer-anything` skill into
     `~/.claude/skills`;
   - runs `rea doctor` for Claude Code, the skill and Ghidra.

`~/.claude.json` is not persisted, so this reruns on every container create. To pin a
version, run `REA_VERSION=7.0.0 bash .devcontainer/setup-rea.sh`. To update, rerun the script
or `rea update`. Restart Claude Code afterwards.

## Analyzing a target

Keep one folder per target under `projects/` (its contents are gitignored, so targets and
results never get pushed):

```
projects/myapp/
  myapp.elf      # the artifact to analyze
  notes.md
  evidence/      # exported Evidence bundles
```

Open Claude Code in the workspace, run `/reverse-engineer-anything`, then ask in plain
language and name the path, for example "Use REA to give me an overview of
`projects/myapp/myapp.elf`." To keep your results, ask Claude to export the Evidence bundle
to `projects/myapp/evidence/`. REA's cache in `~/.cache` does not survive a rebuild.

If REA's tools are missing, check that `claude mcp list` shows `rea … ✔ Connected`. If it
doesn't, run `bash .devcontainer/setup-rea.sh` and restart Claude Code.

## Start prompts

Run `/reverse-engineer-anything` first to load the skill, then paste one of these and adjust
the path (targets live under `projects/`). REA picks the right tool from the target you name —
you don't invoke tools by hand.

- **Triage an unknown file** — "Use REA to identify `projects/acme/blob.bin`: file type,
  architecture, and anything notable."
- **Decompile a native function** — "Open `projects/acme/acme.elf` and decompile the
  function that handles authentication; explain what it does."
- **Android app** — "Analyze the APK `projects/acme/app.apk`: list its components and
  permissions, and decompile the class that performs network calls."
- **Firmware** — "Scan `projects/router/firmware.bin` for embedded filesystems, extract
  them, and summarize what's inside." *(binwalk + Unblob)*
- **WebAssembly** — "Disassemble `projects/webapp/module.wasm` and summarize its exports."
  *(WABT)*
- **Minified JavaScript** — "Recover readable source from `projects/webapp/app.min.js`."
  *(Wakaru)*
- **Packet / USB capture** — "Analyze the capture `projects/device/usb.pcapng`: summarize
  the USB control transfers and vendor-specific requests." *(TShark; capture it on the host —
  the container can't see USB)*
- **Diff two versions** — "Compare `projects/acme/v1.elf` and `projects/acme/v2.elf` and tell
  me what behavior changed."
- **Release exposure audit** — "Audit `projects/acme/Acme.app` for leaked secrets and risky
  configuration."

When you have what you need, ask Claude to **export the Evidence bundle** to
`projects/<target>/evidence/` so results survive a rebuild.

## Not installed

Commercial or licensed providers you bring yourself: **Hopper** (`HOPPER_LAUNCHER_PATH`),
**IDA** (`REA_IDA_MCP_CONFIG`), **JEB** (`REA_JEB_MCP_URL`) and **Kuna** (`REA_KUNA_COMMAND`).
Also left out as poor fits for a headless/cloud container: **adb** (`REA_ADB_PATH`; a
physical Android device needs USB passthrough) and **sigrok-cli** (`REA_SIGROK_COMMAND`;
logic-analyzer signal decoding). See `rea doctor` for the variable each one needs.

## Links

- **REA source & documentation** — <https://github.com/morluto/rea> (published to npm as
  [`rea-agents`](https://www.npmjs.com/package/rea-agents)). Per-provider setup and
  target-type guides live under [`docs/`](https://github.com/morluto/rea/tree/main/docs).
- **`rea doctor`** — run it inside the container for live provider status and the exact
  environment variable each optional engine expects.
- **`/reverse-engineer-anything`** — the Claude Code skill (installed into `~/.claude/skills`
  by `setup-rea.sh`) that drives these tools from plain-language requests.
