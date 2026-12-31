# Right Click Cut

Right Click Cut adds **Cut** and **Paste (Move)** to the Finder context menu on macOS. Right-click selected files or folders and choose **Cut**. Then right-click inside the destination or on its folder icon and choose **Paste (Move)**.

> [!IMPORTANT]
> **Version 0.2.2 moves real files.** You choose which folders to allow and confirm each move. Existing items are preserved. Finder Undo is unavailable. Try the generated samples first.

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

Click **Add Folders…**. Choose local folders inside your home folder and click **Allow**. The first time, the picker opens in the new test folder. Click **Allow** there to try the samples or navigate to your own folders.

- Allow the **parent** of each item you want to move and the destination. One shared parent covers both. You can also allow separate folders.
- Subfolders are included. Pick the smallest set you need. To revoke access, select an entry in the app and click **Remove**. Check whether another allowed parent still covers it.
- The app remembers these choices across launches. Changing them clears any pending Cut. macOS privacy restrictions still apply.

## Try a real move

1. Allow the generated `Move Test.XXXXXXXX` folder using step 5, then click **Open Move Test**.
2. Right-click **Move Me.txt** and choose **Cut**. The file stays in place.
3. Open **Destination**, right-click empty space, and choose **Paste (Move)**.
4. Check the source and destination paths. Choose **Cancel** to leave everything in place and retry Paste, or click **Move** to confirm.
5. Check that `Move Me.txt` is now in `Destination` and gone from its original location.
6. To try a batch, open **Batch**, select all three items and choose **Cut**. Return to the test folder, right-click the **Destination** folder itself, and choose **Paste (Move)**. Check all three paths before confirming.

To repeat, move the samples back in Finder. Rebuilding creates a fresh test folder that needs its own approval.

## Behavior and limits

- Cut records up to 512 files and folders in memory. A new Cut replaces the previous one. The app leaves the system clipboard alone, and Finder’s Copy command does not cancel a Cut.
- Both locations must be on the same local volume. Use ordinary folders inside your home folder. Symbolic links, network drives, and cross-volume moves are unsupported. Avoid cloud-synced folders, including Desktop and Documents if synced.
- Every Paste requires confirmation. Check all paths and cancel any unexpected request. Successful moves disappear from the pending selection.
- If a name is taken, both items keep their contents. Other items can still move. Paste again in a different folder to retry just the failed items.
- If an item or folder was replaced, choose Cut again. Re-add any allowed folder that you moved or replaced.

## Troubleshooting

### Cut is missing

The extension registers your home folder with Finder. Try right-clicking a sample inside that folder. Check that the final command in step 4 shows a leading `+` and the current app path. After an upgrade, quit the old app, open the new build once and toggle the extension off and on in **Finder Extensions…**.

### Paste (Move) is missing or the app asks for another Cut

Check your allowed folders. Choose **Cut** again and right-click empty space inside the destination. Closing the app window, restarting the extension or changing folder access can clear your selection. If the app does not appear, open `build/Right Click Cut.app` once and retry.

## Run the automated checks

```sh
bash Tests/run.sh
```

The tests build a temporary copy and check message parsing, folder access, file identity, symlink handling, real moves, conflicts and retries. They leave the Finder samples untouched. See [the file move notes](docs/file-moves.md) for implementation details.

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

On an Apple silicon Mac running macOS 27.2.1 with Swift 6.4.2, Finder moved a single file and a mixed selection of files and a folder. Paste worked on both the window background and a folder icon. The walkthrough also verified cold launch, saved folder access, revocation, cancellation, conflicts and retry. Other macOS versions and Intel Macs remain untested.
