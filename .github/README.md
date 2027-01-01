# yabridge, giang17's fork

A fork of [robbert-vdh/yabridge](https://github.com/robbert-vdh/yabridge), which runs Windows
VST2, VST3 and CLAP plugins in Linux hosts. The branch `master` is upstream's `master` with the
changes below on top.

**Usage, configuration, known issues and building are described in the
[original README](../README.md).** Its links to releases and distribution packages lead to
upstream's builds, which do not contain these changes.

## What is different

The changes to the bridges are in those for VST2, VST3 and CLAP. yabridgectl names the version of the fork,
and its messages link to this repository.

| Change | What it is for |
|---|---|
| VST3: `IConnectionPoint::connect()`, `setComponentState()`, `setComponentHandler()` and `setHostContext()` of the plugin run on its GUI thread | Serum 2: the on-screen keyboard did not show notes, and visualisations were frozen or slow |
| VST3: `restartComponent()` is passed to the host on the thread whose call into the plugin is still waiting ([upstream pull request 551](https://github.com/robbert-vdh/yabridge/pull/551)) | Bitwig Studio: bx_boom V3 froze when switching between its A/B/C/D slots |
| VST3: the same for a `restartComponent()` from within `setComponentState()`, suggested by khughitt | Bitwig Studio: a new change was recorded after every undo with plugins that do this |
| VST3: the host's setup calls, such as `activateBus()`, and closing the editor no longer wait for a plugin that is asking for a new editor size ([upstream pull request 548](https://github.com/robbert-vdh/yabridge/pull/548) by shrippen, with an added null pointer check) | REAPER: froze when u-he Diva was inserted together with other plugins, or when its editor was closed right after opening |
| CLAP: the host's calls into the plugin and the plugin's callbacks are handled while the other side is waiting ([upstream pull request 554](https://github.com/robbert-vdh/yabridge/pull/554)) | Bitwig Studio and REAPER: Dexed and u-he Filterscape often froze while being inserted with their editors open, Dexed also while the project was being saved |
| CLAP: a plugin may unregister a timer from within `on_timer()` (same pull request) | REAPER: the plugin host ended with u-he Filterscape |
| VST2, VST3 and CLAP: the host is told when an editor cannot be opened ([upstream issue 552](https://github.com/robbert-vdh/yabridge/issues/552)) | The plugin host and the DAW ended when Wine had no X11 window for the editor |
| The 64-bit plugin host is built with `-maccumulate-outgoing-args` ([upstream issue 547](https://github.com/robbert-vdh/yabridge/issues/547)) | Kilohearts VST3 plugins crashed or hung while loading when yabridge was built with `-march=x86-64-v3` |
| The threads for calls that the other side may answer with calls of its own are reused ([upstream issue 523](https://github.com/robbert-vdh/yabridge/issues/523)) | VST3: 1500 `performEdit()` calls in a row took 236 ms and now take about 30 ms. Omnisphere 3 was reported to freeze for about 10 seconds when a patch is selected |
| VST2, VST3 and CLAP: the plugin host ends at once when the DAW unloads the plugin, and the DAW waits at most three seconds for it. The approach is the one of [vstenv](https://github.com/dguedry/vstenv) | REAPER often kept running after it was closed with Kontakt 8 loaded |
| VST3: `setState()` and `getState()` of `IComponent` and `IEditController` are told apart (from [Cabinet](https://github.com/Mark12870/cabinet) by Marek Ryšavý) | REAPER: Kontakt 6 and 8 opened empty and silent from projects saved on Windows |
| VST3: the audio buffers are set up again when only the bus layout changes (from [upstream pull request 555](https://github.com/robbert-vdh/yabridge/pull/555) by esazhin) | Kontakt 8 could make yabridge read past the end of a list while a project loads |
| Long plugin names are shortened in socket paths (from Cabinet by Marek Ryšavý, [upstream issue 387](https://github.com/robbert-vdh/yabridge/issues/387)) | Plugins with a name of about 40 characters or more did not load |

[All differences as a diff](https://github.com/robbert-vdh/yabridge/compare/master...giang17:yabridge:master)

## Getting it

The [releases](https://github.com/giang17/yabridge/releases) have a package for x86_64 with
everything in it: the libraries, the plugin hosts for 64-bit and 32-bit plugins, and yabridgectl.
It needs glibc 2.30 or newer (Ubuntu 20.04, Debian 11) and Wine.

```shell
tar -xf yabridge-5.1.1-giang17.4-x86_64.tar.xz
./yabridge-5.1.1-giang17.4-x86_64/install.sh
```

`install.sh` puts it into `~/.local/share/yabridge`, where yabridge and yabridgectl look for it. Run
it as the user who runs the DAW, without sudo.

- A yabridge that is already there is saved, and `install.sh --restore` brings it back.
- If yabridge is installed as a package of the distribution, the script stops and says how to remove
  it: that one would be used instead.
- It shows which Wine yabridge will run, and whether that Wine can run 32-bit plugins. They need a
  Wine with a 32-bit Unix part (`i386-unix`), such as WineHQ's packages.
- The plugin directories are left alone. Run `~/.local/share/yabridge/yabridgectl sync` afterwards, or
  start the script with `--sync`. How to set up plugins for the first time is described under
  [Usage](../README.md#usage), from step 2 on.
- `--dry-run` shows what would be done, `--uninstall` removes it again.

### With a Wine that is not in `PATH`

yabridge runs the program named by `WINELOADER`, otherwise `wine` from `PATH`. The variable has to be
set for the DAW and for yabridgectl. With a
[build of giang17/wine](https://github.com/giang17/wine/releases) that was unpacked in `/opt`:

```shell
export WINELOADER=/opt/wine-d2d1-dcomp-<version>/bin/wine
~/.local/share/yabridge/yabridgectl sync
reaper
```

An `export` in `.bashrc` only reaches programs started from a terminal. For a DAW started from the
desktop menu, set the variable in its menu entry: `Exec=env WINELOADER=<path>/bin/wine reaper`. Without
it yabridge uses the `wine` in `PATH` and shows no message; the log names it as `wine version` when the
DAW runs with `YABRIDGE_DEBUG_FILE=/tmp/yabridge.log`.

yabridge uses the Wine prefix a plugin is installed in. Use the same Wine to install the plugins:
another version updates the prefix when it is started there. The builds of giang17/wine have no 32-bit
Unix part, so only 64-bit plugins work with them.

### Building

The source tarball of a release has all dependencies in it and builds without network access, see
[Building](../README.md#building). `package/package.sh` makes the package.

## Reporting problems

Problems with this fork belong in [its issue tracker](https://github.com/giang17/yabridge/issues).
Please report them upstream only if they also occur with an upstream build.

Related: [giang17/wine](https://github.com/giang17/wine), a Wine fork for Windows audio plugins.
yabridge is licensed under the [GPL 3.0](../COPYING).
