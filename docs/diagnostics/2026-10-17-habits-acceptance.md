# Habits 验收报告 — 2026-10-17

分支 `habits`（worktree `DayTimeline-habits`），起点 fb13331，尚未推送、尚未合并进主工作区。

| 步骤 | 提交 | 内容 |
|---|---|---|
| 1 | 951613f | 日期规则 `HabitDatePolicy` |
| 2 | 5a3e33f | 同格多条记录的取舍 `HabitEntryResolutionPolicy`、大小、快照 |
| 3 | 0df0d0a | 两个 SwiftData 模型，加进 schema V1；迁移演练记录 |
| 4 | c9a2e9c | `HabitStore`、调色板 |
| 5 | 6d936aa | 圆点、花边、打卡编辑面板 |
| 6 | e302987 | 表格、固定表头和日期列、窗口扩展、自动刷新 |
| 7 | 5b6cb30 | 习惯管理、空状态、Tasks 第三个入口 |

## 总体结果

- `Scripts/run-tests.sh`（独立 TMPDIR）：**64 passed, 0 failed**。起点时为 56，新增 8 个 Habits 测试，原有测试全部照旧通过。
- `Tests/Native/` 的原生集成测试没有运行（它们不在 run-tests.sh 里，Habits 也没有原生测试）。
- Debug 构建：macOS（arm64）通过，iOS Simulator（generic）通过；Habits 文件没有编译警告。
- **界面没有实际点按检查。** 模拟器点按工具被本机权限规则拦下，Yongxi 决定先提交。凡是需要看、点的项目都标为"未实测"，等合并后 Yongxi 在 Xcode 里看。

## 功能验收（设计 §8）

| # | 验收项 | 结果 | 依据 |
|---|---|---|---|
| 1 | Tasks 有第三个 Habits 入口，DO 和 Matrix 原有行为可用 | 代码层面通过；界面未实测 | `HabitsSurfaceSourceTests`：三个选项、`.habits` 分支、存储键 `dayTimeline.tasks.surfaceMode` 不变、旧值回落规则不变。DO / Matrix 的代码没有改。 |
| 2 | 创建并排列多个有名称、颜色的习惯；归档后恢复看到原历史 | 逻辑通过；界面未实测 | `HabitStoreTests`：空标题拒绝、自动取第一个未用颜色、排在最后、拖动排序重新编号并在重开后保持、归档和恢复后打卡记录还在。`HabitsSurfaceSourceTests`：管理页有 onMove、归档、恢复，没有删除。 |
| 3 | 日期连续滚动经过月底、跨年、闰日，点号格式；表头和日期列对齐 | 日期规则通过；滚动和对齐未实测 | `HabitDatePolicyTests`：月底、跨年、2028 / 2000 闰日、2100 非闰年、`10.17` / `1.05` 格式、夏令时、窗口扩展后连续不重复。`HabitGridSourceTests`：按 Matrix 方式做固定表头，行 ID 用 `HabitDay.key`，行高固定 44。 |
| 4 | 今天行浅底色；跨午夜 / 回前台后正确移动；旧记录不重新归日 | 部分通过；界面未实测 | 今天由 `CalendarTimeContext`（设备时区）换算，底色见 `HabitGridSourceTests`。记录按存储的 `dayKey` 归属，换时区不会重新归日（`HabitDatePolicyTests` 时区用例）。跨午夜依赖 CalendarStore 现有的 timeContext 更新，没有专门测试；回前台时 refresh（源码测试）。 |
| 5 | 点空格只打卡一次；默认中号；未来不可打卡；过去可补 | 逻辑通过；点按未实测 | `HabitStoreTests`：连点两次只有一条、中号、明天的打卡和保存都报 `futureDay` 且不写入、昨天可以打卡。`HabitGridSourceTests`：未来格子 `.disabled`，点空格调用 checkIn。 |
| 6 | 点圆点编辑大小和文字；不保存退出不改记录；重开后结果仍在 | 逻辑通过；面板未实测 | `HabitStoreTests`：保存大小和备注后重建容器读回。`HabitDotSourceTests`：只有 Save 调用 `saveEntry`，Cancel 只关闭，大小和备注是 `@State` 草稿。 |
| 7 | 只有非空备注显示花边；删备注后消失；三档大小不改行高和触控区 | 代码层面通过；视觉未实测 | `HabitEntryResolutionTests`：只有空白的备注 `hasNote` 为 false。`HabitDotSourceTests`：花边只在 `hasNote` 时画，格子固定 44×44，直径来自 `diameter`，没有文字或角标。 |
| 8 | 取消有备注的打卡先确认；确认后格子空；再打卡不恢复备注 | 逻辑通过；确认框未实测 | `HabitStoreTests`：取消后格子空、记录保留，再打卡复用同一条记录，备注为空、中号。`HabitDotSourceTests`：已保存的备注非空时，Remove Check-in 先弹确认。 |
| 9 | 多设备同格重复只展示一个；远端的大小、备注、取消刷新后可见 | 本地模拟通过；真实两台设备未实测 | `HabitEntryResolutionTests`：全排列下结果和顺序无关，较新的取消压住较旧的完成。`HabitStoreTests`：另一个 context 插入副本后只显示一条；更晚的取消不让旧的完成复活；本机时钟慢时编辑仍然胜出，并写入所有副本；refresh 后能看到另一个 context 的修改。 |
| 10 | 保存失败有错误反馈，草稿可重试；不影响其他页面待保存的编辑 | 逻辑通过；界面未实测 | `HabitStoreTests`：注入保存失败后发布错误、快照不变、失败的新建不留残余，重试成功。HabitStore 每次写入都用自己的新 context，从不碰 mainContext，但没有专门测"Calendar 有未保存编辑时 Habits 保存失败"的组合。编辑面板保存失败不关闭（源码测试）。 |

## 数据迁移

见 `2026-10-17-habits-schema-migration.md`。采用"加进 V1"：三组旧库形状都通过，没有错误；V2 方案会拒绝打开不完全匹配的旧库。
**这和设计 §7 原来写的"新增 V2"不同**，是演练后按规则改的，schema 顶部注释已经更新。

## 测不了 / 未实测的项目

- **Mac 界面**：worktree 构建的 macOS App 和真实 App 共用 App Group，运行会升级真实数据库，所以没有运行。
- **Mac 上向上加日期时的滚动补偿**：按 NSScrollView 翻转坐标写的，没有实测；iOS 也同样没有实测。
- **两台真实设备之间的 iCloud 同步**：演练和测试都关掉了 CloudKit。新记录类型上传到 CloudKit 的过程也没有实测。
- **真机手势**、**VoiceOver / 屏幕阅读器**：没有实测；只有辅助功能文案的源码检查。
- **所有界面视觉**：窄屏和宽屏、深色模式、花边、今日底色、横向滚动、固定表头对齐、编辑面板（iPhone sheet、iPad / Mac popover）。

## 设计没写到、按默认做法处理的地方（请 Yongxi 留意）

1. 恢复归档的习惯时，排到当前列表最后，而不是回到原来的位置。
2. 调色板 10 色（Coral、Orange、Mustard、Green、Teal、Blue、Indigo、Purple、Rose、Taupe）。新建时取第一个没被未归档习惯用过的颜色；10 色都用过以后，取用得最少的那个。
3. 花边：8 片椭圆，不透明度 0.42，向外伸出 1.8 pt（小号）到 3 pt（大号）。
4. 列宽 72 pt，日期列 64 pt，表头 52 pt，行高 44 pt。日期列只显示 `10.17` 这样的日期，不显示星期；完整日期给辅助功能读。
5. 删除带备注打卡前的确认，用的是 alert（"Remove this check-in?"），因为它在 popover 和 sheet 里都能用。
6. 工具区顺序：年份、Today、New Habit、Manage。空状态有归档习惯时，额外显示 Manage，方便恢复。
7. Mac 的滚动偏移观察，是从 MatrixGridView 复制了一份 Habits 自己的版本。原来那份是 private 的，而 MatrixGridView 在主工作区有 Codex 未提交的改动，所以没有去改它。
8. Mac 上旧的分离库恢复（detached-store recovery）不复制 Habits 数据。旧库里本来就没有 Habits，所以不受影响。
9. iPhone 上编辑面板挂在每个格子上。如果打开面板时把那一行滚出屏幕，面板可能被关掉（未实测）。

## 合并前要做的事

- Codex 在主工作区的改动先提交（会和 habits 一起改到 `project.pbxproj`、`DayTimelineApp.swift`，预计只需要处理 pbxproj 的文本冲突）。
- habits 变基到最新 main，重跑测试和两个构建。
- 先备份 Mac 上的真实数据库，再在 Mac 上运行合并后的 App。
