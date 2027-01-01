# sbxEnclave

![sbxEnclave](preview.png)

**Docker Sandboxes in your Omarchy bar.** Start an AI coding agent in its own
microVM for any folder, keep an eye on what your sandboxes run and reach, and
answer their network requests without opening a terminal.

## Why Docker Sandboxes?

AI coding agents such as Claude Code, Codex or Pi get the most done when
they may act on their own: run commands, install packages and change files without
asking first. On your own machine that is a gamble, because the agent can do
everything you can. It can read your SSH keys and browser profiles, change files
outside the project, or send your code anywhere.

[Docker Sandboxes](https://docs.docker.com/ai/sandboxes/) (`sbx`) take that risk
away. Each agent runs in its own small virtual machine, a microVM with its own
Linux and its own Docker, and has full rights in there. But:

- **It sees only the folders you hand it.** Your home folder, your keys and your
  other projects stay outside. A folder you hand it directly is changed in place;
  in *clone* mode the agent works on a private Git clone instead, and you fetch its
  commits when you want them.
- **You decide what it can reach.** Every connection goes through a proxy on your
  machine. Hosts your policy allows pass; everything else is blocked or waits for
  your answer.
- **Your API keys stay outside.** Keys you store with `sbx secret set` are added to
  the agent's requests on the way out and never enter the sandbox.
- **A broken sandbox is easy to replace.** If an agent wrecks its environment,
  remove the sandbox and start a fresh one.

So the agent can work without stopping to ask about every command. `sbx` starts
Claude Code with `--dangerously-skip-permissions`, for example.

## Why sbxEnclave?

The `sbx` command line has dozens of commands and options, and an agent that wants
a new host waits until you answer it in a terminal. sbxEnclave keeps all of it one
click away:

- **The bar icon** shows how many sandboxes run and turns red when an agent waits
  for a network decision.
- **New sandboxes** start from a form with every option at hand, not from a command
  you have to remember.
- **Requests, rules, secrets, MCP servers, templates and the daemon** are in one
  popup, and a built-in guide explains the `sbx` commands as you go.

## Features

### Sandboxes

| Your sandboxes | Details and actions |
| --- | --- |
| ![Sandboxes tab](docs/sandboxes.png) | ![Sandbox details](docs/sandboxes-details.png) |

- **Every sandbox as a card:** status, agent, workspace folder, published ports and
  open sessions. Running sandboxes come first.
- **Quick actions:** open the agent, open a shell (a stopped sandbox is started
  first), stop, and unfold the card for its image, network policy, secrets and
  folders.
- **More actions:** publish a port (it is open while the sandbox runs), open the
  workspace folder, copy the name, and remove (two clicks). Removing a sandbox also
  deletes the secrets stored for it alone, as `sbx rm` does. A stopped sandbox that
  has started by the time of the second click stays.
- **Protect a sandbox** with the lock on its card: it can no longer be stopped,
  removed or pruned from sbxEnclave, and the daemon is not stopped or restarted
  while it runs, or while the daemon does not say whether it runs. Unprotecting
  takes two clicks.
- Starting, stopping and removing show their progress on the card.

### Launch

![Launch tab](docs/launch.png)

- **Pick the folder** by typing, with the folder chooser, from the focused terminal,
  or from the workspaces of your sandboxes. The form warns you when the folder is, or
  holds, your home folder.
- **Pick the agent:** Claude Code, Codex, Copilot CLI, Cursor, Devin, Docker Agent,
  Droid, Google Antigravity, Hermes, Kiro, OpenCode, Pi, or a plain shell. Antigravity,
  Hermes and Pi come from Docker's sandbox kits, pinned to the build this release was
  tested with (see [Security and privacy](#security-and-privacy)); sbx downloads the
  kit on first use.
- **Name and Git mode:** work on the folder directly, or on a private clone whose
  commits you fetch with `git fetch sandbox-<name>`. Without a name, the sandbox is
  called after the agent and the folder, such as `claude-shop`, or `claude-shop-2`
  when that name belongs to another folder.
- **More folders**, read-only unless you switch them to read-write.
- **Advanced:** CPUs, memory, published ports, environment variables, env files
  (their values stay out of the form), template, pull policy, skills, MCP servers,
  hosts to block, and kits.
- **The exact command** is shown below the form and can be copied. *Launch* opens
  it in a terminal; *Create only* creates the sandbox in the background, shows each
  step, and stops it again until you first use it.

### Network

![Network tab](docs/network.png)

- **Waiting for you:** when an agent asks for a host your policy does not allow, the
  request shows up here and the bar icon lights up. Answer with *Allow* or
  *Dismiss*, or *Block* the host for the sandbox that asked.
- **Activity:** the hosts your sandboxes reached or were refused, with counts. *Allow*
  and *Block* there add a rule for the sandbox that asked; *Allow* opens only the port
  it asked for.
- **Rules:** add an allow or deny rule for all sandboxes or one, and remove rules
  (two clicks). Rules you added or approved are listed by their hosts, not by the
  IDs `sbx` gives them.

### Setup and Guide

| Setup | Guide |
| --- | --- |
| ![Setup tab](docs/setup.png) | ![Guide tab](docs/guide.png) |

- **Setup:** versions, daemon start, restart and stop, the `sbx` dashboard, sign-in,
  the daemon log, health checks, stored secrets (never a value), MCP servers,
  templates, and *Clean up*, which removes stopped sandboxes but never protected
  ones.
- **Guide:** the words you meet and 51 `sbx` commands grouped by task, searchable,
  each with a copy button.

### The bar icon

| Icon | Meaning |
| --- | --- |
| `sbx` in brackets | Docker Sandboxes is ready, nothing runs |
| with an accent light | sandboxes are running; from two on, the light shows how many |
| with a red light | a network request is waiting, the daemon does not answer, or a sandbox reports an error |
| dimmed | the daemon is stopped, you are not signed in to Docker, or `sbx` is not installed |

Left click opens the popup, middle click refreshes, and right click opens Launch,
or Network when a request is waiting. Until you have chosen how `sbx` may report
usage (see [Security and privacy](#security-and-privacy)), the icon shows only
whether the daemon runs.

## Requirements

- Omarchy with the Quickshell-based shell (Omarchy Quattro)
- Docker Sandboxes (`sbx`) 0.55 or newer, installed on the host and signed in, see
  below. Docker Desktop and Docker Engine are not needed. Tested with `sbx` 0.57.0.
  With an older one, sbxEnclave starts and opens no sandboxes (see
  [Security and privacy](#security-and-privacy)).

Everything else it uses ships with Omarchy: `bash`, `curl`, `jq`, `timeout`,
`setpriv`, `stat`, `flock`, `wl-copy`, `xdg-open`, `less`, and for the folder
chooser `python-gobject` and the desktop portal.

### Install Docker Sandboxes on Omarchy

sbxEnclave is the front end; the sandboxes themselves run in Docker Sandboxes,
which you install once on the host. Docker ships `sbx` for Ubuntu, macOS and
Windows. On Omarchy, the AUR package `docker-sbx-bin` installs Docker's own
release:

```sh
yay -S docker-sbx-bin        # the sbx CLI and its daemon
sudo usermod -aG kvm $USER   # local sandboxes run on KVM; log out and back in
sbx login                    # sign in with your Docker account
sbx diagnose                 # checks virtualization, the daemon and your sign-in
```

If `sbx diagnose` reports a virtualization problem, check that `lsmod | grep kvm`
lists `kvm`, and turn on virtualization (Intel VT-x or AMD-V) in your firmware
settings. [Docker's install guide](https://docs.docker.com/ai/sandboxes/install/)
has the details.

To update `sbx` later, run `yay -S docker-sbx-bin` again and then
`sbx daemon restart`. The restart stops every running sandbox, so start them again
afterwards.

## Install

```sh
omarchy plugin add https://github.com/arikisonfire/omarchy-sbx-enclave.git --enable
```

The icon appears in the right section of the bar.

## Getting started

1. **Choose about usage reports.** `sbx` reports usage to Docker unless you turn
   that off. The first time you open the popup, sbxEnclave asks: *Turn reports
   off* saves Docker's opt-out for every `sbx` call, *Allow for sbxEnclave* keeps
   Docker's default. Until you choose, sbxEnclave runs no `sbx` command.
2. **Start a sandbox.** Right-click the `sbx` icon to open *Launch*. Pick the
   project folder and the agent, then click *Launch*. The agent opens in a
   terminal. The first start of an agent takes longer while `sbx` downloads its
   image.
3. **Come back to it.** Left-click the icon. Each sandbox is a card on
   *Sandboxes*: *Open agent* (`o`) brings the agent back, *Shell* (`s`) opens a
   shell inside, and *Stop* ends it when you are done.
4. **Answer the network.** When the icon turns red, an agent wants a host your
   policy does not allow. Right-click the icon to open *Network*: *Allow* lets
   that sandbox reach the host from now on, *Dismiss* keeps it blocked, and
   *Block* adds a deny rule for the sandbox that asked.
5. **Protect the sandbox you rely on.** Click the lock on its card, or press `p`.
   sbxEnclave then never stops, removes or prunes it.
6. **Tidy up now and then.** *Setup → Clean up* removes stopped sandboxes,
   everything installed inside them and the secrets stored for them alone. Your
   project folders and protected sandboxes stay.

## Working on Omarchy itself

sbxEnclave manages sandboxes for any project. If you want an agent to tweak your
Omarchy setup or build plugins and apps from inside a sandbox, it needs your
Omarchy folders and a few actions outside the VM: restarting the shell, reading
its log, taking screenshots, starting a test app on your desktop.
[omarchy-sbx-setup](https://github.com/arikisonfire/omarchy-sbx-setup) sets that
up: it mounts exactly `~/.config/omarchy`, `~/.config/hypr` and
`/usr/share/omarchy` (read-only), and adds a small host bridge with a fixed list
of those actions.

## Usage

| Key | In the popup |
| --- | --- |
| `1` … `5` | Sandboxes, Launch, Network, Setup, Guide |
| `↑` `↓` or `j` `k` | Move between sandboxes |
| `Enter` | Unfold or fold the selected sandbox |
| `o` / `s` | Open the agent / a shell in the selected sandbox |
| `p` | Protect or unprotect the selected sandbox |
| `r` | Refresh |
| `n` | New sandbox (Launch) |
| `/` | Search the guide |
| `Esc` | Leave a text field, or close the popup |

Everything that cannot be undone, such as Remove, Prune, removing a rule or a
secret, or stopping the daemon, takes a second click within five seconds. A double
click does not count as two, and when the sandboxes the question is about have
changed meanwhile, the second click asks again. Before it asks about stopping or
restarting the daemon, and again after the second click, sbxEnclave reads which
sandboxes run.

## Configuration

The settings live on the widget's entry in `~/.config/omarchy/shell.json`:

```json
{
  "id": "io.github.arikisonfire.sbx-enclave",
  "refreshSeconds": 15,
  "protectedSandboxes": "my-project, scratch"
}
```

| Key | Meaning |
| --- | --- |
| `refreshSeconds` | How often the bar icon checks the daemon while the popup is closed, 5 to 300 seconds (default 15) |
| `protectedSandboxes` | Sandboxes that sbxEnclave never stops, removes or prunes, comma separated. The lock on a card edits this list. |
| `allowUsageReports` | `true` once you click *Allow for sbxEnclave*: sbxEnclave then works while `sbx`'s usage reports are on. *Setup → Usage reports → Ask again* removes it. |

## Commands

```sh
omarchy-shell io.github.arikisonfire.sbx-enclave toggle            # open or close the popup
omarchy-shell io.github.arikisonfire.sbx-enclave show network      # sandboxes | launch | network | setup | guide
omarchy-shell io.github.arikisonfire.sbx-enclave expand my-project # open with one sandbox unfolded
omarchy-shell io.github.arikisonfire.sbx-enclave status            # the tooltip text
omarchy-shell io.github.arikisonfire.sbx-enclave refresh
omarchy-shell io.github.arikisonfire.sbx-enclave demo on           # made-up sandboxes, for trying it out
```

For example, in `~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + CTRL + G", "Sandboxes", "omarchy-shell io.github.arikisonfire.sbx-enclave toggle")
```

## Update

```sh
omarchy plugin update io.github.arikisonfire.sbx-enclave
omarchy restart shell
```

The restart loads the new version. Without it, the running shell keeps the old one
until your next login.

## Uninstall

```sh
omarchy plugin remove io.github.arikisonfire.sbx-enclave
```

Your sandboxes, rules and secrets stay in Docker Sandboxes. sbxEnclave keeps no
files of its own; its settings leave with its entry in the bar.

## Security and privacy

- **Your sandboxes stay as they are.** sbxEnclave only runs `sbx` commands you
  click, never starts the daemon on its own, and asks a second time before anything
  that cannot be undone.
- **Requests come from the agent.** The host in a network request, and in the
  activity list, is whatever the agent tried to reach. `sbx` reads a rule as a comma
  separated list of patterns, so `example.com,**` would allow every host. One-click
  *Allow* and *Block* are offered only for a single plain host name; anything else is
  flagged, and you can still answer it with `sbx policy approval`. When the list
  changes just as you click, that click does nothing, so you never answer a request
  you did not see. At most 50 requests are shown, shared out between the sandboxes
  that ask, so that no agent can bury the others' requests or slow down your desktop.
- **No shell reads your input.** Actions run as argument lists. Where a command line
  is needed, for Omarchy's terminal helper and for the small scripts that read several
  replies at once, every word is quoted. Names and hosts go after `--` wherever `sbx`
  takes them, so they cannot be read as options, and the Launch form takes only full
  paths and valid names.
- **Your workspace is not trusted.** An agent in direct mode can write to your
  folder, including `.git`. sbxEnclave reads only `.git/HEAD` to show the branch and
  never runs `git` there.
- **Old versions of `sbx` are held back.** They have holes that Docker has closed
  since: a private clone could run a program that a sandbox had put into the
  repository's Git settings (closed in 0.50), `sbx cp` could be led to files outside
  the folders you share (0.51), a mount to another folder of yours (0.54), and a
  changed kit could have a stored key sent to its own host (0.55). A sandbox keeps
  the kits, the clone and the mounts it was made with. So until both `sbx` and its
  daemon are 0.55 or newer, sbxEnclave starts and opens no sandbox at all. *Launch*,
  *Open agent*, *Shell*, *Dashboard* and *Publish* (opening a port starts a stopped
  sandbox) say what is missing, and the guide shows the reason instead of the
  commands for these. The list, *Stop* and the network rules keep working. *Remove*
  and *Prune* wait for a 0.55 daemon too, because older ones also remove a sandbox
  that runs. A test build, or a version that cannot be read, counts as old. A stopped
  daemon counts as the version of `sbx`, which starts it.
- **Kit agents are pinned.** Antigravity, Hermes and Pi start from Docker's published
  kits by digest, never by a tag such as `latest`, so a release always starts the same
  build: this one Antigravity 1.5.27, Hermes Agent 1.0.0 and Pi 1.8.0. Newer versions
  come with sbxEnclave updates. The other agents are passed by name, and `sbx` picks
  their image just as it does for `sbx run <agent>`.
- **Secrets stay out of the popup.** It lists their names, which sandbox gets each one
  and that it is stored, never a value or a part of one. A key is typed into
  `sbx secret set` in a terminal, never into sbxEnclave. The trash icon removes
  exactly the secret in its row: the one stored for that sandbox, or the one stored
  for every sandbox. Keep secrets out of the variables in Launch: they become part of
  the `sbx` command, which every account on the computer can list while it runs. An
  env file, or `sbx secret set`, does not show them.
- **Light on your keyring.** Every `sbx` call opens sessions with the Secret
  Service, and frequent calls have crashed `gnome-keyring-daemon`. So the bar icon
  reads the daemon's own socket instead: health and waiting requests every 15
  seconds (every 3 while the popup is open), the sandbox list once a minute (every
  10 seconds while the popup is open). The `sbx` command runs only for actions and
  for the data a tab shows, and those results are kept for a short while.
- **Usage reports only after you choose.** `sbx` reports usage to Docker unless
  you turn that off: the command line reports each command it runs, with your
  Docker account ID when you are signed in, and the daemon reports each request it
  gets, the bar icon's reads included (measured with `sbx` 0.57.0; see Docker's
  [FAQ](https://docs.docker.com/sandboxes-cli/faq/#what-telemetry-do-the-cli-and-local-daemon-collect)).
  Up to 1.2.1, sbxEnclave turned the command line's reports off for its own calls
  with `SBX_NO_TELEMETRY=1`, which `sbx` 0.57 retired. So until you choose in the
  popup, sbxEnclave runs no `sbx` command and asks the daemon only for its health,
  which the daemon does not report. *Turn reports off* saves `telemetry.disabled`
  for every `sbx` call, like `sbx settings set telemetry.disabled true`; it sets
  `SBX_NO_TELEMETRY=1` on this one command, so that `sbx` writes the setting
  without starting a stopped daemon. *Allow for sbxEnclave* keeps Docker's default;
  once you take it back in Setup, no further `sbx` call starts.
  The daemon reads the setting only when it starts: while a daemon runs that
  started before the setting was saved, sbxEnclave waits until you restart it with
  `sbx daemon restart` (this stops running sandboxes) or allow it until then. It
  counts the daemon as stopped only when it is certain: a daemon that does not
  answer, answers with nothing usable, or cannot be checked keeps `sbx` shut, and
  the popup says why.
- **It writes two settings of its own and one of `sbx`'s.** The lock changes
  `protectedSandboxes` in `shell.json`, and *Allow for sbxEnclave* sets
  `allowUsageReports` there, both with Omarchy's own `omarchy-shell-config` helper
  and the same file lock Omarchy uses. *Turn reports off* saves `sbx`'s
  `telemetry.disabled` through `sbx settings set`.
- Every call to `sbx` and its daemon has a timeout, reads only so much of a reply,
  and ends with the shell, even when the shell crashes. Terminals you opened stay.

## How it works

- The bar icon and the Sandboxes list read `sandboxd`'s Unix socket
  (`/daemon/health`, `/sandbox`, `/user-prompts`). This API is not documented by
  Docker, so a future `sbx` release may change it; sbxEnclave then shows the error
  instead of guessing.
- *Remove* and *Prune* use that socket too. They send the request `sbx rm` sends,
  `DELETE /sandbox/<name>`, with the ID of the sandbox you were asked about and
  without `force`. The daemon checks both as it removes: a sandbox that runs by
  then stays, and so does another one that has the name by now. `sbx rm` itself
  works outside a terminal only with `--force`, which skips that check, so only a
  sandbox the question called running is removed with `force`.
- Whether the usage reports are off comes from `sbx`'s settings file
  (`~/.config/sandboxes/sandboxes/settings.json`), read without running `sbx`.
  Only `"telemetry.disabled": true` counts, the form `sbx settings set` writes and
  `sbx` reads.
- Whether the daemon has applied it comes from `daemon-probe.sh`, which runs no
  `sbx`. `sandboxd` holds a lock on `sandboxd.lock` for as long as it runs, and
  writes its PID to `sandboxd.pid` before it reads its settings. A daemon that
  holds the lock and took it after the setting was saved has applied it. No daemon
  runs only when its folder is not there, or nobody holds the lock and its socket
  refuses connections. Anything in between counts as a daemon that has not
  applied it.
- Both are looked up where `sbx` puts them for the shell's environment
  (`XDG_STATE_HOME`, `XDG_CONFIG_HOME`, `DOCKER_SANDBOXES_APP_NAME`). With
  `DOCKER_SANDBOXES_API` set, `sbx` uses another daemon, which reads its own
  settings, so sbxEnclave cannot tell whether it reports and asks you instead.
- Everything else goes through the `sbx` command line: `inspect`, `policy`, `secret`,
  `template`, `mcp`, `prune --dry-run`, `diagnose`, and the other actions you click.
- Two of these can do more than you clicked for, so sbxEnclave asks `sbx` right
  before, and without a clear answer they do not run. Removing a network rule needs
  `--force` outside a terminal, which also lets `sbx` restart a daemon that is not of
  its own build, as after an update, and stop every running sandbox: `sbx version`
  has to say that both are the same build. And `sbx secret rm --registry` removes the
  registry sign-in of `sbx` itself or the one every sandbox uses, whichever there is:
  `sbx secret ls` has to say that it is not the latter.
- Agent terminals open with the window class `org.omarchy.sbx.<agent>`, for
  example `org.omarchy.sbx.claude`, so window rules and window switchers can tell
  agents apart. Shells keep `org.omarchy.sbx`.
- *Prune* in sbxEnclave reads the dry run and the sandbox list afresh, asks with
  the exact names, and then removes them one by one. A sandbox that was started,
  replaced or protected meanwhile stays.
- `sbx daemon stop` and `restart` have no condition the daemon could check. So a
  sandbox that starts in the moment between sbxEnclave's last look and the command
  is stopped with the others.
- Demo mode (`demo on`) fills every tab with made-up sandboxes under `/home/demo`
  and runs nothing.

## License

[MIT](LICENSE)

Docker and Docker Sandboxes are trademarks of Docker, Inc. sbxEnclave is an
independent project and is not affiliated with or endorsed by Docker.
