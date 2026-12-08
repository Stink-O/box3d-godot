# Box3D for Godot

A Godot 4.6+ GDExtension wrapping [Box3D](https://github.com/erincatto/box3d),
Erin Catto's 3D rigid body physics engine: `Box3DWorld`, `Box3DBody`,
`Box3DCharacterBody`, `Box3DDynamicCharacter`, eleven joint types, recording and replay, and the query
and geometry helpers, all as ordinary nodes.

## Install

1. Unzip so that `addons/box3d/` sits next to your `project.godot`.
2. Start (or restart) Godot. Extensions load at startup.
3. Add a node and search for `Box3DWorld`. If it is listed, you are done.

The `bin/` folder holds every platform this release was built for (Windows,
Linux, macOS universal, Android arm64 and x86_64, and threaded web). Godot
exports only the library that matches the target, so the unused ones cost
nothing in your game. Requires Godot 4.6 or newer.

On macOS the library is not signed by Apple, so macOS blocks it after a
browser download (every Box3D node is missing, and macOS may offer to move it
to the Trash; do not). Before opening the project, run this in Terminal from
the project folder: `xattr -dr com.apple.quarantine addons/box3d`

The library the editor loads is the `template_debug` one; exported games use
`template_release`. Both are included.

## Project setting

Box3D's length scale lives in Project Settings under **Physics > Box 3D**
(`physics/box3d/length_units_per_meter`, default `1`; typing `length units`
in the Project Settings filter finds it). It applies to every
world in the game and is read once at startup, so restart the editor after
changing it. Leave it at `1` unless your game is not built in metres.

## Smooth motion on fast screens

Bodies move in physics ticks (60 per second by default). On a 120 Hz or
faster screen, moving bodies look juddery or leave a ghost trail unless
Godot blends them between ticks. Turn on **Project Settings > Physics >
Common > Physics Interpolation** and set **Physics Jitter Fix** in the same
section to `0`. A `Box3DWorld` shows a warning in the Scene dock until both
are set.

With interpolation on, anything you move every frame from `_process` to
follow a body (a name tag, a health bar, a rope mesh, a wheel) must read
where the body is drawn, `body.get_global_transform_interpolated()`, not
`body.global_position`, which is the last physics tick. Also set that
follower's `physics_interpolation_mode` to `Off`, since you already place it
every frame. Otherwise the follower hops behind the body it belongs to.

## Docs, demo, source

- Full node and property reference: https://github.com/Stink-O/box3d-godot/blob/main/godot/README.md
- Playable demo of every sample: https://stinkysunstep.itch.io/box3d-godot
- The same demo as a Godot project you can open: `0-box3d-demo-project.zip` on
  the release this zip came from, https://github.com/Stink-O/box3d-godot/releases
- Issues and source: https://github.com/Stink-O/box3d-godot
