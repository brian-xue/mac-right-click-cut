# Right Click Cut

Right Click Cut adds **Cut** and **Paste (Move)** to the Finder context menu on macOS. Right-click a file and choose **Cut**, then open the destination folder and right-click an empty area to choose **Paste (Move)**.

> [!IMPORTANT]
> **Version 0.2.1 moves one generated test file.** Only the current build’s `Move Me.txt` can move into its matching `Destination` folder, after you confirm. All other selections stay in preview mode. The system clipboard is unchanged.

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

In the app, click **Finder Extensions…** and turn on **Right Click Cut Preview**. Return to the app and look for **Finder extension enabled**.

If the extension is missing from System Settings or you prefer Terminal, run these commands to register it, enable it, and check its status.

```sh
pluginkit -a "$PWD/build/Right Click Cut.app/Contents/PlugIns/FinderMenus.appex"
pluginkit -e use -i local.rightclickcut.preview.FinderMenus
pluginkit -m -v -i local.rightclickcut.preview.FinderMenus
```

A leading `+` in the output of the last command means the extension is enabled for your user account.

## Try a real move

1. Click **Open Move Test** in the app.
2. Right-click **Move Me.txt** and choose **Cut**. The file stays in place.
3. Open **Destination**, right-click empty space, and choose **Paste (Move)**. Look for **Test file · Confirm in Right Click Cut** in the menu.
4. Check the paths in the confirmation dialog. Choose **Cancel** to leave the file in place and retry Paste, or **Move Sample** to move it.
5. Check that `Move Me.txt` now appears in `Destination` and is gone from its original location.

To repeat the test, drag the original file back to its parent folder in Finder. If you edited or replaced the file, close the app and rebuild for a fresh sample. The app refuses to overwrite an existing item.

## Preview the menus without moving anything

1. Click **Preview Only** in the app to open `build/Menu Test`.
2. Right-click `Cut Demo.txt` and choose **Cut**.
3. Open `Destination`, right-click an empty area, and choose **Paste (Move)**.
4. Right-click the same area again within 30 seconds. You should see **Preview complete · 1 item · Nothing moved** in place of **Paste (Move)**.
5. Go back to the parent folder. Both sample files should still be there.

## Troubleshooting

### Cut is missing

The extension registers your home folder with Finder. Try right-clicking a sample file inside that folder. Run the last command in step 4 and check that the output starts with `+` and points to the app you just built. If you moved the project, repeat steps 3 and 4 from its new location.

### Paste (Move) is missing

Choose **Cut** first, then right-click an empty area inside the destination folder. Finder’s **Copy** command neither starts nor cancels the preview.

The extension keeps the most recent selection in memory. It clears that selection when it receives a matching success receipt, finishes a simulated paste, or exits.

### The menu says “Preview only” for the sample

Use **Open Move Test** to find the latest build’s folder. Select only the original `Move Me.txt` and paste inside its own `Destination`. If you just upgraded, close the old app, reopen the new build and toggle the extension off and on in **Finder Extensions…**.

### Paste (Move) shows no confirmation

Open `build/Right Click Cut.app` once, then use **Open Move Test** and repeat **Cut** and **Paste (Move)**. This resolved a launch error during testing after an upgrade. Once the app had opened successfully, Finder could launch it again after it quit.

## Run the automated checks

```sh
bash Tests/run.sh
```

The tests build a temporary copy and verify request parsing, file identity, symlink and conflict handling, and a real move. They leave the Finder demo untouched. See [the file move notes](docs/file-moves.md) for implementation details.

## Disable or uninstall

Closing the app window leaves the Finder extension running. To hide the menus, turn off **Right Click Cut Preview** under **Finder Extensions…** or run this command.

```sh
pluginkit -e ignore -i local.rightclickcut.preview.FinderMenus
```

To uninstall, disable the extension, close the app window, and unregister the extension.

```sh
pluginkit -r "$PWD/build/Right Click Cut.app/Contents/PlugIns/FinderMenus.appex"
```

Then move `build/Right Click Cut.app` to the Trash in Finder. You can keep or remove the generated test folders separately.

## Tested configurations

On an Apple silicon Mac running macOS 27.2.1 with Swift 6.4.2, the Finder menus moved the generated sample both with the app running and after it quit. Canceling and retrying worked. The preview sample stayed in place. Other macOS versions, Intel Macs, the Desktop and Downloads folders, cloud storage, and pasting directly onto a folder icon remain unverified.
