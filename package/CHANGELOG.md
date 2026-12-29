# Releases of the fork giang17/yabridge

The first paragraph of an entry is what the GitHub feed shows of the release text (about 200
characters). What upstream changed is described in the `CHANGELOG.md` of the root directory.
`.github/workflows/release.yml` takes the text of a new release from here.

## [5.1.1-giang17.4]

Kontakt keeps its instruments when REAPER for Linux opens a project saved with REAPER for Windows,
and plugins with long names load.

Install and verify: at the end.

**Changes since 5.1.1-giang17.3**

- VST3: `setState()` and `getState()` of `IComponent` and `IEditController` are told apart. A project saved
  with REAPER for Windows holds an empty controller state for Kontakt. yabridge passed it on as the
  state of the whole plugin, and Kontakt dropped the instrument it had just loaded. Tested with
  projects from REAPER for Windows for Kontakt 6, which plays again, and Kontakt 7, which keeps its
  state, and with a Kontakt 8 project whose controller state was emptied, which plays again. The change is
  from [Cabinet](https://github.com/Mark12870/cabinet) by Marek Ryšavý.
- VST3: the audio buffers are set up again when only the bus layout changes and the total size stays the
  same (from upstream pull request 555 by esazhin). In a build with bounds checks, REAPER ended without
  this change when Kontakt 8 loaded a state of Kontakt 6.
- VST2, VST3 and CLAP: long plugin names are shortened in socket paths (from Cabinet by Marek Ryšavý,
  upstream issue 387). With a name of 45 characters, Dexed (VST3) did not load ("File name too long") and now does.

Projects saved with this release hold an empty controller state for Kontakt, as on Windows. An older
yabridge opens Kontakt empty from them.

**Known problems, not solved by these changes**

- A VST3 plugin with umlauts in its file name does not load.
- u-he Filterscape and ACE can end or stand still in REAPER when their editor is opened; seen on a
  virtual display without a GPU.
- u-he Diva can end its plugin host when several DAWs load it at the same time.

The package is installed as before and has the same requirements, see the entry of 5.1.1-giang17.1 and
the [start page](https://github.com/giang17/yabridge#getting-it).

## [5.1.1-giang17.3]

REAPER ends when it is closed with Kontakt 8 loaded. Before, it often kept running
until the plugin host was killed.

Install and verify: at the end.

**Changes since 5.1.1-giang17.2**

- VST2, VST3 and CLAP: the plugin host ends at once when the DAW unloads the plugin, and the DAW waits
  at most three seconds for it. Before, Wine could still run the plugin's own exit code, and
  Kontakt 8 can wait there forever because all its other threads have already ended. REAPER did not end
  in 9 of 15 runs with Kontakt 8, and ended in all 9 runs with this change. Ardour's plugin scanner hung
  with Kontakt 8 in 1 of 4 runs, and in none of 4 with this change.
  The approach is the one of [vstenv](https://github.com/dguedry/vstenv). Bitwig Studio was not tested
  with this change.

**Known problems, not solved by this change**

- u-he Filterscape and ACE can end or stand still in REAPER when their editor is opened; seen on a
  virtual display without a GPU.
- u-he Diva can end its plugin host when several DAWs load it at the same time.

The package is installed as before and has the same requirements, see the entry of 5.1.1-giang17.1 and
the [start page](https://github.com/giang17/yabridge#getting-it).

## [5.1.1-giang17.2]

REAPER no longer hangs with u-he Diva (VST3), a DAW goes on when an editor cannot be opened, and
1500 parameter changes in a row take about 30 ms instead of 236.

Install and verify: at the end.

**Changes since 5.1.1-giang17.1**

- VST3: calls of the host such as `activateBus()`, and closing the editor, are handled while the
  plugin is asking for a new editor size (upstream pull request 548 by shrippen, with an added null
  pointer check). REAPER hung when u-he Diva was inserted together with other plugins, and when its
  editor was closed right after opening.
- VST2, VST3 and CLAP: the host is told when an editor cannot be opened, and the reason is logged.
  Without an X11 window from Wine the plugin host ended, and REAPER with it (upstream issue 552).
- VST2: a request of the host that arrives after the plugin was closed is answered without calling the
  plugin. REAPER, which polls plugins all the time, ended now and then when Serum was removed.
- The threads for calls that the other side may answer with calls of its own are reused. A test
  plugin needed 236 ms for 1500 `performEdit()` calls in REAPER and now needs about 30 ms. Omnisphere 3
  was reported to freeze for about 10 seconds when a patch is selected (upstream issue 523); it was not
  tested with this change.
- For builds from source: the 64-bit plugin host is built with `-maccumulate-outgoing-args`. With
  `-march=x86-64-v3` GCC 13 generated wrong code, and Kilohearts VST3 plugins crashed or hung while
  loading (upstream issue 547). The package of 5.1.1-giang17.1 is not affected.

**Known problems, not solved by these changes**

- u-he Filterscape and ACE can end or stand still in REAPER when their editor is opened; seen on a
  virtual display without a GPU.
- u-he Diva can end its plugin host when several DAWs load it at the same time.

The package is installed as before and has the same requirements, see the entry of 5.1.1-giang17.1 and
the [start page](https://github.com/giang17/yabridge#getting-it).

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

