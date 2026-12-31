# Right Click Cut

Right Click Cut adds **Cut** and **Paste (Move)** to the Finder context menu on macOS. Right-click selected files or folders and choose **Cut**. Then right-click inside the destination or on its folder icon and choose **Paste (Move)**.

> [!IMPORTANT]
> **Version 0.2.4 moves real files.** You choose which folders to allow and confirm each move. The app previews conflicts and protects existing names. Try the generated samples first. Use **Undo Last Move…** in the app to reverse the latest successful Paste.

## Installation

### 1. Check your development tools

The deployment target is macOS 14. To build the app, you need [Apple’s Command Line Tools](https://developer.apple.com/documentation/xcode/installing-the-command-line-tools) or Xcode with Swift 6 support. The build script uses ad hoc signing by default, so you can build locally without a developer certificate.

Open Terminal and check your Swift version. If you see `Apple Swift version 6.x`, skip to step 2.

```sh
xcrun swiftc --version
```

If macOS prompts you to install the tools, follow the prompts. If the tools are missing and no prompt appears, run the following command.

```sh
xcode-select --install
```

If your Swift version is older than 6, update the Command Line Tools through Software Update or update your copy of Xcode.

### 2. Get the source code

Keep the project inside your home folder so the sample files are within the extension’s scope. Choose either method below.

**Clone with Git**

```sh
cd ~
git clone https://github.com/brian-xue/mac-right-click-cut.git
cd mac-right-click-cut
```

**Download a ZIP**

On GitHub, click **Code → Download ZIP** and extract the archive. In Terminal, type `cd` followed by a space, drag the folder containing `build.sh` into the Terminal window, and press Return.

### 3. Build and launch the app

Run this command and all remaining commands from the project root.

```sh
bash build.sh && open "build/Right Click Cut.app"
```

The script builds and signs the app and extension, verifies their signatures, and prints the path of a fresh `build/Move Test.XXXXXXXX` folder. Open the new app once before testing the Finder menus. Keep the app and its test folders together in `build/`. Each build uses a new sample and leaves earlier tests alone.

### 4. Enable the Finder extension

In the app, click **Finder Extensions…** and turn on **Right Click Cut**. Return to the app and look for **Finder extension enabled**.

If the extension is missing from System Settings or you prefer Terminal, run these commands to register it, enable it, and check its status.

```sh
pluginkit -a "$PWD/build/Right Click Cut.app/Contents/PlugIns/FinderMenus.appex"
pluginkit -e use -i local.rightclickcut.preview.FinderMenus
pluginkit -m -v -i local.rightclickcut.preview.FinderMenus
```

A leading `+` in the output of the last command means the extension is enabled for your user account.

### 5. Allow folders

Click **Add Folders…**. Choose folders in your home folder or on a mounted local drive and click **Allow**. The first time, the picker opens in the new test folder. Click **Allow** there to try the samples or navigate to your own folders.

- Allow the **parent** of each item you want to move and the destination. One shared parent covers both. You can also allow separate folders.
- Subfolders are included. Pick the smallest set you need. To revoke access, select an entry in the app and click **Remove**. Check whether another allowed parent still covers it.
- The app remembers these choices across launches. Changing them clears any pending Cut and the Undo history. macOS privacy restrictions still apply. You may need to remove and re-add a folder after reconnecting a drive.

## Try a real move

1. Allow the generated `Move Test.XXXXXXXX` folder using step 5, then click **Open Move Test**.
2. Right-click **Move Me.txt** and choose **Cut**. The file stays in place.
3. Open **Destination**, right-click empty space, and choose **Paste (Move)**.
4. Check the source and destination paths. Choose **Cancel** to leave everything in place and retry Paste, or click **Move** to confirm.
5. Check that `Move Me.txt` is now in `Destination` and gone from its original location.
6. In Right Click Cut, choose **Undo Last Move…**, check both paths and click **Undo Move**. The sample should return to the parent folder.

### Undo a move

Use **Undo Last Move…** in the app while its window is still open. Finder’s ⌘Z shortcut does not control this action. Undo returns the items that actually moved, including their original names before **Keep Both**. It moves the current contents back, so edits to the same file travel with it.

The app remembers one successful Paste. A later successful Paste, including a retry, replaces that record. Closing the app or changing folder access clears it. If an original name is occupied, the app leaves the item where it is. Resolve the conflict and click **Undo Last Move…** again to retry the remaining items.

### Try a name conflict

1. Open **Batch**, select all three items and choose **Cut**. Return to the test folder and right-click **Name Conflicts**. Choose **Paste (Move)**.
2. The destination already has a different `Notes.txt`. Check the proposed name, `Notes (2).txt`. Choose **Skip Conflicts** to move just the other file and the folder.
3. Open **Name Conflicts** and choose **Paste (Move)** again. Only the skipped file should appear. Choose **Keep Both** to move it under the proposed name.
4. Open both text files to check that each kept its original contents.

To repeat, move the samples back and restore the original names in Finder. Rebuilding creates a fresh test folder that needs its own approval.

### Cancel a Cut

Right-click a file, folder or empty space in Finder and choose **Cancel Cut** to discard the pending selection. **Cancel** in the confirmation dialog only closes that dialog, so you can retry Paste elsewhere. Copying something in any app also cancels the pending Cut.

## Moving between local drives

Allow a folder on each drive, then use Cut and Paste as usual. The confirmation dialog identifies cross-volume moves. Keep both drives connected and wait for the app to finish.

- The app copies each item to the destination volume, checks file contents and publishes it under the reviewed name. It then sends the original to **Trash**. Undo performs the same steps in reverse. Both operations can leave recoverable copies in Trash and use additional disk space.
- If the copy succeeds but the final checks or Trash operation fail, inspect both paths before retrying. The app reports the copied path. It never falls back to permanently deleting the source.
- Use ordinary local files and folders. Cross-volume folders containing symbolic links, hard-linked files, special files or nested mounts are unsupported. Testing used APFS disk images. Other filesystems and physical external drives remain unverified.

## Behavior and limits

- Cut records up to 512 files and folders in memory. A new Cut replaces the previous one. The app checks the system clipboard’s change count without reading or writing its contents. Any clipboard change, including one from a clipboard manager, can cancel a Cut.
- Network drives, symbolic links and cloud storage are unsupported. The app blocks known cloud paths, detected iCloud items and online-only placeholders. Avoid synced folders, including Desktop and Documents if synced. Detection cannot cover every provider.
- Every Paste requires confirmation. Check all paths and cancel any unexpected request. Successful moves disappear from the pending selection.
- **Keep Both** moves conflicting items under the exact names shown in the dialog. **Skip Conflicts** is available when some items can move with their original names. Skipped items stay selected for another Paste.
- If a name becomes occupied after review, the affected item stays in place. Paste again to review a new proposal. Pasting into the original folder leaves the item unchanged.
- If an item or folder was replaced, choose Cut again. Re-add any allowed folder that you moved or replaced.

## Troubleshooting

### Cut is missing

The extension registers your home folder and visible local volumes under `/Volumes` with Finder. Try right-clicking a sample in the generated test folder. Check that the final command in step 4 shows a leading `+` and the current app path. After an upgrade, quit the old app, open the new build once and toggle the extension off and on in **Finder Extensions…**.

### Paste (Move) is missing or the app asks for another Cut

Check your allowed folders. Choose **Cut** again and right-click empty space inside the destination. Closing the app window, restarting the extension, copying something or changing folder access can clear your selection. If the app does not appear, open `build/Right Click Cut.app` once and retry.

## Run the automated checks

```sh
bash Tests/run.sh
```

The tests build a temporary copy and check message parsing, folder access, file identity, symlink handling, moves, conflicts, retries and Undo. They leave the Finder samples untouched.

For the optional cross-volume tests, run the command below. It creates, mounts and ejects two temporary APFS images and removes the test files after ejection. No external drive is needed.

```sh
bash Tests/volumes.sh
```

See [the file move notes](docs/file-moves.md) for implementation details.

## Disable or uninstall

Closing the app window leaves the Finder extension running. To hide the menus, turn off **Right Click Cut** under **Finder Extensions…** or run this command.

```sh
pluginkit -e ignore -i local.rightclickcut.preview.FinderMenus
```

To uninstall, remove each entry from **Allowed folders**, disable the extension, close the app window, and unregister the extension.

```sh
pluginkit -r "$PWD/build/Right Click Cut.app/Contents/PlugIns/FinderMenus.appex"
```

Then move `build/Right Click Cut.app` to the Trash in Finder. You can keep or remove the generated test folders separately.

## Tested configurations

On an Apple silicon Mac running macOS 27.2.1 with Swift 6.4.2, Finder moved a single file and a mixed selection of files and a folder. Paste worked on both the window background and a folder icon. The walkthroughs verified cold launch, saved folder access, revocation, Cancel Cut, clipboard changes, Skip Conflicts, Keep Both and cross-volume Undo. Other macOS versions and Intel Macs remain untested.
