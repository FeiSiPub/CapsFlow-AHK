# CapsFlow

[中文](README.md) · [Shortcut reference](docs/shortcuts.md) · [Operations](docs/operations.md)

CapsFlow is a CapsLock navigation layer for Windows. Tap CapsLock for Escape, hold it with I/J/K/L for cursor movement, or press CapsLock+D/E to switch to Codex or Sublime Text. The optional AhkBridge lets a full-screen Remote Desktop session request window switching on the host.

## Getting started

There is no installer package. Run `src/capsflow.ahk` directly with AutoHotkey v2 for local shortcuts. The deployment scripts below are optional for a dedicated runtime and AhkBridge.

Use a Git checkout on Windows x64 with AutoHotkey v2, the .NET 10 SDK and Node.js installed. Set `CAPSFLOW_AHK` to your v2 executable if it is outside Program Files. Exit conflicting hotkey scripts first. Startup sets NumLock on and turns CapsLock and ScrollLock off.

```powershell
npm run check:autohotkey
npm run install:autohotkey -- -Role Host
```

Use Host on a standalone PC or the PC initiating RDP. Choose Remote on the PC accepting RDP. The installer creates a desktop shortcut and starts the script. Add `-NoDesktopShortcut -SkipReload` to stage the installation only. The default runtime is `%LOCALAPPDATA%\CapsFlow\Runtime`. Keep older installations separate. Local overrides live in `local.ini` and trusted executable `local.ahk` files beside the deployed entry point. See [examples](config/examples).

The AHK script uses a green tray icon. AhkBridge uses the yellow StarGate icon. The script plays the original sound on startup and reload. Set `StartupSoundEnabled=0` under `[UI]` in `local.ini` to mute it. See [icon previews and rebuild instructions](assets/source/README.md).

Pairing is optional. Only use the HTTP bridge on trusted networks. Never publish the pairing clipboard data or share an installation directory across machines.

Run `npm test` for automated checks. Run `npm run ahkbridge:publish` and then `npm run test:install` for isolated installation tests. To uninstall, close the script and panel, preview with `npm run uninstall:autohotkey`, then append `-- -Apply` to archive managed files. Local settings, backups and the interpreter are preserved.

The CapsLock layer was inspired by [Vonng/Capslock](https://github.com/Vonng/Capslock). See [Apache-2.0](LICENSE) and [NOTICE](NOTICE).
