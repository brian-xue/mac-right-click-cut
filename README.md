# Right Click Cut

Right Click Cut adds **Cut** and **Paste (Move)** to the Finder context menu on macOS. Right-click a file and choose **Cut**, then open the destination folder and right-click an empty area to choose **Paste (Move)**.

> [!IMPORTANT]
> **This is a menu preview.** You can try both commands without moving or deleting files or changing the system clipboard.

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

The script builds the app and Finder extension, signs them, verifies the signatures, and creates a test folder.

Run the app from `build/`. The **Open Test Folder** button looks for `Menu Test` next to the app. If you move the app, move that folder with it.

### 4. Enable the Finder extension

In the app, click **Finder Extensions…** and turn on **Right Click Cut Preview**. Return to the app and look for **Finder extension enabled**.

If the extension is missing from System Settings or you prefer Terminal, run these commands to register it, enable it, and check its status.

```sh
pluginkit -a "$PWD/build/Right Click Cut.app/Contents/PlugIns/FinderMenus.appex"
pluginkit -e use -i local.rightclickcut.preview.FinderMenus
pluginkit -m -v -i local.rightclickcut.preview.FinderMenus
```

A leading `+` in the output of the last command means the extension is enabled for your user account.

## Verify the installation

1. Click **Open Test Folder** in the app.
2. Right-click `Cut Demo.txt` and choose **Cut**.
3. Open `Destination`, right-click an empty area, and choose **Paste (Move)**.
4. Right-click the same area again within 30 seconds. You should see **Preview complete · 1 item · Nothing moved** in place of **Paste (Move)**.
5. Go back to the parent folder. Both sample files should still be there.

## Troubleshooting

### Cut is missing

The extension registers your home folder with Finder. Try right-clicking a sample file inside that folder. Run the last command in step 4 and check that the output starts with `+` and points to the app you just built. If you moved the project, repeat steps 3 and 4 from its new location.

### Paste (Move) is missing

Choose **Cut** first, then right-click an empty area inside the destination folder. Finder’s **Copy** command neither starts nor cancels the preview.

The extension keeps only the most recent selection in memory. It clears the selection when you finish the paste preview or the extension process exits.

## Disable or uninstall

Closing the app window leaves the Finder extension running. To hide the menus, turn off **Right Click Cut Preview** under **Finder Extensions…** or run this command.

```sh
pluginkit -e ignore -i local.rightclickcut.preview.FinderMenus
```

To uninstall, disable the extension, close the app window, and unregister the extension.

```sh
pluginkit -r "$PWD/build/Right Click Cut.app/Contents/PlugIns/FinderMenus.appex"
```

Then move `build/Right Click Cut.app` to the Trash in Finder. You can keep or remove `build/Menu Test` separately.

## Tested configurations

The single-file preview was verified in a local folder on an Apple silicon Mac running macOS 27.2.1 with Swift 6.4.2. Other macOS versions, Intel Macs, the Desktop and Downloads folders, cloud storage, and pasting directly onto a folder icon remain unverified.
