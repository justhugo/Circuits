# Circuits · App Store plan

**20 December 2026 · 0.2 (2) · Mac first, iPad pilot**

Start with a Mac beta. The app reads projects locally. The most useful evidence for a release decision is a short round of testing with unfamiliar boards, keyboard-only navigation and real VoiceOver users. Treat iPad as a separate test build until its touch interactions and document access have been exercised on a device.

## Try the builds

**Mac.** Open Circuits.app from the project folder. Choose **File → Open** and select the whole Sample projects folder. Selecting the folder grants access to linked files. Use the video board to try a dense four-layer stack. The downloadable build is ad hoc signed for Apple silicon on macOS 15 or newer. Gatekeeper may restrict a copy downloaded from another computer. Building the included source locally with ./build.sh is another option.

**Simulated iPad.** Open Xcode once and complete its requested component setup. Make sure an iPad simulator running iPadOS 17 or newer is available. In the separate simulator kit, double-click **Test-iPad.command**. It boots an available simulated iPad, installs the bundled simulator build and copies the five public demos to its app container on the first run. Select the booted iPad in Device Hub if needed. The source package includes the same launcher, which builds from source if there is no prebuilt app. Alternatively, open **Circuits.xcodeproj**, choose **Circuits iPad**, choose an iPad Simulator and press ⌘R. [Apple’s Device Hub guide](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub)

**Physical iPad.** Open the Xcode project, choose the Circuits iPad target and select your own Team under Signing & Capabilities. Use a unique bundle identifier if the proposed name is unavailable. Connect the iPad, follow the pairing and Developer Mode prompts, select it as the run destination and press ⌘R. A free Personal Team allows short local tests. Its provisioning profiles expire after seven days. For a longer beta distributed through TestFlight, use Apple Developer Program membership. [Membership comparison](https://developer.apple.com/support/compare-memberships/) · [Developer Mode](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device)

On iPad, put the unzipped demo folders in Files, then choose **Open Folder**. A single-file grant may exclude linked sheets. Drag with one finger to rotate a stack or move a flat drawing. Two fingers pan, pinch zooms, a twist rolls the board and a double tap changes the zoom. The iPad pilot includes Project, Nets, Parts, Both, Stack and layer isolation. It still needs the full Mac inspector, export flow, keyboard parity and device testing.

## Implemented and checked

- [x] A native Xcode project with shared schemes for macOS 15+ and iPadOS 17+, using the same KiCad importer, projection and vector drawing code. Version 0.2, build 2. No external package dependencies.
- [x] Mac [App Sandbox](https://developer.apple.com/documentation/security/app-sandbox) and hardened runtime. Open and export panels use user-selected file access. Recent items use read-only security-scoped bookmarks. The app requests no network entitlement. Checked reopening a selected project folder after quitting the Mac app.
- [x] Mac document types, an app category, generated Mac and iPad icons, and iPad Files support. The app bundles exclude the private project and public samples.
- [x] Platform-specific privacy manifests and in-app privacy explanations. File metadata checks use the user-selected files reason 3B52.1. Mac preferences use CA92.1. No tracking, account, advertising or analytics code. Confirm the final archive against [Apple’s required reasons](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitypereasons).
- [x] Mac accessibility labels, selected states, current part and net summaries, selection announcements, custom actions, checkmarks, layer visibility descriptions and keyboard controls. The canvas respects Increase Contrast and camera transitions respect Reduce Motion. The iPad canvas exposes descriptions and actions.
- [x] Automated geometry, net selection, hierarchy, PNG and PDF tests. Read all five public boards and 13 associated sheets. Walked 569 demo PCB nets and 58 on the supplied project. Compared the supplied board and sheets with 263 pin records and 81 placement records.
- [x] Debug and Release compilation in Xcode 27.3 for Mac, physical iPad and iPad Simulator with distribution signing disabled. The local Mac build passed strict code-signature verification. The Mac accessibility tree and keyboard interaction were checked in the running app.

**Open test dependency.** Xcode requested installation of system-wide device components on the test Mac. No system installation was performed. The iPad executable, launcher and interactions still need a live run. No Apple account changes, App Store Connect records, signed distribution archives or uploads were made.

## Before inviting testers

1. **Decide ownership.** Confirm the seller, billing model, target countries and whether Mac and iPad should share a purchase. Use the same app record and ID for a universal purchase. The current identifier, app.circuits.viewer, is provisional. Confirm the display name and identifier are available before registering them. [Universal purchase](https://developer.apple.com/support/universal-purchase/)
2. **Set up distribution.** Enroll or use an existing program team, assign App Store Connect roles and complete the applicable agreements. Paid distribution also requires banking and tax setup. Register the final identifier, select the team in Xcode and configure Apple distribution signing. Keep credentials and signing keys outside the source archive. [Developer account](https://developer.apple.com/help/account/basics/about-your-developer-account/) · [App records](https://developer.apple.com/help/app-store-connect/create-an-app-record/add-a-new-app/)
3. **Exercise file access.** Test cold launch, drag and drop, Finder Open With, direct board and schematic files, nested folders, project entry points, iCloud and external drives. Test moving, deleting and revoking access to a recent document. Check export cancellation, filenames, copy, reload and read-only permissions. Confirm the input files remain unchanged.
4. **Check fidelity and performance.** Compare representative boards and schematics with KiCad at high zoom. Profile the video demo during orbit and pinch. Track custom pads, embedded images, repeated hierarchical sheets, buses, zones and malformed files. The component bodies are visual approximations. Real STEP or VRML geometry remains a separate feature.
5. **Test accessibility.** With VoiceOver and Full Keyboard Access, open a folder, find a part, identify a pin, follow its net, change sheets, rotate the board, export and dismiss each panel. Test Reduce Motion, Increase Contrast, Differentiate Without Color, Voice Control, larger text and keyboard focus at narrow widths. Check external keyboards, multitasking and portrait on iPad. Measure contrast, review focus order and run Accessibility Inspector. Only declare features that pass every common task on each platform. [VoiceOver evaluation](https://developer.apple.com/help/app-store-connect/manage-app-accessibility/voiceover-evaluation-criteria/) · [Accessibility](https://developer.apple.com/accessibility/)
6. **Archive and validate.** Recheck the [current SDK requirements](https://developer.apple.com/app-store/submitting/) before upload. Increment the build number for each upload. Archive each shipping scheme for a generic device, inspect the privacy report and sandbox entitlements, validate with Organizer and retain the symbols. Upload to App Store Connect when authorized. Start with [internal TestFlight](https://developer.apple.com/testflight/) and review crashes and feedback before an external beta.

## Before submission

- [ ] Publish a support page and privacy policy. Add a direct privacy policy link in each app. Verify the contact and policy URLs work without login. Confirm actual data flows in the distribution archive before answering [App Privacy](https://developer.apple.com/help/app-store-connect/manage-app-information/manage-app-privacy/). The current design suggests **Data Not Collected**.
- [ ] Complete the [store listing](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information/), support URL, copyright, age rating, content rights, export compliance, price, territories, applicable trader details and review contact. Confirm the right to use any artwork and board designs pictured. Keep attribution and share-alike obligations with redistributed demos. Use a design cleared for marketing.
- [ ] Capture real [screenshots](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/) of a clean board, highlighted stack and linked schematic. Add iPad captures in the required device size if shipping that platform. Remove private paths and personal project details. Verify the icon and display name in the processed build.
- [ ] Provide the reviewer with a rights-cleared test folder and instructions. Check the [review guidelines](https://developer.apple.com/app-store/review/guidelines/), select the tested build, choose manual or automatic release, then submit. Keep the iPad version in beta until its separate checklist passes.

## Draft copy for review

**Subtitle**  
Explore boards and schematics

**Description**  
Open a KiCad folder and follow a connection from the schematic to the board. Separate the copper layers, turn the stack and see how a signal moves between layers through vias. Browse components and nets with the keyboard. Export the current view as a PNG or PDF on Mac. Circuits leaves your original designs unchanged.

**Review notes**  
No account is required. Open the supplied test folder, select a board, then select Both. Click a part to locate it on the sheet. Choose Stack and drag to rotate. Click the net count and use the arrow keys to step through connections on Mac. The 3D view illustrates placement and connectivity. It does not simulate current or certify fabrication geometry.

**Privacy policy draft**  
Circuits reads the files you select and processes them on your device. The app sends no design files or analytics to the developer. The Mac version remembers recent file locations and access bookmarks on the device. Clear them under File → Open Recent → Clear Menu. Exports are saved to a destination you choose. Links to component datasheets open in your browser and are subject to the destination website’s privacy practices. Add the publisher’s name, effective date and a monitored contact address before publication.
