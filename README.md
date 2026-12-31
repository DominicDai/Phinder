# Phinder

Phinder 是一款 macOS 文件管理器，适合在多个文件夹之间整理照片和视频。你可以把源目录和归档目录并排打开，查看照片细节，按拍摄时间给视频改名，或在压缩前后对比画面。直接打开已有文件夹即可，无需导入图库。

源码当前版本 0.5.1 · 构建 44（正式下载为 0.5.0） · 需要 macOS 15 或更高版本 · 支持简体中文和英文

[产品官网与界面预览](https://dominicdai.github.io/Phinder/) · [版本说明与校验值](https://github.com/DominicDai/Phinder/releases/tag/v0.5.0) · [反馈问题](https://github.com/DominicDai/Phinder/issues) · [English quick start](#english-quick-start)

## 下载安装

打开苹果菜单  →「关于本机」，根据芯片或处理器选择一行。推荐下载 DMG，ZIP 内的应用与对应 DMG 相同。

| 你的 Mac | DMG 安装包 | ZIP 压缩包 |
| --- | --- | --- |
| Apple 芯片（M 系列） | [下载 Apple Silicon DMG](https://github.com/DominicDai/Phinder/releases/download/v0.5.0/Phinder-0.5.0-AppleSilicon-arm64.dmg) | [下载 arm64 ZIP](https://github.com/DominicDai/Phinder/releases/download/v0.5.0/Phinder-0.5.0-AppleSilicon-arm64.zip) |
| Intel 处理器 | [下载 Intel DMG](https://github.com/DominicDai/Phinder/releases/download/v0.5.0/Phinder-0.5.0-Intel-x86_64.dmg) | [下载 x86_64 ZIP](https://github.com/DominicDai/Phinder/releases/download/v0.5.0/Phinder-0.5.0-Intel-x86_64.zip) |

> **安装前请注意**
> 应用仅使用临时签名，未经 Apple 公证，macOS 可能阻止打开。已有 Intel Mac 真机成功运行反馈，具体构建和硬件编码能力尚未核实。请先用素材副本试用，重要原件保留独立备份。

1. 如果正在升级，先等文件和视频任务结束，退出 Phinder，备份旧版应用。
2. 双击 DMG，将 Phinder.app 拖到窗口中的 Applications（应用程序）快捷方式。使用 ZIP 时，解压后将应用拖到「应用程序」。升级时在原位置选择「替换」。
3. 复制完成后推出镜像，从「应用程序」启动 Phinder。若需回退，退出后换回备份的旧版。

**切换到中文**　首次启动默认显示英文。打开 Phinder → Settings…（⌘,），在 Language 中选择「简体中文」，重启生效。

## 从一批照片和视频开始

### 并排整理文件

按 ⌘2 打开两个面板。点左侧面板，按 ⌘O 打开素材目录，再到右侧打开归档目录。带有强调色底线的顶栏表示当前面板。每个窗口最多六个面板，可以分别搜索、排序和筛选照片或视频。

选中文件后，拖到另一个面板可移动文件。要保留源文件，请用 ⌘C 复制，再到目标面板按 ⌘V。遇到同名文件会跳过并提示。搜索仅匹配当前目录中的名称。

在侧栏的磁盘列表中，右键已挂载的 DMG 或系统标记为可推出的本地移动卷，选择「推出」。如提示正在使用，请先关闭相关文件再试。

### 选照片、预览视频

0.4.11 在「归档」旁新增「移入废纸篓」。点击或按 ⌘Delete 仅移走当前预览项，按 ⌘Z 撤销。

- 选中文件按空格快速查看，再按空格关闭。点击工具栏的「选片」，用左右方向键切换照片。
- 双击照片或点「100%」检查原始像素，拖动画面查看局部。
- 右键照片或视频，选择「显示简介」。照片可查看相机、镜头、拍摄时间、光圈、快门、ISO、白平衡和色彩描述文件等信息。视频可查看编码、时长、帧率、码率和各音轨参数。实际显示取决于文件记录。
- 在图标视图中，将鼠标停在视频缩略图上，左右移动即可静音预览不同时间点。

### 按拍摄时间给视频改名

选中视频，点击日历按钮会**直接改名**。例如，下午 3 点 45 分 32 秒拍摄的视频会命名为 `2026.12.12_154532.MOV`。时间使用本机时区，缺少拍摄时间时采用文件创建时间。重名时自动追加 `_01`、`_02` 等序号。

结果窗口会列出新旧文件名、无需改名、失败和未处理的项目。遇到第一个错误时停止。关闭结果窗口后，按 ⌘Z 可一次撤销本批已成功的改名。

### 压缩或合并视频

按 ⌥⌘V 打开视频工作台，拖入视频。第一次使用建议保留默认固定质量和原帧率，先处理一段短片，检查对比画面与声音后选择「另存」。

- **逐段压缩**可分别设置质量、帧率上限或平均码率。单段保留分辨率，输出 HEVC。MP4 源输出 MP4，其他源输出 MOV。实际体积随素材变化。
- **平均码率（ABR）**会预估输出体积。「平衡」和「高质量」在系统支持时尝试多遍编码，工作台显示当前遍次，对比页显示实际遍数或回退提示。固定质量（CQ）和「大幅压缩」使用单遍编码。
- **合并**前先检查片段顺序。方向、帧率和动态范围需要相容，宽高比不同可能出现黑边。「另存为」保留全部原视频。选择「保存并删除 N 个原视频」时，直接保存到第一段所在目录，文件名追加 `_合并`，重名时追加 `_01`、`_02` 等序号。成片保存并验证成功后，原视频才会移入废纸篓。
- **保护原件**　输出完成后会核对编码、尺寸、帧率、时长和音轨数，并抽查首、中、尾画面，仍建议人工检查完整视频。HDR、检测到额外音视频轨或字幕、疑似可变帧率的素材仅支持另存。工作台只处理第一条视频轨和第一条音轨，字幕、多音轨、动态元数据和原始时间码可能丢失。请保留原片。

> 压缩替换不支持 ⌘Z。若要找回原件，请在清空废纸篓前检查其中的文件。确认输出完整、声音同步且已有备份后，再决定是否清理原片。

## 常用快捷键

| 操作 | 快捷键 |
| --- | --- |
| 新建窗口 / 打开文件夹 | ⌘N / ⌘O |
| 切换面板数量 | ⌘1 至 ⌘6 |
| 搜索 / 清空搜索 | ⌘F / Esc |
| 刷新当前目录 | ⌘R |
| 重命名单个文件或文件夹 | Return，再按 Return 确认，Esc 取消 |
| 复制 / 剪切 / 粘贴 | ⌘C / ⌘X / ⌘V |
| 移入废纸篓 | ⌘Delete |
| 撤销当前窗口上一次支持的文件操作 | ⌘Z |
| 打开视频工作台 | ⌥⌘V |

## 常见问题

**为什么不能撤销？**
撤销记录仅保留在当前窗口的会话中。目标位置被占用、文件发生变化或无法核实身份时，Phinder 会停止撤销。新建或复制的目录非空时也会保留。

**如何关闭上次窗口恢复？**
在「设置 → 浏览」关闭「启动时恢复上次窗口」。这会清除本机保存的窗口和目录记录，保留收藏。搜索、选区、撤销历史和转码任务不会在重启后恢复。

**压缩时为什么需要额外空间？**
临时视频写入原片所在目录，合并时使用排序后第一段所在目录。编码期间可在 Phinder 中看到临时视频。完成前请勿移动、修改或删除它。异常退出后可能留下 `Phinder-UUID.phinder_pending.mov` 或 `.mp4`。请先确认任务已结束并核对原件和输出，避免按文件名批量删除。废纸篓中的原片仍占用磁盘空间。

## English quick start

Phinder is a native macOS file manager for organizing photos and videos across up to six panes. It requires macOS 15 or later. [Download the latest release](https://github.com/DominicDai/Phinder/releases/latest). Choose AppleSilicon-arm64 for M-series Macs or Intel-x86_64 for Intel Macs. Open the DMG, drag Phinder to Applications, then eject the disk image. Right-click a supported volume in the sidebar to eject it. Use Get Info on a photo or video to inspect available camera, codec and audio metadata.

The app is ad hoc signed and has not been notarized by Apple. macOS may block it. An Intel Mac user reported a successful launch. The exact build and hardware encoding support remain unverified. Work on copies and keep backups. Press ⌘2 for two panes, ⌘O to open a folder, Space for Quick Look, and ⌥⌘V for the video workshop. Replacing a video cannot be undone with ⌘Z.

## 本地构建与测试

在装有 Swift 6.2 和 macOS SDK 的 Mac 上运行以下命令。应用构建无需外部包。DMG 打包另需 Python 3 和 pip，首次缺少依赖时安装 ds-store 1.3.1 和 mac-alias 2.2.2 到 .build/installer/lib，仅用于写入和复查镜像布局。构建生成本地临时签名的 Universal 2 应用，打包时分别生成 Apple Silicon 和 Intel 的 DMG 与 ZIP。

```sh
bash Scripts/build.sh
open .build/Phinder.app
bash Scripts/test.sh
bash Scripts/package.sh
bash Scripts/verify-app.sh .build/Phinder.app
```

测试使用临时文件，需要废纸篓和系统视频编码器访问权限。打包会临时挂载和推出镜像。运行 `bash Scripts/benchmark.sh` 可测量一万个临时空文件的扫描、排序、搜索、选片和内存开销，不能代替真实素材的解码与滚动测试。

## 反馈与项目资料

[提交问题](https://github.com/DominicDai/Phinder/issues/new)时，请附上「关于 Phinder」中的版本、Mac 芯片、macOS 版本和复现步骤。请先遮挡截图中的私人路径和素材。

[版本记录](docs/PRODUCT.md) · [需求与验收](docs/BACKLOG.md) · [构建与测试](#本地构建与测试) · [MIT 许可](LICENSE) · [应用图标授权说明](Assets/README.md)
