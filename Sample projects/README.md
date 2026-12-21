# Sample projects

Open this folder in Circuits to browse all five boards and 13 schematic sheets. To concentrate on one design, open its subfolder. These are separate test inputs and are excluded from the shipping app.

| Folder | Layers | Parts | PCB nets | Sheets | Try this |
| --- | ---: | ---: | ---: | ---: | --- |
| ecc83 | 2 | 15 | 9 | 1 | Start here. Turn the board over, select a through-hole pad and compare its placement with the schematic. |
| stickhub | 2 | 94 | 45 | 1 | Zoom into the USB contacts and compare the front and back. Toggle component bodies. |
| interf_u | 2 | 25 | 110 | 1 | Inspect the routing and browse nets by keyboard. The source sheet contains an embedded image that Circuits omits. |
| pic_programmer | 2 | 63 | 34 | 2 | Open Both and follow the sockets sheet from the overview. |
| video | 4 | 189 | 371 | 8 | Use Stack and follow a signal through vias. Click 371 nets, filter for RAM and walk the results with the arrow keys. |

The counts above are Circuits 0.2's interpretation of the files. Unconnected pads are excluded from the net count. StickHub and pic_programmer each have two special pads for which the viewer uses bounding shapes. Bus connections and unnamed wires may be incomplete. The external 3D model libraries are separate from these designs.

## Credits and license

These are unmodified board, project and schematic files by the KiCad demo authors and contributors. Original author and title-block credits remain in the files. The designs came from the [KiCad source mirror](https://github.com/KiCad/kicad-source-mirror/tree/master/demos) on 20 December 2026. Each folder corresponds to the same folder under demos in that repository. The included Git-blobs.txt records exact upstream Git blob IDs.

The KiCad project licenses the demo files under [Creative Commons Attribution-ShareAlike 4.0 International](https://creativecommons.org/licenses/by-sa/4.0/). The upstream LICENSE.README and LICENSE.CC-BY-SA-4.0 are included. This collection omits ancillary outputs and library files. No affiliation or endorsement by KiCad is implied.
