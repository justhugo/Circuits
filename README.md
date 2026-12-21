# Circuits 0.3

**See through your board.** Follow a signal from the schematic to the copper, layer by layer.

A read-only macOS viewer for KiCad boards and schematics. This build runs on Apple silicon with macOS 15 or later. It works locally with no KiCad installation, external libraries or network services. The Datasheet link opens the URL supplied by a component in your browser.

The bundle identifier changed to net.artifiction.circuits for both targets. Reopen project folders to grant access in this build.

The Xcode project also includes a native iPad pilot. See **App-Store.md** for build status, platform differences, testing instructions and the release checklist.

## Explore a project

Drop a folder onto the window or press **⌘O**. Circuits discovers boards and schematic sheets in nested directories. You can also open a .kicad_pcb, .kicad_sch or .kicad_pro file. In the sandbox, choose the whole project folder to authorize access to linked files. A project entry point may prompt you to select that folder. For hierarchies that span directories, open their common parent folder.

Use **Board**, **Schematic** and **Both** to switch views. In Both, choose a child sheet to see its components on the board. Hover to locate the same part in both panes. Select a component to see its pins, then click a pin to trace its net. Choose a connection in the inspector to jump to the next component. Orange dots mark related sheets.

| Goal | Control |
| --- | --- |
| Find a component or net | ⌘F, enter a reference, value or net name, then press Return |
| Browse all components or nets | Click either count at the foot of the sidebar, or use ⌥⌘N or ⌥⌘P. Filter, then use ↑ and ↓ to highlight in place. Return focuses and Escape exits |
| Zoom at the pointer | Pinch or turn the mouse wheel |
| Focus | Double-click a part or trace, or press ⌘9 with a selection |
| Pan | Drag, scroll with two fingers or use arrow keys on the canvas |
| Restore fit | ⌘0 or click the percentage |
| Select a net | Click a track, wire or via, or Option-click a pad |
| Clear | Press Escape or click blank space |
| Switch views | ⌘1 for Board, ⌘2 for Schematic, ⌘4 for Both |
| Explore the stack | ⌘3, drag to turn through any angle, drag around the rim to roll, Space-drag or Shift-drag to pan, Option-arrow keys to turn by 10°, slider for spacing. Click the layer icon to close the stack or the millimetre reading to override thickness |
| Inspect one layer | Click its name. Click again to see all. The eye toggles a layer |
| Cycle layers or sheets | Left and right brackets |
| Return to either face | Top or Bottom above the board |
| Toggle approximate packages | ⌘B or the cube beside Stack |
| Show or hide the inspector | ⌘I |
| Copy a clean image | ⇧⌘C |
| Export a view | Share menu for 2× PNG or vector PDF, including both panes in Both |
| Reopen the current source from disk | ⌘R |

Zoom is relative to the fitted drawing. The scale bar applies to the board plane in the flat view. Saved views retain selection highlighting, camera framing and layer visibility without the controls.

## Scope of this build

- Circuits parses modern KiCad S-expressions directly. It reads numbered and named PCB nets, copper routes and arcs, pad geometry, vias, stored zone polygons, board outlines, common silkscreen graphics and embedded schematic symbols. Legacy .brd and .sch files, Gerbers and archives are outside this importer.
- Package bodies follow fabrication outlines or pad extents. The inspector reports the height source. Explicit footprint height fields take precedence. A selected project directory can supply BOM.csv with a Ref or Reference column and Package study or Dimensions (mm) in width × depth × height form. X and Y must agree with the footprint. Remaining heights, materials and lead details are estimates. Bottom components extend out from the back copper. The app does not load STEP or VRML models. The minimum stack height follows the board’s declared thickness, then a complete physical stackup, then 0.8 mm. Where available, the stackup sets relative inner copper positions. Extra spacing stretches those positions for inspection. The thickness override is local to the current board view. Reset returns to the automatic value.
- The board retains saved zone fills. Dashed outlines indicate zones without saved fills. Some custom pads use their bounding shapes. Not all KiCad drawing primitives, text effects, pad stacks, image elements or non-copper layers are rendered.
- Connections come from PCB pad nets, schematic pin numbers, wires, junctions and labels. Trace length sums planar segments and sampled arcs. It excludes via depth. A highlight indicates connectivity, with no electrical simulation or inference of current direction. Unnamed wires without a matching board, buses, repeated sheet instances and complex local naming may have incomplete links.
- Circuits is intended for visual review. Confirm manufacturing geometry, clearances, net assignments and electrical behavior in the original design tools before fabrication.

## Build and test

Run **./build.sh** from this folder with a current Swift toolchain and macOS SDK. This produces a sandboxed, locally ad-hoc-signed Circuits.app for the host architecture. The distributed build has no Developer ID signature or Apple notarization. macOS may restrict downloaded copies. Open **Circuits.xcodeproj** in Xcode for the Mac and iPad application targets. Package.swift remains available for Mac development. The build script packages the Finder document types and app icon.

Run **./test.sh** for self-contained tests. Pass a design path to **./test.sh** to exercise the importer and render diagnostic views in the local build directory. The integration tests can compare a matching Nets.csv and Assembly-all.csv when present. They are optional test inputs. No user designs are included. The separately licensed public demos are in Sample projects. Run ./test.sh "Sample projects" to exercise all five boards.

## Source map

- Reader, Board, Sheet and Project parse files and assemble a linked model.
- Drawing, Copper, Orbit, Packages, Paper and Export share one vector renderer between display and export.
- Studio and Surface manage selection, cameras, input and transitions.
- Circuits, Workspace, Sidebar and Inspector implement the native window, commands and panels.
- Tools/Icon.swift generates the app icon. Tests exercise parsing, coordinates, interaction and export.


## Accessibility

Use the View and Edit menus to find keyboard alternatives. The Mac canvas exposes VoiceOver values and actions. The inspector lists pin numbers, nets and endpoints as controls. The selected result has a checkmark and a selected accessibility state. Turning on Increase Contrast strengthens routing and removes the background dots. Reduce Motion disables animated camera moves. Full VoiceOver and keyboard-only testing is pending.

## Rebuilding icons

Run ./build.sh first. To update both Xcode resources, run the following commands in the source folder after changing Tools/Icon.swift.

~~~sh
.build/mark .build/Circuits.iconset iPad/Assets.xcassets/AppIcon.appiconset/Icon.png
cp .build/Circuits.icns Resources/Circuits.icns
~~~

## License and support

The original Circuits software is available under the [MIT License](LICENSE), including for commercial forks. The KiCad examples retain their own licenses and credits in [Sample projects](Sample%20projects/README.md). Select your own team and a unique bundle ID for a separately signed copy.

[Privacy policy](PRIVACY.md) · [Email support](mailto:circuits@artifiction.net)
