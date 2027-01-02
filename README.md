# iCloud Photos Zip Workflow

Downloading several photos/videos from iCloud.com gives you a zip file. This small Windows script unpacks it for you, offers a basic naming convention (or leave blank for original names) and bins the .zip automatically. Basically takes a tedious 10 step process down to 2-3 steps.

1. Download your photos from [icloud.com/photos](https://www.icloud.com/photos) as usual.
2. A popup appears when the zip finishes. Type a name, such as `Holiday`, or leave it blank to keep the original names.
3. The files unpack into the folder you downloaded to, as Holiday1, Holiday2, Holiday3 and so on.
4. The zip goes to the Recycle Bin.
5. Key: icloud automatically downscales/downsizes your content unless you click the three dots - More Download Options - Highest Resolution. Let the zip download, wait a few seconds then the options pop up.

It works with any browser, and with any zip that contains only photos and videos.

## Install

1. Open [iCloud-Photos-Zip-Workflow.ps1](https://github.com/timboneesono/icloud-photos-zip-workflow/blob/main/iCloud-Photos-Zip-Workflow.ps1) and click the download icon (**Download raw file**) at the top right of the code. Save it to your Downloads folder. Have a read of it first: it's one plain text file.
2. Open PowerShell from the Start menu. You don't need to run it as administrator.
3. Paste these lines and press Enter:

```powershell
$f = Get-ChildItem "$HOME\Downloads\iCloud-Photos-Zip-Workflow*.ps1" | Sort-Object LastWriteTime -Descending | Select-Object -First 1
Unblock-File -LiteralPath $f.FullName
powershell -ExecutionPolicy Bypass -File $f.FullName
```

`Unblock-File` is needed because Windows blocks downloaded scripts that aren't signed. It applies to this one file only. You don't need to turn off Smart App Control.

The script starts by itself each time you sign in.

## Update or remove

Run the same lines again and choose **Yes** to remove it or **No** to update it.

## Good to know

- It watches your Downloads folder and its subfolders, three levels deep.
- To watch other folders, add them one per line to `%LOCALAPPDATA%\UnpackPhotos\folders.txt`.
- For a zip anywhere else, right-click it and choose **Unpack photos here...** On Windows 11 this is under **Show more options**.
- Zips that contain anything other than photos and videos are left alone.
- Existing files are never overwritten. Numbering carries on from the last one used.
- A Live Photo's still and video share the same number.
- If anything fails, the zip is kept.
- The script makes no internet connections.

## What it adds to your PC

- The folder `%LOCALAPPDATA%\UnpackPhotos`
- A shortcut in your Startup folder
- A right-click menu entry for zip files, for your user account only

Removing it deletes all three.

## Security

- It runs as your normal user account, never as administrator, and makes no internet connections.
- It only unpacks photo and video file types, and it never opens or runs them.
- File names inside a zip can't place files outside the folder you choose.
- It checks free disk space first, and stops if a file is bigger than the zip says it is.
- Windows' "came from the internet" tag is kept on the unpacked files where the drive supports it.
- The script isn't signed, so only download it from this repository, and read it before you run it.
- Zips too big for your Recycle Bin may be deleted permanently by Windows.

No software is risk free, and this comes with no guarantee. If you find a problem, please open an issue.

Not affiliated with Apple. iCloud is a trademark of Apple Inc.
