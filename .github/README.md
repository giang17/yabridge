# yabridge, giang17's fork

A fork of [robbert-vdh/yabridge](https://github.com/robbert-vdh/yabridge), which runs Windows
VST2, VST3 and CLAP plugins in Linux hosts. The branch `master` is upstream's `master` with the
changes below on top.

**Usage, configuration, known issues and building are described in the
[original README](../README.md).** Its links to releases and distribution packages lead to
upstream's builds, which do not contain these changes.

## What is different

The changes are in the VST3 and CLAP bridges.

| Change | What it is for |
|---|---|
| VST3: `IConnectionPoint::connect()`, `setComponentState()`, `setComponentHandler()` and `setHostContext()` of the plugin run on its GUI thread | Serum 2: the on-screen keyboard did not show notes, and visualisations were frozen or slow |
| VST3: `restartComponent()` is passed to the host on the thread whose call into the plugin is still waiting ([upstream pull request 551](https://github.com/robbert-vdh/yabridge/pull/551)) | Bitwig Studio: bx_boom V3 froze when switching between its A/B/C/D slots |
| VST3: the same for a `restartComponent()` from within `setComponentState()`, suggested by khughitt | Bitwig Studio: a new change was recorded after every undo with plugins that do this |
| CLAP: the host's calls into the plugin and the plugin's callbacks are handled while the other side is waiting | REAPER: Surge XT and Dexed froze while being inserted with their editors open |
| CLAP: a plugin may unregister a timer from within `on_timer()` | REAPER: the plugin host ended with u-he Filterscape |

[All differences as a diff](https://github.com/robbert-vdh/yabridge/compare/master...giang17:yabridge:master)

## Getting it

There are no releases of this fork yet. The
[automated builds](https://github.com/giang17/yabridge/actions/workflows/build.yml) have archives of
yabridge and yabridgectl for each push; downloading them needs a GitHub account. How to install
them is described under
[Installing a development build](../README.md#installing-a-development-build); the download links
there lead to upstream's builds.

## Reporting problems

Problems with this fork belong in [its issue tracker](https://github.com/giang17/yabridge/issues).
Please report them upstream only if they also occur with an upstream build.

Related: [giang17/wine](https://github.com/giang17/wine), a Wine fork for Windows audio plugins.
yabridge is licensed under the [GPL 3.0](../COPYING).
