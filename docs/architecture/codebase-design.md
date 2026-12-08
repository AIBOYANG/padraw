# Padraw 理想代码库架构与接口设计

本文档使用 `codebase-design` 的深模块设计方法与 [GLOSSARY.md](../../GLOSSARY.md) 的统一词条，定义 Padraw 的工程目录组织、各**模块（Module）**的公开**接口（Interface）**、**接缝（Seam）**位置、**适配器（Adapter）**拆分，以及支持多 Agent 并行无冲突开发的工程规则。

---

## 1. 备选架构对比（Design It Twice）

在敲定最终结构前，我们从三个截然不同的极端方向做了推演对比：

1. **方向 A：单一巨型引擎模块（极简接缝优先）**
   - 把状态机、圆盘几何、像素裁边全部塞进同一个 `PadrawCore` 目标，对外只留一个 `PadrawEngine` 类和两个外部协议。
   - **优缺点**：单点测试**杠杆率（Leverage）**极高，但所有文件共享同一个模块命名空间，容易互相偷调内部方法；多个 Agent 同时改圆盘、小画框和图像算法时会在单文件上频繁撞车。
2. **方向 B：多目标无环图拆分（多 Agent 并行与局部性优先）**
   - 将领域值类型和日志句柄冻结在最底层，把圆盘界面、小画框界面、设置弹窗界面、像素流水线、连续互通桥接、系统能力拆成 6 个互不引用的独立 SwiftPM 目标，仅在顶层协调器汇总。
   - **优缺点**：物理目录与编译器模块墙完全对齐，6 个 Agent 可以同时在 6 个文件夹里并行施工且零合并冲突，未来单独迭代圆盘或设置面板时**局部性（Locality）**极佳；但若对所有系统调用都套一层协议，会产生多余的浅包装。
3. **方向 C：全端口适配器隔离（系统风险隔离优先）**
   - 严格区分苹果私有框架风险，为连续互通控制器设计运行时探测与手动降级双模式，并在成品图中保留未裁边底版以支撑「补两笔」。
   - **优缺点**：系统大版本升级时的容灾设计最扎实，但给剪贴板、配置存储也额外造了单用途协议，略显繁琐。

### 最终推荐：融合三者长处的「单向星型深模块架构」

我们采用 **方向 B 的物理多目标无冲突分层** 作为骨架，吸收 **方向 A 的高杠杆协调器测试面与免多余协议技巧**（剪贴板与归档目录直接注入系统原生可隔离实例，不造空壳协议），并合入 **方向 C 的私有框架自动降级兜底与「补两笔」未裁边画幅保留机制**。

---

## 2. 仓库目录结构与单向依赖图

仓库由**极薄的宿主应用壳（`PadrawMac/`）**与**核心本地包（`Packages/PadrawKit/`）**组成。Xcode 使用目录同步组自动识别文件，SwiftPM 按目标文件夹自动发现源码：任何时候新增、拆分或删除代码文件，**均无需手工修改 `Padraw.xcodeproj/project.pbxproj`**，从根源消灭多 Agent 协作时最常见的工程文件冲突。

```text
padraw/
├── GLOSSARY.md                                 # 领域统一词典（无实现细节）
├── README.md                                   # 项目说明与构建指南
├── scripts/
│   ├── check.sh                                # 一键门禁：lint-repo.sh + swift test + 隔离 xcodebuild + TLC
│   ├── lint-repo.sh                            # 8 项结构与不变量守卫（层级隔离、AppKit 规则、文件行数等）
│   └── install-local-app.sh                    # 原子安装到 /Applications/Padraw.app 并保护 TCC 权限
├── verification/
│   └── formal/session-lifecycle/               # SketchSession.tla 形式化模型与 TLC 脚本
├── docs/
│   ├── adr/                                    # 核心架构决策记录（0001, 0002...）
│   ├── spec/
│   │   └── v1-padraw.md                        # V1 产品与行为规格说明
│   └── architecture/
│       └── codebase-design.md                  # 本架构与接口设计蓝图
├── Padraw.xcodeproj/                           # 仅做薄壳宿主打包（ENABLE_APP_SANDBOX = NO）
├── PadrawMac/                                  # [第 3 层：极薄装配根，仅 2 个文件]
│   ├── PadrawMacApp.swift                      # @main 入口、MenuBarExtra 与 SettingsPopoverHostView
│   ├── PadrawAppContainer.swift                # 组装全部真实适配器、构造 SettingsPopoverActions
│   └── Assets.xcassets/
└── Packages/
    └── PadrawKit/                              # 所有业务逻辑与界面模块（支持秒级 swift test）
        ├── Package.swift                       # Swift 6.0, macOS 14+, 默认 MainActor 隔离
        ├── Sources/
        │   ├── PadrawModels/                   # [第 0 层：冻结值类型，零依赖]
        │   │   ├── SketchOrigin.swift          # 三种固定起点枚举
        │   │   ├── SheetTone.swift             # 空白画纸三种底色定义与权威 RGB（SheetToneRGB）
        │   │   ├── TargetDevice.swift          # 目标设备值类型与默认排序规则
        │   │   ├── KeyCombo.swift              # 快捷键组合值类型
        │   │   ├── LaunchWheelStyleVariant.swift # 唤起圆盘风格枚举（liquidGlass / floatingPetals）
        │   │   ├── MarkupConnectionMode.swift  # 连续互通自动/手动降级状态枚举
        │   │   ├── StageAction.swift           # 小画框向上汇报的用户动作枚举
        │   │   ├── StageErrorRecovery.swift    # 错误卡显式恢复动作枚举（不再靠中文字符串匹配）
        │   │   └── PadrawSettings.swift        # 唯一用户配置快照（含圆盘风格、Stage 记忆尺寸）
        │   │
        │   ├── PadrawDiagnostics/              # [第 0 层：统一结构化日志，零依赖]
        │   │   └── PadrawDiagnostics.swift     # PadrawLog（OSLog 统一 subsystem: com.yangyuxuan.padraw）
        │   │
        │   ├── PadrawDesign/                   # [第 0.5 层：设计 Token 与交互动效]
        │   │   ├── PadrawMotion.swift          # 动效 Token、Reduce Motion 分支与弹窗过渡曲线
        │   │   ├── PadrawSurface.swift         # 深色玻璃表面、描边与交互填充 Token
        │   │   ├── PadrawPopoverPalette.swift  # 菜单栏设置弹窗共享调色盘与排版 Token
        │   │   ├── PadrawHaptics.swift         # 触觉反馈封装
        │   │   └── PadrawInteractiveStyle.swift # 通用可交互按钮样式
        │   │
        │   ├── ImageStudio/                    # [第 1 层 · Agent A] 纯内存像素工作坊
        │   │   ├── ImageStudio.swift           # 公开接口：prepareBlankSheet / prepareExternalImage / finalize / hasMeaningfulTransparency
        │   │   ├── BlankSheetRenderer.swift    # 内部实现：三色画纸（消费 SheetTone.backgroundRGB）与边界参考框
        │   │   ├── AutoCropScanner.swift       # 内部实现：参考框剥离与底色像素边界扫描
        │   │   └── TransparencyScanner.swift   # 内部实现：RGBA32 快速路径 + 16-bit/float 条带透明通道检测
        │   │
        │   ├── ContinuityBridge/               # [第 1 层 · Agent B] iPad 连续互通与标记接缝
        │   │   ├── MarkupDriver.swift          # 接缝 #1 公开接口（协议 + 事件 + 错误类型）
        │   │   ├── AppleSidecarMarkupAdapter.swift  # 生产适配器：封装 MarkupUI + AKSidecarController
        │   │   ├── RuntimeSymbolProbe.swift    # 内部实现：ObjC 动态符号探测
        │   │   ├── ObjCRuntimeInvoker.swift    # 内部实现：类型化 ObjC 消息派发
        │   │   └── SidecarKVOBridge.swift      # 内部实现：远端设备状态 KVO 桥接
        │   │
        │   ├── SystemIO/                       # [第 1 层 · Agent C] Mac 系统输入输出工具箱
        │   │   ├── RegionCapturer.swift        # 接缝 #2 公开接口 + SystemScreenCaptureAdapter
        │   │   ├── HotkeyMonitor.swift         # 接缝 #3 公开接口 + CarbonHotkeyAdapter
        │   │   ├── ClipboardVault.swift        # 剪贴板快照、图片读取、瞬态写入与「放弃」无损还原
        │   │   ├── ArchiveStore.swift          # 归档目录自动建夹与时间戳原子落盘
        │   │   └── SettingsStore.swift         # 基于 UserDefaults 的统一配置存储（含旧键迁移）
        │   │
        │   ├── LaunchWheelUI/                  # [第 1 层 · Agent D] 黑色唤起圆盘模块
        │   │   ├── LaunchWheelPresenter.swift  # 公开接口（LaunchWheelPresenting）与生命周期编排
        │   │   ├── Engine/
        │   │   │   ├── WheelGestureEngine.swift     # 纯手势状态机 + WheelDisplaySnapshot（唯一几何真源）
        │   │   │   └── LaunchWheelDisplayState.swift # Observable 显示状态、SectorSpec 与 LaunchWheelTiming
        │   │   ├── Window/
        │   │   │   └── LaunchWheelPanel.swift       # 不抢焦点透明 NSPanel（强制 .darkAqua）
        │   │   └── Styles/
        │   │       ├── LaunchWheelView.swift        # 风格分发入口
        │   │       ├── LiquidGlassWheelView.swift   # 液态深玻风格
        │   │       ├── FloatingPetalsWheelView.swift # 浮空花瓣风格
        │   │       ├── LaunchWheelShapes.swift      # 扇形 / 圆角花瓣几何 Shape
        │   │       └── LaunchWheelSharedComponents.swift # 中心枢纽、指针指示器、扇区标签
        │   │
        │   ├── StageUI/                        # [第 1 层 · Agent E] 桌面唯一小画框模块
        │   │   ├── StagePresenter.swift        # 公开接口（StagePresenting）与面板编排
        │   │   ├── StageViewModel.swift        # StageDisplayState 与 StageViewModel
        │   │   ├── Window/
        │   │   │   ├── StagePanel.swift             # 悬浮 NSPanel（省略 .resizable，强制 .darkAqua）
        │   │   │   ├── StageFrameMorphAnimator.swift # 120Hz 帧插值与外部原点偏移同步
        │   │   │   ├── StageWindowGeometry.swift    # 纯窗口尺寸夹紧、8 向缩放与角落复位几何
        │   │   │   ├── StageResizeContainerView.swift # 8 向缩放事件追踪与 Esc 回滚
        │   │   │   ├── StageResizeHandleView.swift  # 边缘/角落缩放命中与光标桥接
        │   │   │   └── StageAppKitBridges.swift     # 拖拽期间 Carbon Esc 热键与标题栏拖动桥接
        │   │   └── Views/
        │   │       ├── StageChromeView.swift        # 小画框外壳、顶栏/错误卡/动作栏容器
        │   │       ├── StageLiveView.swift          # 实时绘制态顶栏与手动降级提示条
        │   │       ├── StageCompletedView.swift     # 完成态顶栏、自动裁边切换与底部五大动作栏
        │   │       ├── LiveCanvasHostView.swift     # 实时 NSView 画布宿主
        │   │       └── DraggableArtworkView.swift   # 成品图展示与 Finder/IM 拖出（消费预计算 hasTransparency）
        │   │
        │   ├── SettingsUI/                     # [第 1 层 · Agent F] 菜单栏设置弹窗模块
        │   │   ├── SettingsPopoverActions.swift # 纯动作回调结构（与 PadrawSession 解耦）
        │   │   ├── SettingsPopoverView.swift    # 菜单栏主弹窗视图（强制 .darkAqua）
        │   │   ├── HotkeyRecorderView.swift     # 快捷键录制器（含可单测控制器状态机）
        │   │   ├── SheetTonePickerView.swift    # 空白画纸底色选择器（消费 SheetTone.backgroundRGB）
        │   │   └── DeviceListSectionView.swift  # 附近 iPad/iPhone 设备列表区
        │   │
        │   └── PadrawSession/                  # [第 2 层：最高测试接缝 · 会话总导演]
        │       ├── SessionState.swift                           # [TLA+ 验证] SessionPhase 状态枚举
        │       ├── SketchSessionController.swift                # [TLA+ 验证] 热键入口、圆盘协调与单实例抢占
        │       ├── SketchSessionController+RoundLifecycle.swift # [TLA+ 验证] 底图准备、连板生命周期与落盘
        │       └── SketchSessionController+StageActions.swift   # [TLA+ 验证] 切换设备、裁边、保存、补两笔、放弃
        │
        └── Tests/
            ├── PadrawTestSupport/              # [仅测试目标，不打入发布产物] 全部 Simulated* 测试适配器与图像夹具
            ├── PadrawModelsTests/              # 值类型、KeyCombo、Settings 兼容解码与设备排序测试
            ├── PadrawDesignTests/              # 动效 Token 与 Reduce Motion 契约测试
            ├── ImageStudioTests/               # 像素精度、自动裁边与 TransparencyScanner 测试
            ├── ContinuityBridgeTests/          # 私有符号探测与 Sidecar 适配器测试
            ├── SystemIOTests/                  # 独立剪贴板还原、临时归档、配置迁移与适配器测试
            ├── LaunchWheelUITests/             # 手势引擎、displaySnapshot、Timing、面板几何与生命周期测试
            ├── StageUITests/                   # 窗口几何、8 向缩放、面板过渡、中途中止与拖出视图测试
            ├── SettingsUITests/                # 快捷键录制控制器单元测试
            └── PadrawSessionTests/             # [主测试面] 全链路用户故事、并发抢占与圆盘集成测试
```

### 依赖规则（编译器 + `scripts/lint-repo.sh` 双重强制执行）

```text
                    ┌──────────────────┐
                    │   PadrawMacApp   │  (第 3 层：极薄装配根)
                    └────────┬─────────┘
                             ▼
                    ┌──────────────────┐
                    │  PadrawSession   │  (第 2 层：会话总导演 · TLA+ 验证面)
                    └────────┬─────────┘
   ┌──────────┬──────────┬───┴────┬──────────────┬───────────┬────────────┐
   ▼          ▼          ▼        ▼              ▼           ▼            ▼
┌───────┐┌──────────┐┌────────┐┌───────────┐┌─────────┐┌───────────┐
│ Image ││Continuity││SystemIO││LaunchWheel││ StageUI ││SettingsUI │ (第 1 层：彼此零依赖！)
│Studio ││  Bridge  ││        ││    UI     ││         ││           │
└───┬───┘└────┬─────┘└───┬────┘└─────┬─────┘└────┬────┘└─────┬─────┘
    │         │          │           └──────┬────┴───────────┘
    │         │          │                  ▼
    │         │          │         ┌─────────────────┐
    │         │          │         │  PadrawDesign   │ (第 0.5 层：纯 UI Token)
    │         │          │         └────────┬────────┘
    └─────────┴──────────┴──────────────────┤
                                            ▼
                     ┌──────────────────────┴──────────────────────┐
                     │  PadrawModels  (值类型) + PadrawDiagnostics  │ (第 0 层：零依赖)
                     └─────────────────────────────────────────────┘
```

第 1 层的六个模块之间**没有任何横向引用**，由 `scripts/lint-repo.sh`（`layer1-isolation`）在每次 `./scripts/check.sh` 强制校验。例如 `StageUI` 只接收 `NSView` 实时画布、预计算的 `hasTransparency: Bool` 和 `[TargetDevice]` 列表，完全不知道 `ContinuityBridge` 或 `ImageStudio` 的存在；`SettingsUI` 只接收 `SettingsPopoverActions` 闭包结构体，完全不依赖 `PadrawSession`。

---

## 3. 依赖分类与接缝纪律（Seam Discipline）

遵循 `DEEPENING.md` 的四类依赖划分与**双适配器铁律（只有一个实现的接口纯属多余间接层，绝不引入协议）**：

1. **进程内纯计算（In-process，零协议、零桩对象）**：
   - `PadrawModels`、`ImageStudio`（含 `TransparencyScanner`）、`LaunchWheelUI` 内的 `WheelGestureEngine`、`StageUI` 内的 `StageWindowGeometry`、`PadrawSession` 状态转换规则。直接喂入真实数据验证输出。
2. **本地可替换依赖（Local-substitutable，直接注入原生隔离实例，不包自定义协议）**：
   - `ClipboardVault`：生产环境注入 `NSPasteboard.general`，测试环境注入 `NSPasteboard.withUniqueName()`，真实测通多格式粘贴板读写与还原，且绝不污染开发者本机剪贴板。
   - `SettingsStore`：生产环境注入 `UserDefaults.standard`，测试环境注入 `UserDefaults(suiteName:)`。
   - `ArchiveStore`：生产环境传入 `~/Pictures/Padraw`，测试环境传入临时文件夹 `URL`。
3. **跨网络自有服务（Remote but owned）**：
   - **无**（依据 ADR-0001，已砍掉自研 iPad 客户端与自定义局域网协议）。
4. **真正外部与系统特权依赖（协议接缝 + 生产适配器 + `PadrawTestSupport` 模拟适配器）**：
   - **接缝 #1 `MarkupDriver`**：连接苹果私有框架 `MarkupUI` / `AKSidecarController` 与附近真机 iPad（`AppleSidecarMarkupAdapter` + `SimulatedMarkupAdapter`）。
   - **接缝 #2 `RegionCapturer`**：触发系统交互式框选截屏与屏幕录制权限（`SystemScreenCaptureAdapter` + `SimulatedScreenCaptureAdapter`）。
   - **接缝 #3 `HotkeyMonitor`**：注册免辅助功能权限的全局热键按下与松开事件（`CarbonHotkeyAdapter` + `SimulatedHotkeyAdapter`）。
   - **界面呈现接缝 `LaunchWheelPresenting` / `StagePresenting`**：使 `PadrawSessionTests` 能在无窗口环境下毫秒级验收完整会话生命周期（`LaunchWheelPresenter` / `StagePresenter` + `PadrawTestSupport` 中的 `Simulated*` 适配器）。

所有 `Simulated*` 测试适配器统一归口在内部测试目标 `Packages/PadrawKit/Tests/PadrawTestSupport/`，绝不打入发布的 `PadrawKit` 产物。

---

## 4. 各深模块（Deep Modules）的核心接口约定

- **`PadrawModels`**：冻结领域值类型，包括 `SketchOrigin`、`SheetTone`（含权威 `SheetTone.backgroundRGB` 供画纸渲染和设置预览共用）、`TargetDevice`、`KeyCombo`、`LaunchWheelStyleVariant`、`StageSize`、`StageAction`、`StageErrorRecovery` 和统一 `PadrawSettings`。
- **`PadrawDiagnostics`**：统一 `PadrawLog`（`subsystem = "com.yangyuxuan.padraw"`），提供 `session`、`continuity`、`systemIO`、`wheel`、`stage`、`settings`、`image` 七个 category，与 `control-padraw logs` 一一对应。
- **`ImageStudio`**：通过 `prepareBlankSheet`、`prepareExternalImage`、`finalize(rendered:from:)` 隐藏底纸绘制、参考框剥离、自动裁边、双底版保留和透明通道一次性预扫描（`FinishedArtwork.hasTransparency`）。
- **`LaunchWheelUI`**：`WheelGestureEngine` 同时拥有手势状态机和 `displaySnapshot(at:)` 呈现几何计算；`LaunchWheelTiming` 统一管理退出等待时长与 SwiftUI 动画曲线；对外只暴露 `LaunchWheelPresenting.pickOrigin(around:hasClipboardImage:style:)`。
- **`StageUI`**：`Window/` 隔离全部 AppKit 非激活悬浮窗、120Hz 帧插值（`StageFrameMorphAnimator`）和 8 向缩放追踪；`Views/` 专注 SwiftUI/NSView 视觉呈现与拖出交互；对外只暴露 `StagePresenting`。
- **`SettingsUI`**：独立 Layer 1 菜单栏设置面板模块，通过 `SettingsPopoverActions` 接收宿主行为，不耦合 `PadrawSession`。
- **`PadrawSession`**：唯一会话总导演，4 个核心状态文件受 `SketchSession.tla` + TLC + `formal-verification-sync` 指纹保护。

---

## 5. 维护与多 Agent 协作速查表（「改什么去哪找 · 改完跑什么测」）

以后无论是自己改需求，还是同时派多个 Agent 并行干活，按表直达唯一模块与测试面：

| 你想新增、修改或排查的功能 | 唯一改动目录 / 文件 | 对应单元测试目标 / 门禁 | 会不会影响其他 Layer 1 模块？ |
| :--- | :--- | :--- | :--- |
| 精雕黑色圆盘的**液态深玻 / 浮空花瓣视觉、光效与标签** | `Packages/PadrawKit/Sources/LaunchWheelUI/Styles/` | `LaunchWheelUITests` + `/verify` | 零影响 |
| 调整圆盘**极坐标扇区、死区半径、按住滑选/点按判定或退出时序** | `Packages/PadrawKit/Sources/LaunchWheelUI/Engine/` | `LaunchWheelUITests`（`WheelGestureEngineTests`） | 零影响 |
| 调整圆盘透明窗口位置夹紧或暗色外观 | `Packages/PadrawKit/Sources/LaunchWheelUI/Window/LaunchWheelPanel.swift` | `LaunchWheelUITests`（`LaunchWheelPanelGeometryTests`） | 零影响 |
| 修改**画纸底色、边界参考框、自动裁边或透明通道检测** | `Packages/PadrawKit/Sources/ImageStudio/`（底色 RGB 在 `PadrawModels/SheetTone.swift`） | `ImageStudioTests`（含 `TransparencyScannerTests`） | 零影响 |
| 调整 Mac **小画框窗口定位、120Hz Morph 动画、8 向缩放或 Esc 回滚** | `Packages/PadrawKit/Sources/StageUI/Window/` | `StageUITests`（`StagePanelTransitionsTests`, `StageResizeAndMorphInteractionTests`, `StageWindowGeometryTests`） | 零影响 |
| 调整 Mac **小画框顶栏、按钮、错误恢复卡、拖出缩略图或动画反馈** | `Packages/PadrawKit/Sources/StageUI/Views/` | `StageUITests`（`DraggableArtworkViewTests`） + `/verify` | 零影响 |
| 修改**菜单栏设置弹窗、快捷键录制器、底色选择器或设备列表** | `Packages/PadrawKit/Sources/SettingsUI/` | `SettingsUITests` + `/verify` | 零影响 |
| 适配 macOS 私有 **MarkupUI / Sidecar** 接口或设备发现 | `Packages/PadrawKit/Sources/ContinuityBridge/` | `ContinuityBridgeTests` | 零影响 |
| 修改**归档命名、剪贴板快照还原、截屏或全局热键/配置迁移** | `Packages/PadrawKit/Sources/SystemIO/` | `SystemIOTests` | 零影响 |
| 调整全局**动效曲线、深色表面 Token、弹窗调色盘或触觉反馈** | `Packages/PadrawKit/Sources/PadrawDesign/` | `PadrawDesignTests` | 仅影响 UI 层 |
| 调整整体**会话编排、抢占、补两笔、放弃还原或错误恢复分流** | `Packages/PadrawKit/Sources/PadrawSession/` | `PadrawSessionTests` + TLC (`session-lifecycle`) | 顶层编排 |
| 修改 App 启动装配或菜单栏图标宿主 | `PadrawMac/` | `./scripts/check.sh`（isolated `xcodebuild`） | 极薄装配根 |
| 排查运行时日志问题 | `PadrawDiagnostics` (`subsystem: com.yangyuxuan.padraw`) | `.claude/skills/verify/scripts/control-padraw logs` | 跨全模块统一过滤 |

---

## 6. 工程门禁规范（全部由脚本自动强制）

1. **层级与单文件体积门禁**：`scripts/lint-repo.sh` 自动强制执行 8 项规则——`layer1-isolation`、`unique-targets`、`appkit-window-invariants`、`localized-public-errors`、`accessible-hidden-label-toggles`、`formal-verification-sync`（覆盖 4 个 TLA+ 验证状态文件）、`forced-dark-surface`、`no-tracked-scratch-files` 以及 `max-file-lines`（生产源码单文件 ≤ 600 行，测试文件 ≤ 900 行）。
2. **零 `.pbxproj` 手工编辑**：所有新模块代码放进 `Packages/PadrawKit/Sources/<对应模块>/`，由 SwiftPM 自动编译发现，Xcode 宿主通过同步组自动链接。
3. **一键验收脚本 `./scripts/check.sh`**：每次提交前运行 `./scripts/check.sh`，串联执行 `lint-repo.sh` + `swift test` + 隔离 `DerivedData` 的 `xcodebuild`（自动清理 LaunchServices 注册）+ TLC 形式化模型校验。
