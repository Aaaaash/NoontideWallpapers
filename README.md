# Noontide Wallpapers

5K macOS native dynamic wallpapers (`.heic`) rendered directly on Metal from [Noontide](https://aaaaash.github.io/noontide-web)'s Rothko × Turner oil-on-linen shader.

**English** · [简体中文](README.zh-CN.md)

<p align="center">
  <img src="preview.png" width="100%" alt="Noontide Dynamic Wallpapers — Dawn, Noon, Dusk, and Night across 3 palettes" />
</p>

---

### Palettes

Each `.heic` contains **12 time-indexed frames** (`5120 × 2880`) embedded with macOS `apple_desktop:h24` metadata — shifting smoothly across Dawn, Morning, Noontide, Golden Hour, Dusk, and Night with zero background CPU usage, plus Light/Dark appearance still anchors.

| Palette | Character | Download |
| :--- | :--- | :--- |
| **Venetian × Prussian** | Warm sun-parchment ochre, burnt sienna terracotta, and deep Prussian ultramarine | [`Noontide-Venetian-Prussian.heic`](wallpapers/Noontide-Venetian-Prussian.heic) |
| **Monet Celadon** | Soft celadon-teal mist, verdigris slate, and nocturnal pine-teal | [`Noontide-Monet-Celadon.heic`](wallpapers/Noontide-Monet-Celadon.heic) |
| **Rothko Burgundy** | Dusty rose-stone, velvet claret crimson, and Rothko Chapel smoked aubergine | [`Noontide-Rothko-Burgundy.heic`](wallpapers/Noontide-Rothko-Burgundy.heic) |

---

### How to Use on macOS

1. Download any `.heic` file from [`wallpapers/`](wallpapers/).
2. Right-click the file in Finder → **Set Wallpaper**, or open **System Settings → Wallpaper → Add Folder…** and select the `wallpapers/` folder.
3. In the wallpaper dropdown, choose **Dynamic** (follows the 24-hour clock) or **Automatic** (switches between Light and Dark mode).

---

### Render Custom Resolutions

Requires macOS with Metal and Swift (no external dependencies). For example, to render 6K (Pro Display XDR) or 16:10 MacBook Pro displays:

```bash
# Default 5K (5120×2880)
swift generate.swift

# 6K Pro Display XDR (6016×3384)
swift generate.swift --width 6016 --height 3384

# MacBook Pro 16:10 (3456×2234)
swift generate.swift --width 3456 --height 2234
```

### License

[MIT](LICENSE)
