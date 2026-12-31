# Moving files from Finder

Version 0.2.1 can **move one generated local sample**. Cut records a selection in memory. Paste asks the containing app to confirm and perform the move. Other source and destination pairs still use the menu preview.

## What the preview establishes

[FinderMenus.swift](../Extension/FinderMenus.swift) captures URLs and clears the selection on a simulated paste. Apple documents [selectedItemURLs()](https://developer.apple.com/documentation/findersync/fifindersynccontroller/selecteditemurls%28%29) and [targetedURL()](https://developer.apple.com/documentation/findersync/fifindersynccontroller/targetedurl%28%29) as context available during menu creation and menu actions. Neither API promises write access. Capture both values during the relevant callbacks and reject missing targets.

Only the [extension](../Extension/Preview.entitlements) runs in App Sandbox in the current [build](../build.sh). Registering the home folder tells Finder where to offer menus. The extension has no explicit grant to write throughout that folder. Finder can also run separate extension instances for Open and Save panels, so an in-memory selection belongs to one process. [Apple’s Finder Sync guide](https://developer.apple.com/library/archive/documentation/General/Conceptual/ExtensibilityPG/Finder.html) recommends keeping stateful work outside the extension.

## Local results

### Permissions

On macOS 27.2.1, two ad hoc builds of the same small Swift program attempted to rename a fresh sample in the project's build directory using `renamex_np` with `RENAME_EXCL`. The app bundle signed with [the extension's entitlements](../Extension/Preview.entitlements) received `EPERM`. The control executable without App Sandbox then renamed that same file successfully.

This comparison tested a plain path outside the app container. Neither process received a live Finder menu callback. Before moving real documents, check access to **both parent folders** from the actual extension using disposable samples. A successful menu callback alone is insufficient evidence.

### Same-volume moves

Run the [standalone Swift probe](../Experiments/MoveProbe.swift) as a regular user from the repository root on macOS.

```sh
xcrun swift Experiments/MoveProbe.swift
```

The probe takes no input paths. It creates a private temporary directory, moves its own fixtures and cleans up after itself. All ten checks passed on the test Mac.

| Case | Observed result |
| --- | --- |
| Cut, paste and repeat | Cut left the sample in place. Paste preserved its device, inode and contents. The second attempt reported a missing source. |
| Three files, one late name conflict | The first and third moved. Both copies of the second file kept their original contents. |
| A different file appeared at the selected path | The identity check rejected the replacement. |
| Folder with a hidden file | Moving into its own child failed. Moving to a sibling directory preserved the nested file. |
| A dangling symlink occupied the destination name | The move failed with `EEXIST` and preserved the link. |
| Destination lacked write permission | The move failed with `EACCES` and preserved the source. |

The probe uses known fixture names and already-open parent directories. It does not validate arbitrary paths or authorize requests. Rechecking the device and inode helps detect stale selections, but a different process can still replace a source between the check and the rename.

## How to authorize a move

### Finder test in 0.2.1

The extension calls [NSWorkspace.open](https://developer.apple.com/documentation/appkit/nsworkspace/open%28_%3Awithapplicationat%3Aconfiguration%3Acompletionhandler%3A%29) with a [review URL](../Shared/MoveDemo.swift) containing a build identifier and a request ID. [Custom URLs can come from other apps](https://developer.apple.com/documentation/xcode/defining-a-custom-url-scheme-for-your-app). The URL never specifies paths or authorizes a move. After confirmation, [SampleMover](../App/SampleMover.swift) checks both directory identities, the original file identity and sample contents, then requests an exclusive rename. A matching success notification only clears the pending selection.

The following results came from the [Finder walkthrough](../README.md#try-a-real-move) on macOS 27.2.1. The automated tests run separately.

| Scenario | Observed result |
| --- | --- |
| Extension registered before opening the new app | The first request failed with launch error `256`. The file stayed at the source. Opening the new app once and repeating Cut and Paste restored the workflow. The exact cause remains unconfirmed. |
| Cancel, then retry without another Cut | The source stayed in place after Cancel. The next Paste prompted again and moved the file after confirmation. |
| Quit the app, leave the extension enabled, repeat | Paste launched a new app process and showed the correct paths. The move succeeded. |
| Verify both completed moves | The source path disappeared. The destination retained the original device, inode, size and SHA-256 digest. The extension acknowledged both moves and removed Paste (Move) from the menu. |
| Preview control | The separate `Cut Demo.txt` stayed at the source and its destination remained empty. |

### Folder permissions

Use an `NSOpenPanel` to let the user choose the smallest folders covering both the source parent and the destination. In the current unsandboxed app, enforce those boundaries in code. For a sandboxed mover, enable [user-selected read/write access](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.files.user-selected.read-write). Keep [app-scoped bookmarks](https://developer.apple.com/library/archive/documentation/Miscellaneous/Reference/EntitlementKeyReference/Chapters/EnablingAppSandbox.html) in the authorizing process. Resolve them with `.withSecurityScope`, refresh stale bookmarks, and balance access with `startAccessingSecurityScopedResource()` and `stopAccessingSecurityScopedResource()`. Handle denied access even within an approved folder. [Apple’s sandbox guide](https://developer.apple.com/documentation/security/accessing-files-from-the-macos-app-sandbox) distinguishes persistent bookmarks from temporary grants passed between processes.

`NSOpenPanel` passed a compile-time check with `-application-extension` on this SDK. Its behavior in a running Finder extension remains unverified. If the extension itself can reliably obtain the folder grants, evaluate performing the move there to avoid a handoff.

### Moving without a confirmation dialog each time

If the app performs the move, evaluate a signed [App Group and XPC](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.application-groups) with [peer signature checks](https://developer.apple.com/documentation/foundation/nsxpclistener/setconnectioncodesigningrequirement%28_%3A%29) and per-item replies. The current ad hoc binaries lack a Team ID. Apple’s [group authorization rules](https://developer.apple.com/documentation/xcode/accessing-app-group-containers) require provisioning for `group.*` or a matching signing team for team-prefixed groups. Verify signing and service startup before relying on this design.

## Move semantics

[FileManager.moveItem](https://developer.apple.com/documentation/foundation/filemanager/moveitem%28at%3Ato%3A%29) accepts a full destination URL including the filename. It reports an existing destination as an error and can copy then remove across volumes. For a strict same-volume policy, prefer [renameatx_np with RENAME_EXCL](https://github.com/apple-oss-distributions/xnu/blob/main/bsd/man/man2/rename.2) using open parent directories and single filenames. This lets the filesystem enforce the collision check during the rename.

Treat `EEXIST` as a conflict, `EXDEV` as an unsupported cross-volume move and `ENOTSUP` as missing filesystem support. Never retry with plain `rename`, which can replace an existing file. Same-folder pastes should do nothing. Reject moves into a folder’s own descendants. Report each result separately and retain only failed items for retry. Require a fresh Cut if the source identity changed.

## Open questions

Test protected folders, cloud providers and [file coordination](https://developer.apple.com/documentation/foundation/nsfilecoordinator/item%28at%3Adidmoveto%3A%29) separately. Finder’s installed scripting dictionary (`/System/Library/CoreServices/Finder.app/Contents/Resources/Finder.sdef`) exposes a move command without promising Finder undo. Avoid adding [Apple Events authorization](https://developer.apple.com/documentation/bundleresources/information-property-list/nsappleeventsusagedescription) solely for that possibility. Treat Finder’s ⌘Z behavior as unverified.
