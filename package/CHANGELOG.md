# Releases of the fork giang17/yabridge

The first paragraph of an entry is what the GitHub feed shows of the release text (about 200
characters). What upstream changed is described in the `CHANGELOG.md` of the root directory.
`.github/workflows/release.yml` takes the text of a new release from here.

## [5.1.1-giang17.1]

Mouse clicks in plugin windows work with Wine 9.22 and later. bx_boom V3 no longer freezes in Bitwig
Studio, nor do Surge XT and Dexed (CLAP) in REAPER. Ready-made binaries with an installer.

Install and verify: at the end.

This is the first release of the fork. It is upstream's `master` of November 2026 (`7529c2d6`, 72
commits after upstream's release 5.1.1) plus the changes of this fork.

**Changes of this fork**

- VST3: functions that a plugin expects on its GUI thread are called there. The on-screen keyboard
  of Serum 2 did not show notes, and visualisations were frozen or slow.
- VST3: `restartComponent()` reaches the host on the thread whose call into the plugin is still
  waiting. In Bitwig Studio, bx_boom V3 froze when switching between its A/B/C/D slots, and plugins
  that call it while their state is restored left a new change after every undo.
- CLAP: calls of the host into the plugin and callbacks of the plugin are handled while the other
  side is waiting. In REAPER, Surge XT and Dexed froze while being inserted with their editors open.
  Bitwig Studio was not tested with this change.
- CLAP: a plugin may unregister a timer from within `on_timer()`. The plugin host ended with u-he
  Filterscape in REAPER.
- `yabridgectl` names the version of the fork, and its messages link to this repository.

**From upstream, not in one of its releases yet** (selection)

- Mouse clicks in plugin GUIs did not register properly with Wine 9.22 and later.
- REAPER could end with an X11 error (`BadWindow`) when switching quickly between plugin editors.
- `yabridgectl` puts VST2 and VST3 plugins into the first directory of `LXVST_PATH`, `VST_PATH` and
  `VST3_PATH` if these are set. Files it made before stay in `~/.vst/yabridge` and `~/.vst3/yabridge`
  and have to be removed by hand.
- The options `editor_xembed` and `editor_coordinate_hack` are gone.

**Known problems, not solved by these changes**

- REAPER can hang with u-he Diva (VST3) when the plugin resizes its window while REAPER sets it up.
- u-he Filterscape and ACE can end or stand still in REAPER when their editor is opened; seen on a
  virtual display without a GPU.

**Package**

- `install.sh` installs into `~/.local/share/yabridge`, without sudo. It saves a yabridge that is
  there already, and `--restore` brings it back. It stops if yabridge is installed as a package of the
  distribution. `yabridgectl sync` is run only with `--sync`.
- Needs x86_64 and glibc 2.30 or newer. Built in the container of upstream's builds, with Wine 8.1.
- 32-bit plugins need a Wine with a 32-bit Unix part (`i386-unix`), such as the packages of WineHQ.
  The Wine packages of Fedora and Arch and the builds of giang17/wine have none; `install.sh` says so.
- The source tarball includes everything that is compiled in, and builds without network access.

