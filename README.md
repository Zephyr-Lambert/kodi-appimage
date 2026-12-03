# Portable Kodi AppImage

Unofficial, self-built AppImage of [Kodi](https://kodi.tv) for Linux, built automatically by GitHub Actions.

- Built on Ubuntu 22.04, so it runs on most current distros.
- Uses your system's graphics drivers, so hardware video decoding works on any GPU.
- Bundles the compiled add-ons Linux users normally can't get from Kodi's repository: streaming support (inputstream), live TV/PVR clients, extra audio formats and encoders, music visualizers, extra file sources (vfs), and controller support. Game cores are left out.

## Download

Get `Kodi-x86_64.AppImage` from the [latest release](../../releases/latest).

## Portable use

Put the AppImage where you want it and run it once with:

```
./Kodi-x86_64.AppImage --appimage-portable-home
```

This creates `Kodi-x86_64.AppImage.home` next to it. All settings, library and add-ons are kept there. Keep the AppImage's file name as it is, or the folder won't match.

## Updates

- A daily check builds and releases each new stable point release (e.g. 21.3 → 21.4) automatically.
- When a new major version (e.g. Kodi 22) has a stable release, an issue is opened instead. To switch, change the number in `KODI_MAJOR_VERSION`.
- The AppImage contains update information, so AppImage updaters can fetch new releases from this repo.
- To rebuild by hand: Actions tab → "Build Kodi AppImage" → Run workflow.

## Building locally (optional)

Inside an Ubuntu 22.04 distrobox:

```
bash build-kodi-appimage.sh
```

The result goes to `~/kodi-appimage-build/`.
