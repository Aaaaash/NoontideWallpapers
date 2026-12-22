# Noontide Wallpapers

基于 [Noontide](https://aaaaash.github.io/noontide-web) 的 Rothko × Turner 亚麻油画 Metal 着色器原生渲染的 **5K macOS 动态壁纸**（`.heic`）。

[English](README.md) · **简体中文**

<p align="center">
  <img src="preview.png" width="100%" alt="Noontide 动态壁纸 — 3 套主题在黎明、正午、黄昏与深夜的过渡" />
</p>

---

### 三套画廊色调

每张 `.heic` 均内置 **12 个 5K（5120 × 2880）昼夜画面** 与 macOS 原生 `apple_desktop:h24` 动态元数据，全天 24 小时随本机时间平滑过渡（零后台进程、零额外耗电），同时内置浅色 / 深色模式锚点。

| 主题 | 色调质感 | 下载 |
| :--- | :--- | :--- |
| **Venetian × Prussian** | 暖羊皮纸赭石、威尼斯赤陶与普鲁士深蓝 | [`Noontide-Venetian-Prussian.heic`](wallpapers/Noontide-Venetian-Prussian.heic) |
| **Monet Celadon** | 莫奈青瓷雾绿、铜绿灰蓝与夜松石深青 | [`Noontide-Monet-Celadon.heic`](wallpapers/Noontide-Monet-Celadon.heic) |
| **Rothko Burgundy** | 烟粉石雾、勃艮第酒红与罗斯科教堂烟熏李子紫 | [`Noontide-Rothko-Burgundy.heic`](wallpapers/Noontide-Rothko-Burgundy.heic) |

---

### 使用方法

1. 下载 [`wallpapers/`](wallpapers/) 目录下的任意 `.heic` 文件。
2. 在访达中右键该文件 → **设定墙纸**，或打开 **系统设置 → 墙纸 → 添加文件夹…** 选中 `wallpapers/` 目录。
3. 在墙纸预览下拉菜单中选择 **动态**（按 24 小时平滑变化）或 **自动**（随浅色 / 深色外观切换）。

---

### 自定义分辨率重新渲染

仅需 macOS 自带的 Metal 与 Swift，零外部依赖。如需适配 6K Pro Display XDR 或 MacBook 16:10 屏幕：

```bash
# 默认 5K（5120×2880）
swift generate.swift

# 6K Pro Display XDR（6016×3384）
swift generate.swift --width 6016 --height 3384

# MacBook Pro 16:10（3456×2234）
swift generate.swift --width 3456 --height 2234
```

### License

[MIT](LICENSE)
