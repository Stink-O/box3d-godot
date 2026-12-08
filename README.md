<p align="center">
  <img alt="Box3D for Godot" width="640" src="godot/branding/GodotBox3DLogo.svg">
</p>

# Box3D for Godot

**[Box3D](https://github.com/erincatto/box3d)**, Erin Catto's 3D rigid-body
physics engine, embedded in **[Godot 4](https://godotengine.org)** as a
GDExtension: drop in a `Box3DWorld`, add `Box3DBody` nodes, and simulate.

<p align="center">
  <a href="https://godotengine.org/download"><img alt="Godot 4.6+" src="https://img.shields.io/badge/Godot-4.6%2B-478cbf?logo=godotengine&logoColor=white"></a>
  <a href="https://github.com/Stink-O/box3d-godot/releases"><img alt="Latest release" src="https://img.shields.io/github/v/release/Stink-O/box3d-godot"></a>
  <a href="https://stinkysunstep.itch.io/box3d-godot"><img alt="Play in browser" src="https://img.shields.io/badge/itch.io-play%20in%20browser-fa5c5c?logo=itchdotio&logoColor=white"></a>
  <a href="https://github.com/Stink-O/box3d-godot/discussions"><img alt="Discussions" src="https://img.shields.io/badge/GitHub-discussions-24292f?logo=github"></a>
  <a href="LICENSE"><img alt="MIT license" src="https://img.shields.io/badge/license-MIT-blue"></a>
</p>

This is a fork of **[erincatto/box3d](https://github.com/erincatto/box3d)**. The
upstream engine sources are unchanged; everything Godot-specific lives in
**[`godot/`](godot/)**. The original Box3D README is preserved [below](#box3d).

> **Early and experimental.** Box3D itself is v0.1.0 and this binding is young:
> expect rough edges and API churn. It is a starting point to build on, not a
> production dependency.

**Contents:** [Features](#features) ·
[New in 0.7.0](#new-in-070) ·
[Changelog](godot/CHANGELOG.md) ·
[Browser demo](#try-it-in-a-browser-first) ·
[Getting started](#getting-started) ·
[Your own project](#add-box3d-to-your-own-project) ·
[Troubleshooting](#if-something-goes-wrong)

## Features

- **Near-complete API parity with upstream Box3D** across 24 documented
  classes: worlds; static/kinematic/dynamic bodies;
  box/sphere/capsule/cylinder/cone/convex-hull/triangle-mesh/height-field
  colliders; eleven joints (hinge, slider, distance, ball, fixed, motor, wheel,
  parallel, filter, motion lock, mover); contact and sensor events;
  ray/shape/overlap queries; two character controllers (a kinematic mover
  and a fully dynamic one); continuous collision; recording
  and replay; and live solver tuning. The gaps are deliberate and documented:
  upstream's external task-system hooks stay unbound for thread-safety, and
  the raw solver callbacks ship as the `Box3DContactRules` data table instead
  of script callbacks.
- **Feels native in the editor.** Every class carries in-editor documentation
  (F1 answers for the binding the way it does for a built-in node), and
  colliders and joints draw editor gizmos: a hinge shows its axis and limit
  arc before you ever press play.
- **One zip to install.** Every
  [release](https://github.com/Stink-O/box3d-godot/releases) ships one
  `addons/box3d/` zip with prebuilt libraries for Windows, Linux, macOS,
  Android and web; unzip it next to your `project.godot` and restart Godot.
  A second zip is the whole demo project, ready to open in Godot. Building it
  yourself is one `scons` command, no prebuilt engine binary required.
- **An 86-sample browser demo**: stacks, a ragdoll, a drivable car, joints,
  queries, determinism showcases and toys, organised by category, with a
  physics-engine selector that reruns any sample on Godot Physics or Jolt for
  side-by-side comparison.
- **Runs on Android** (arm64 + x86_64), verified on real hardware under
  Vulkan, with touch controls and a mobile-scaled UI. Toolchain walkthrough:
  [`godot/ANDROID_BUILD.md`](godot/ANDROID_BUILD.md).

## New in 0.7.0

- **Old recordings no longer load.** Upstream bumped the snapshot and
  recording formats when it removed per-body motion locks, so `.b3rec` files
  made with 0.6.0 or earlier are refused. Record them again. This is why the
  version jumps to 0.7.0.
- **Upstream synced** to c49bcc6: the dynamic mover, motion locks as a
  joint, mover/pogo/tire joints, ghost-collision reduction on meshes, the
  pull-model task API, vehicle tech and many fixes.
- **`Box3DDynamicCharacter`**, upstream's new character controller: a real
  dynamic capsule body that walks on a pogo spring, so it climbs steps,
  rides platforms, gets pushed and pushes back. Set `move_input`, call
  `jump()`.
- **New joints:** `Box3DMotionLockJoint` (lock a body to the world or another
  body along chosen axes, including 2D motion) and `Box3DMoverJoint` (drive a
  body to a target velocity with a force cap).
- **Body locks changed underneath.** `lock_linear_*` / `lock_angular_*` keep
  working, but Box3D now implements them as fixed rotation plus a motion lock
  joint. Linear locks now hold a position (the old ones only stopped
  velocity), and locking exactly one rotation axis is no longer supported
  (it warns and is ignored).
- `Box3DHingeJoint.max_spring_torque` now uses Box3D's own spring cap
  instead of a hidden helper joint.
- `Box3DCollision.collide_triangle_and_hull()` ignores `triangle_flags`
  (upstream dropped them).
- **14 new samples:** Dynamic Mover (upstream's full playground for the new
  character), Raycast Vehicle, Motion Lock Joint, Locked Joints, Far Motion
  Lock, Translation Locked Platform, Spherical Motor Frame, Bollard Twist
  Spring, Hinge Joint Motors, Bricard Linkage, Turning Platform, Rolling
  Deck, Bullet Thin Plate and Wedged Sphere.
- **Smoother motion on fast screens.** Labels, wheels, ropes and debug lines
  in the demo no longer trail a ghost behind the bodies they follow on
  120 Hz+ displays, and the demo's physics jitter fix is off as Godot
  advises with interpolation. `Box3DWorld` now warns in the Scene dock when a
  project's settings would make bodies judder, and the addon README explains
  the fix for your own followers.

Earlier releases: see the [changelog](godot/CHANGELOG.md).

## Try it in a browser first

**[Play it on itch.io](https://stinkysunstep.itch.io/box3d-godot)**: the demo
in a browser, no download, multi-threaded solver, full-size scenes. Desktop,
Android and iOS all run that threaded build there. The same build is
downloadable from [Releases](https://github.com/Stink-O/box3d-godot/releases)
as `box3d-demo-web-threaded.zip` if you want to host your own; it needs a host
that sends cross-origin isolation headers (COOP/COEP), which plain static
hosting does not. To run the same demo natively, `0-box3d-demo-project.zip` on
the same release is the whole project ready to open in Godot.

**It is a preview, not the real thing.** Running the demo in Godot is the
intended way and the only one that shows the binding at full speed. The browser
build is slower on purpose and by circumstance: WebAssembly costs something over
native, and it renders through the Compatibility (WebGL2) renderer because
Godot 4.7 has no WebGPU. Judge performance from a desktop run, not from the
page. Determinism on wasm is unverified, so the browser build is not a
reference for behaviour.

## Getting started

Never used a GDExtension before? This walks the whole way, from nothing
installed to a crate falling onto a floor. **You do not need a compiler.** The
extension is a small prebuilt library that you download and drop into a folder.
Building it yourself is optional and covered in
[Building](godot/README.md#building).

> [!TIP]
> **Just want to run the demo?** Install [Godot 4.7](https://godotengine.org/download),
> download `0-box3d-demo-project.zip` from the
> [latest release](https://github.com/Stink-O/box3d-godot/releases/latest),
> unzip it, then open `box3d-demo/project.godot` in Godot (or press **Scan** in the
> project manager and point it at the unzipped folder) and press play. That zip
> is the whole demo with the extension already inside, so steps 2 to 4 below
> are only for people who want the repository too.

The short version with the repository: install Godot 4.7, get this
repository, download the addon zip from
[Releases](https://github.com/Stink-O/box3d-godot/releases) and unzip it into
`godot/demo/`, open `godot/demo/project.godot`, press play. The long version:

<details>
<summary><b>Step 1: install Godot 4.7</b></summary>

Download it from [godotengine.org/download](https://godotengine.org/download).
Godot is a single executable with no installer: unzip it and run it. The normal
(non-.NET) download is the simplest choice.

**The version matters.** The extension itself loads in Godot 4.6 or newer, and
4.5 and earlier will refuse it. The demo project was made in 4.7, so use 4.7
to open it. If in doubt, check `Help > About` in the editor.
</details>

<details>
<summary><b>Step 2: get this repository</b></summary>

Either clone it:

```sh
git clone https://github.com/Stink-O/box3d-godot
```

or, if you do not use git, open the
[repository page](https://github.com/Stink-O/box3d-godot), click the green
**Code** button and choose **Download ZIP**, then unzip it somewhere.
</details>

<details>
<summary><b>Step 3: download the addon zip</b></summary>

Go to [Releases](https://github.com/Stink-O/box3d-godot/releases), open the
newest one and look under **Assets**. Download
`box3d-addon-v<version>.zip`. That one file holds the library for every
platform: Windows, Linux, macOS, Android and web. There is nothing to pick.

**macOS: one Terminal command is required.** The library is universal (Apple
Silicon and Intel) and is built and put through the full test suite on a Mac
by GitHub Actions for every release, but it is not signed by Apple. macOS
quarantines anything downloaded through a browser and blocks the library:
Godot starts with every Box3D node missing, and macOS may offer to move the
library to the Trash. Do not accept that; if you already did, unzip again.
After unzipping, and before opening the project in Godot, run this in
Terminal:

```sh
xattr -dr com.apple.quarantine path/to/your/project/addons/box3d
```

Confirmed on Apple Silicon: after this command Godot loads the addon
normally. For the demo project zip, run it on the unzipped `box3d-demo`
folder instead.

Windows note: the DLLs are cross-compiled from Linux and have never been run on
Windows by the author. They may work fine, but they are untested. If Windows
SmartScreen or your antivirus flags a downloaded DLL, that is the usual
unsigned-binary warning rather than a sign of a problem.
</details>

<details>
<summary><b>Step 4: unzip it into the demo</b></summary>

Unzip the file into this folder inside the repository:

```
box3d-godot/godot/demo/
```

so that the result is `godot/demo/addons/box3d/`. That folder already exists
in the repository with the manifest (`box3d.gdextension`) and the icons; the
zip adds the `bin/` folder with the libraries. Do not rename anything: the
manifest names each library character for character.

When you are done the folder looks like this:

```
godot/demo/addons/box3d/
  box3d.gdextension
  LICENSE
  README.md
  bin/
    libbox3d_godot.linux.template_debug.x86_64.so
    libbox3d_godot.linux.template_release.x86_64.so
    libbox3d_godot.windows.template_debug.x86_64.dll
    ...
  icons/
```

**Why two files per platform?** The `template_debug` one is what the Godot
editor itself loads, so it is the one you need to press play. The
`template_release` one is used when you export a finished game.
</details>

<details>
<summary><b>Steps 5 and 6: open the project and press play</b></summary>

Start Godot. On the Project Manager screen click **Import**, browse to
`box3d-godot/godot/demo/project.godot`, and open it. Godot will import the
assets once, which takes a moment the first time.

Hit **F5** (or the play button, top right). The demo opens on its first sample.
The **Samples** button in the top bar drops down the full list, grouped by
category and marking the sample you are on.
</details>

The controls worth knowing straight away:

- **Left-click and drag** grabs a body at the exact point you clicked and lets
  you throw it. While holding one, the **scroll wheel** reels it closer or
  pushes it further away.
- **Hold right mouse** to fly the camera with **W A S D**, plus **Q** and **E**
  for down and up, and **Shift** to move faster.
- **Hold F** to charge a shot and release to fire a ball from the camera. The
  longer you hold, the harder it goes. The **Shot** selector in the top bar
  swaps the ball for a fused bomb or a ragdoll.
- The **Settings** button opens a panel on the right: solver tuning, debug
  draw, the recorder, and an engine selector that reruns the same sample on
  **Godot Physics** or **Jolt**, which is the quickest way to see what the
  binding is actually doing.

## Add Box3D to your own project

Once the demo runs, using the extension in a project of your own is three
steps.

**1. Unzip the addon zip next to your `project.godot`**, so that your project
contains `addons/box3d/`. (Or copy `godot/demo/addons/box3d/` from the
repository, which is the same folder.) The manifest's paths are relative to
`res://addons/box3d/`, so the folder must keep that name and nothing needs
editing.

Which release fits your Godot:

| Box3D for Godot | Godot |
| --- | --- |
| 0.4.4 and newer | 4.6 and newer |
| 0.4.3 and older | 4.7 and newer |

**2. Restart Godot.** Extensions are loaded at startup, so a project that was
already open will not see a newly added one until you close and reopen it.

**3. Check that it worked.** Add a new node and type `Box3DWorld` into the
search box. If it appears, the extension is loaded. If it does not, see the
troubleshooting table below.

Now make something fall. Create a `Node3D`, attach this script, and press play:

```gdscript
extends Node3D

func _ready() -> void:
    # Everything physical has to live under a Box3DWorld.
    var world := Box3DWorld.new()
    add_child(world)

    var ground := Box3DBody.new()
    ground.body_type = Box3DBody.STATIC   # static bodies never move
    ground.box_size = Vector3(20, 1, 20)
    ground.position = Vector3(0, -0.5, 0)
    ground.auto_visual = true             # give it a mesh so you can see it
    world.add_child(ground)

    var crate := Box3DBody.new()          # dynamic is the default
    crate.position = Vector3(0, 5, 0)
    crate.auto_visual = true
    world.add_child(crate)
```

You will need a `Camera3D` pointed at the origin to see it, and a light such as
a `DirectionalLight3D` so the shapes are not flat black. `auto_visual` is a
convenience that generates a mesh matching the collider, which is handy while
learning; for real work you add your own `MeshInstance3D` children.

From here, [`godot/README.md`](godot/README.md) documents every node, property
and joint.

## If something goes wrong

| What you see | What it usually means |
| --- | --- |
| `Box3DWorld` is not in the node list | The addon is missing, in the wrong folder, or renamed. The folder must be `addons/box3d/` next to `project.godot`, with `box3d.gdextension` and `bin/` inside it. Restart Godot after adding it. |
| An error about the extension needing a newer version | You are on Godot 4.5 or earlier. Install 4.6 or newer (4.7 for the demo project). |
| It works in the editor but the exported game crashes on start | The `template_release` library is missing. Export uses that one, the editor uses `template_debug`. |
| Godot loads but every sample is empty | The project was opened before the library was added. Close the project and reopen it. |
| On macOS, every Box3D node is missing, or macOS says the library cannot be verified | macOS quarantined the downloaded library, as it always does for a browser download. Unzip again if macOS moved it to the Trash, run `xattr -dr com.apple.quarantine` on the `addons/box3d` folder, and restart Godot (see Step 3). |
| A downloaded `.dll` is flagged by antivirus | Expected for unsigned binaries. These particular DLLs are also untested on Windows. |

**Building upstream's CMake samples on Linux.** The Godot extension does not
need this, but `cmake --preset linux-release` (see
[Building all platforms](#building-all-platforms) below) also builds Box3D's
own samples app, and that needs some system packages:

```sh
sudo apt-get install libgl1-mesa-dev libx11-dev libxi-dev libxcursor-dev libgtk-3-dev
```

GTK3 is for the samples' Replay file dialog
([nativefiledialog-extended](https://github.com/btzy/nativefiledialog-extended)).
Without it, configuring fails with
`The following required packages were not found: gtk+-3.0`. To build only the
library, configure with `-DBOX3D_SAMPLES=OFF`. [Building for
Linux](#building-for-linux) with `build.sh` builds the samples too, so it needs
the same packages.

**Full docs:** see [`godot/README.md`](godot/README.md). Questions, ideas
and anything else: [Discussions](https://github.com/Stink-O/box3d-godot/discussions).

Inspired by the [`box3d-unity`](https://github.com/timskap/box3d-unity) binding,
which does the same for Unity.

> [!IMPORTANT]
> **Want to run the demo in Godot?** Download **`0-box3d-demo-project.zip`** from the [latest release](https://github.com/Stink-O/box3d-godot/releases/latest), unzip it, then either open `box3d-demo/project.godot` in Godot 4.7, or press **Scan** in the Godot project manager and point it at the unzipped folder. Press play. Nothing else to install.
>
> **Want Box3D in your own project?** Download **`box3d-addon-v<version>.zip`** from the same release and unzip it next to your `project.godot`, then restart Godot.

---

<sub>The rest of this file is the upstream Box3D README.</sub>

# Box3D

[![Build Status](https://github.com/erincatto/box3d/actions/workflows/build.yml/badge.svg)](https://github.com/erincatto/box3d/actions)
[![CLA assistant](https://cla-assistant.io/readme/badge/erincatto/box3d)](https://cla-assistant.io/erincatto/box3d)

![Box3D Logo](https://box2d.org/images/logo.svg)

Box3D is a 3D physics engine for games.

[![Introducing Box3D](https://img.youtube.com/vi/jr_Fzl2XwKU/maxresdefault.jpg)](https://www.youtube.com/watch?v=jr_Fzl2XwKU)

## Features

### Collision

- Continuous collision detection
- Contact events
- Convex hulls, capsules, spheres, triangle meshes, and height fields
- Multiple shapes per body
- Collision filtering
- Ray casts, shape casts, and overlap queries
- Sensor system
- Character mover

### Physics

- Robust _Soft Step_ rigid body solver
- Continuous physics for fast translations and rotations
- Island based sleep
- Revolute, prismatic, distance, motor, weld, and wheel joints
- Joint limits, motors, springs, and friction
- Joint and contact forces
- Body movement events and sleep notification

### System

- Data-oriented design
- Written in portable C17
- Extensive multithreading and SIMD
- Optimized for large piles of bodies
- Cross platform determinism
- Recording and replay

### Samples

- Uses sokol to run with D3D11 on Windows, Metal on macOS, and OpenGL 4.5 on Linux.
- Graphical user interface with imgui.
- Many samples to demonstrate features and performance.

## Building all platforms

- Install [CMake](https://cmake.org/)
- Install [git](https://git-scm.com/)
- Ensure these run from the command line

## Building with CMake presets (recommended)

This uses the presets in `CMakePresets.json`.

- Windows: `cmake --preset windows` then `cmake --build --preset windows-release`
- Linux: `cmake --preset linux-release` then `cmake --build --preset linux-release`
- macOS: `cmake --preset macos` then `cmake --build --preset macos-release`
- Windows MinGW: `cmake --preset mingw-release` then `cmake --build --preset mingw-release`

Run the samples app (must be in the Box3D directory).

- Windows: `.\build\bin\Release\samples.exe`
- Linux: `./build/bin/samples`
- macOS: `./build/bin/Release/samples`

## Building for Visual Studio

- Install [Visual Studio](https://visualstudio.microsoft.com/)
- Run `build_vs2026.bat`
- Open and build `build/box3d.slnx`

## Building for Linux

- Run `build.sh` from a bash shell
- Results are in the build sub-folder

## Building for Xcode

- mkdir build
- cd build
- cmake -G Xcode ..
- Open `box3d.xcodeproj`
- Select the samples scheme
- Build and run the samples

## Building for Web

- [Emscripten SDK](https://emscripten.org/docs/getting_started/downloads.html)
- `emcmake cmake -B build -DBOX3D_SAMPLES=OFF`
- `cmake --build build`

Box3D uses SSE2 with WebAssembly. Define `BOX3D_DISABLE_SIMD` to disable SSE2.

## Building and installing

- mkdir build
- cd build
- cmake ..
- cmake --build . --config Release
- cmake --install . (might need sudo)

## Using Box3D in your project

The core library has no dependencies beyond the C runtime (and `libm` on Unix). Linking it
gives you the `box3d::box3d` target.

I recommend to use FetchContent:

```cmake
include(FetchContent)
FetchContent_Declare(box3d
  GIT_REPOSITORY https://github.com/erincatto/box3d.git
  GIT_TAG v0.1.0)
FetchContent_MakeAvailable(box3d)

target_link_libraries(my_app PRIVATE box3d::box3d)
```

For a vendored copy or git submodule, point `add_subdirectory` at it:

```cmake
add_subdirectory(extern/box3d)

target_link_libraries(my_app PRIVATE box3d::box3d)
```

To use a copy installed with `cmake --install`, find the package:

```cmake
find_package(box3d 0.1 REQUIRED)

target_link_libraries(my_app PRIVATE box3d::box3d)
```

See [`docs/hello.md`](docs/hello.md) for a minimal first program.

## Compatibility

The Box3D library and samples build and run on Windows, Linux, and Mac.

Box3D only supports 64-bit desktop platforms. 32-bit builds, such as Win32, are not supported.

You will need a compiler that supports C17 to build the Box3D library.

You will need a compiler that supports C++20 to build the samples.

Box3D uses SSE2, AVX2, and Neon (AArch64) SIMD math to improve performance. This can be disabled by
defining `BOX3D_DISABLE_SIMD`. SSE2 is automatically used as a fallback when the CPU doesn't support
AVX2.

## Documentation

The user manual lives in [`docs/`](docs/) and is built with Doxygen. Enable the `BOX3D_DOCS` CMake option and build the `doc` target.

## Community

- [Discord](https://discord.gg/NKYgCBP)

## Contributing

See the [contribution guidelines](https://github.com/erincatto/box3d/blob/main/CONTRIBUTING.md).

## Giving feedback

Please file an issue or start a chat on discord. You can also use [GitHub Discussions](https://github.com/erincatto/box3d/discussions).

## License

Box3D is developed by Erin Catto and uses the [MIT license](https://en.wikipedia.org/wiki/MIT_License).

## Sponsorship

Support development of Box3D through [Github Sponsors](https://github.com/sponsors/erincatto).

Please consider starring this repository and subscribing to my [YouTube channel](https://www.youtube.com/@erin_catto).

## LLM Usage

LLMs are used in the following areas:

- unit tests
- samples app
- migrating code between Box2D and Box3D
- build configuration
- code reviews
- benchmarking

Elsewhere all code is developed and written by me. I take responsibility for every line of code in Box2D/3D.
