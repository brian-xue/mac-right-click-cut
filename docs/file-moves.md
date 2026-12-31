# Moving files from Finder

Version 0.2.3 supports confirmed moves of files and folders within approved local folders on the same volume. The [walkthrough](../README.md#try-a-real-move) uses the normal move path, including folder approval and conflict resolution.

## From a Finder selection to a move

1. The user picks folders in the [app](../App/main.swift) using `NSOpenPanel`. The app stores an allowlist of paths, device numbers and inodes in its preferences. There are no default grants. Removing a grant clears the current Cut. A parent grant still covers any nested folders.
2. [FinderMenus](../Extension/FinderMenus.swift) collects the selected paths on Cut. The app opens the source parents under validated grants, reads each item’s device and inode without following links, and saves the selection in a [session](../App/MoveSession.swift). No file contents need to be read.
3. Paste sends the selection ID and one destination. For the window background the extension uses the targeted URL. For a folder icon it uses the single selected folder. The app checks the selection ID and destination, then displays all paths for confirmation.
4. [FileMover](../App/FileMover.swift) checks destination names before showing the dialog. After confirmation it reopens the destination and source parents, checks identities and uses an exclusive rename for each approved move. Skipped items and retryable failures remain pending. A missing or replaced source needs a new Cut.
5. A distributed notification containing a selection ID clears only the matching Finder menu state. A new Cut replaces the previous selection. The app keeps no persistent history of moved files.

### Keeping or canceling a selection

The extension records `NSPasteboard.general.changeCount` at Cut. Neither process reads or writes the contents of the general clipboard. The extension checks the counter when building menus and before Paste. The app also checks on receiving a Cut, activation, Paste and confirmation. This catches clipboard changes while a review is open without polling. A clipboard manager can change the counter too.

**Cancel Cut** clears the extension selection and asks the app to dismiss only the matching selection and review. A delayed cancellation cannot clear a newer Cut. **Cancel** in a move dialog leaves the selection available for another Paste.

### Name conflicts

The review records an action for every item. A same-folder move, a folder inside itself or an unsupported destination gets an explanation instead of a proposed rename. The app checks destination entries with `fstatat` and `AT_SYMLINK_NOFOLLOW` so a dangling link also occupies a name.

All original names are reserved before looking for alternatives. A conflicting file gets a numbered suffix before its last extension, while a folder or extensionless file gets the suffix at the end. The app tries numbers from 2 through 1000 and reserves each proposal within the batch. **Keep Both** uses the names shown in the review. **Skip Conflicts** moves only the available original names. No option replaces an existing entry.

The review cannot reserve a name on disk. If another process takes a name after review, the exclusive rename fails and a new Paste recalculates the choices.

### Request transport and trust

The extension calls [NSWorkspace.open](https://developer.apple.com/documentation/appkit/nsworkspace/open%28_%3Awithapplicationat%3Aconfiguration%3Acompletionhandler%3A%29) with an explicit app URL. Each [request](../Shared/MoveRequest.swift) uses a random UUID in the launch URL and a separate, host-local named pasteboard for the JSON payload. The general clipboard remains untouched. The app releases the named board on read. The extension schedules cleanup after 60 seconds for undelivered messages. Messages are limited to 1 MiB and expire after 60 seconds. This timeout applies to delivery only.

[Custom URLs can come from other apps](https://developer.apple.com/documentation/xcode/defining-a-custom-url-scheme-for-your-app). Neither the board nor its name authenticates a sender. Treat the paths as untrusted and check the entire confirmation before approving. An unexpected request can change pending state or show a prompt. No URL, pasteboard message or notification can approve a move.

### Folder boundaries

The app enforces its own allowlist. It opens the approved root with `O_NOFOLLOW_ANY`, checks the stored identity, then opens a validated relative directory with the same no-follow rule. A path prefix must end at a directory boundary. A named file must be a regular file or directory. The app rejects links, control characters, traversal components, nonlocal volumes, and paths under `Library/CloudStorage` or `Library/Mobile Documents`. Those checks cannot identify every synced folder. Avoid using cloud storage until provider behavior has been tested.

## Finder Sync context

Apple documents [selectedItemURLs()](https://developer.apple.com/documentation/findersync/fifindersynccontroller/selecteditemurls%28%29) and [targetedURL()](https://developer.apple.com/documentation/findersync/fifindersynccontroller/targetedurl%28%29) as context available during menu creation and menu actions. Neither API promises write access. Capture both values during the relevant callbacks and reject missing targets.

Only the [extension](../Extension/Preview.entitlements) runs in App Sandbox in the current [build](../build.sh). Registering the home folder tells Finder where to offer menus. The extension has no explicit grant to write throughout that folder. Finder can also run separate extension instances for Open and Save panels, so an in-memory selection belongs to one process. [Apple’s Finder Sync guide](https://developer.apple.com/library/archive/documentation/General/Conceptual/ExtensibilityPG/Finder.html) recommends keeping stateful work outside the extension.

## Local results

### Permissions

On macOS 27.2.1, two ad hoc builds of the same small Swift program attempted to rename a fresh sample in the project's build directory using `renamex_np` with `RENAME_EXCL`. The app bundle signed with [the extension's entitlements](../Extension/Preview.entitlements) received `EPERM`. The control executable without App Sandbox then renamed that same file successfully.

This comparison used a plain path outside the app container. The current extension forwards selections to the containing app, which checks access to both parent folders.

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

### Finder test in 0.2.3

On macOS 27.2.1, **Cancel Cut** removed the pending menu entries and left the source unchanged. A separate test temporarily changed and restored the clipboard by pasting the test path in Finder’s Go to Folder sheet. The next Finder menu had no pending move. Pasting in the original directory displayed an explanation with only an OK button.

The [conflict walkthrough](../README.md#try-a-name-conflict) moved two of the three items with **Skip Conflicts**. A second Paste listed only `Notes.txt`. **Keep Both** moved it as `Notes (2).txt`. Both versions, the Unicode file, the nested hidden file and the canceled sample retained their original device, inode and SHA-256 digest. The three moved entries disappeared from the source, then the test fixtures were restored and the temporary approval removed.

### Finder test in 0.2.2

The end-to-end test on macOS 27.2.1 used a fresh build folder. The app rejected Cut before approval. After that one folder was allowed, a background Paste moved the single file. A folder-icon Paste showed all three batch items. Cancel and retry worked. With an existing `Notes.txt` in the destination, the folder and the Unicode filename moved and the existing file remained untouched. Pasting into an empty folder retried only the failed file. Finder cleared Paste after success.

The device, inode and SHA-256 digest matched the initial values for all five regular files, including the nested hidden file and both versions of `Notes.txt`. The four selected entries disappeared from their original paths. The temporary grant was removed.

A second run used a separate file created after the build. With only the extension running, Cut launched the app and reused the saved folder approval. Paste moved the file after confirmation and preserved its identity and digest. Removing the grant immediately blocked another Cut on the same file.

### Earlier Finder test in 0.2.1

The earlier build (`324c4f4`) limited the action to a single generated sample. It pinned both folders, the file identity and sample contents in the build.

The following results came from that earlier walkthrough on macOS 27.2.1.

| Scenario | Observed result |
| --- | --- |
| Extension registered before opening the new app | The first request failed with launch error `256`. The file stayed at the source. Opening the new app once and repeating Cut and Paste restored the workflow. The exact cause remains unconfirmed. |
| Cancel, then retry without another Cut | The source stayed in place after Cancel. The next Paste prompted again and moved the file after confirmation. |
| Quit the app, leave the extension enabled, repeat | Paste launched a new app process and showed the correct paths. The move succeeded. |
| Verify both completed moves | The source path disappeared. The destination retained the original device, inode, size and SHA-256 digest. The extension acknowledged both moves and removed Paste (Move) from the menu. |
| Preview control | The separate `Cut Demo.txt` stayed at the source and its destination remained empty. |

## Future options

### Sandboxing the app

For a sandboxed mover, enable [user-selected read/write access](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.files.user-selected.read-write). Keep [app-scoped bookmarks](https://developer.apple.com/library/archive/documentation/Miscellaneous/Reference/EntitlementKeyReference/Chapters/EnablingAppSandbox.html) in the authorizing process. Resolve them with `.withSecurityScope`, refresh stale bookmarks, and balance access with `startAccessingSecurityScopedResource()` and `stopAccessingSecurityScopedResource()`. Handle denied access even within an approved folder. [Apple’s sandbox guide](https://developer.apple.com/documentation/security/accessing-files-from-the-macos-app-sandbox) distinguishes persistent bookmarks from temporary grants passed between processes.

`NSOpenPanel` passed a compile-time check with `-application-extension` on this SDK. Its behavior in a running Finder extension remains unverified. If the extension itself can reliably obtain the folder grants, evaluate performing the move there to avoid a handoff.

### Moving without a confirmation dialog each time

If the app performs the move, evaluate a signed [App Group and XPC](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.application-groups) with [peer signature checks](https://developer.apple.com/documentation/foundation/nsxpclistener/setconnectioncodesigningrequirement%28_%3A%29) and per-item replies. The current ad hoc binaries lack a Team ID. Apple’s [group authorization rules](https://developer.apple.com/documentation/xcode/accessing-app-group-containers) require provisioning for `group.*` or a matching signing team for team-prefixed groups. Verify signing and service startup before relying on this design.

## Move semantics

[FileManager.moveItem](https://developer.apple.com/documentation/foundation/filemanager/moveitem%28at%3Ato%3A%29) accepts a full destination URL including the filename. It reports an existing destination as an error and can copy then remove across volumes. For a strict same-volume policy, prefer [renameatx_np with RENAME_EXCL](https://github.com/apple-oss-distributions/xnu/blob/main/bsd/man/man2/rename.2) using open parent directories and single filenames. This lets the filesystem enforce the collision check during the rename.

Treat `EEXIST` as a conflict, `EXDEV` as an unsupported cross-volume move and `ENOTSUP` as missing filesystem support. Never retry with plain `rename`, which can replace an existing file. Same-folder pastes should do nothing. Reject moves into a folder’s own descendants. Report each result separately and retain only failed items for retry. Require a fresh Cut if the source identity changed.

## Open questions

Test protected folders, cloud providers and [file coordination](https://developer.apple.com/documentation/foundation/nsfilecoordinator/item%28at%3Adidmoveto%3A%29) separately. Finder’s installed scripting dictionary (`/System/Library/CoreServices/Finder.app/Contents/Resources/Finder.sdef`) exposes a move command without promising Finder undo. Avoid adding [Apple Events authorization](https://developer.apple.com/documentation/bundleresources/information-property-list/nsappleeventsusagedescription) solely for that possibility. Treat Finder’s ⌘Z behavior as unverified.
