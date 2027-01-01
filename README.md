<p align="center"><img src="logo.png" width="72" alt=""></p>

# PULSE OMARCHY BAR

[Русский](README.ru.md) · [Install](#install) · [Remove](#remove) · [MIT](LICENSE)

[![PULSE animation preview from the Mix panel](preview.gif)](demo.mp4)

[Watch the widget preview at 60 fps](https://raw.githubusercontent.com/ARGO1619/pulse-omarchy-bar/main/demo.mp4)

A theme-aware replacement for the Omarchy top bar. Move to the top center of a display to reveal the island. Your workspaces, clock and existing widgets stay within reach. The clip shows the live preview from **Profiles → Mix**. Your widgets and colors follow your desktop.

## Install

Requires Omarchy with its Quickshell plugin system, a top-positioned bar and Git. For stereo meters, install CAVA with PulseAudio support (including PipeWire's PulseAudio service).

```bash
sudo pacman -S --needed cava
omarchy plugin add https://github.com/ARGO1619/pulse-omarchy-bar.git --enable
```

Enabling selects PULSE as the active bar. Note your previous bar ID first if you use a custom bar. No separate settings widget is needed. The plugin uses the existing Omarchy widget layout, including any custom commands you already configured.

## First minute

- **Left-click the meter** to open settings. Try **Profiles → Islands → Silk**. Use **Bar** to choose a pinned, floating or stock-style layout and set scale per display.
- **Right-click the meter** for Mix in auto-hide mode. Choose which effects to vary, compare the result, then save it to one of three slots.
- **View** offers eleven meter styles. Adjust gain, frequency bands, decay and peak hold under **Response**. Light, hover and opening effects follow the active theme.
- **Live** shows media, timers and available widget activity in the two-row island. Scroll the title to switch activities. Playback information comes from the shell's MPRIS integration.
- The interface follows Omarchy's language setting. Russian and English are included, with English fallback.

## Optional integrations

**Downloads** is off by default. Enable it under Live with Python 3 and xdg-user-dirs installed. A local helper watches partial files in the top level of the XDG Downloads folder. Names, sizes and rates can appear on screen. No file contents are read or uploaded by the helper.

**Notifications** require a compatible version of the stock notification service and the patch package. The following optional command creates and enables a user clone of that service, patches the clone and restarts the shell. It stops before cloning on a checksum mismatch or an existing clone. Skip this step to keep the default notifications.

```bash
bash ~/.config/omarchy/plugins/io.github.argo1619.pulse/install-notifications.sh
```

If you installed this extra, disable its clone before removing PULSE. Only remove the clone if it was created by this installer and you no longer need its changes.

```bash
omarchy plugin disable "$(id -un).notifications"
omarchy plugin remove "$(id -un).notifications"
```

## Remove

```bash
omarchy plugin disable io.github.argo1619.pulse
omarchy plugin remove io.github.argo1619.pulse
```

To switch back to another custom bar, use `omarchy bar use YOUR_PREVIOUS_BAR_ID`. Preferences remain in `~/.config/omarchy/pulse-omarchy-bar.json`.

## Development

Validate from the repository root with `omarchy plugin validate .`. The Qt shader sources and compiled shaders ship together. To rebuild with the local Qt version, install qt6-shadertools, run `bash build-shaders.sh` and restart the shell.

Based on the [Omarchy](https://github.com/basecamp/omarchy) bar and layout model. Independent community project by ARGO1619. See [LICENSE](LICENSE) for attribution.

## Optional bottom dock

The **Dock** tab includes an interactive preview. To apply its settings to the stock dock, install the `patch` package and run the command below. The installer checks the DockWindow.qml version and stops if you already have a dock clone.

```bash
bash ~/.config/omarchy/plugins/io.github.argo1619.pulse/install-dock.sh
```

This creates and enables a user clone of omarchy.dock and restarts the shell. In **Dock → Previews**, choose the transition, speed and hover delay. Hover over a running app, click a thumbnail to switch windows or use its close button. Preferences live in `~/.config/omarchy/pulse-dock.json`. Restore the stock dock with `omarchy plugin disable "$(id -un).dock"`.
