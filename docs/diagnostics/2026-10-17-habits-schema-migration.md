# Habits 数据结构迁移演练 — 2026-10-17

## 结论

采用 **"加进 V1"**：`PersistedHabit`、`PersistedHabitEntry` 直接加进 `DayTimelineSchemaV1.models`，
迁移计划不加阶段，和 24da2f0 给计划加归档字段的做法一样。三组旧库全部通过。

"V2"（V1 保留 19 个模型，新增 2.0.0 共 21 个模型，加一个 V1 → V2 轻量阶段）只有在旧库和
V1 的模型完全一致时才能打开；旧库少一个或多一个字段就报
`Cannot use staged migration with an unknown model version.`（NSCocoaErrorDomain 134504），
整个容器打不开。V2 打开成功后，再给共用模型加一个带默认值的字段，也同样打不开。
所以按推荐规则不选 V2。

## 怎么演练的

全部在 worktree 的 `work/rehearsal/`（已被 git 忽略）里进行，所有配置 `cloudKitDatabase: .none`，
没有打开 Group Container 里的真实数据库，没有启动 App。

建库和开库都按 `DayTimelineApp.makeSplitContainer` 的方式：两个配置 `DayTimelineSynced`
（`DayTimelineCloudSync-v1.store`，synchronizedSchema 的 15 个模型）和 `DayTimelineLocal`
（`DayTimelineLocal.store`，localSchema 的 4 个模型），容器 schema 为
`Schema(versionedSchema:)`，带 `DayTimelineMigrationPlan`，URL 指向临时目录。

旧库三组，模型文件用 `git archive` 从对应提交导出，用 swiftc 编成建库小程序：

| 组 | 模型来源 | 说明 |
|---|---|---|
| A | fb13331（habits 分支起点） | 有计划归档字段 |
| A+ | A + 主工作区未提交的 `PersistedMatrix.showPeriodDateRanges`（只读复制） | Yongxi 在 Xcode 运行过 Codex 改动时，真实库就是这个形状 |
| B | `24da2f0^` | 还没有计划归档字段，模拟很久没更新的设备 |

每组写入：一个已归档分类、一个计划（A / A+ 带 `archivedAt` 和一条 `archivedOccurrenceStartTimeValues`）、
一个 Matrix（A+ 把 `showPeriodDateRanges` 设为 true）、一个本地 `PersistedActiveTimer`。

新代码有两种：
- **rebased**：A+ 的模型（含 `showPeriodDateRanges`）+ 两个 Habits 模型，代表 habits 变基到含 Codex 提交的 main 之后真正会发布的代码。三组都用它打开。
- **base**：A 的模型 + 两个 Habits 模型，代表 habits 分支当前的提交。用它打开 A、B 两组（A+ 库多出的字段这份代码没有，不是会发生的组合，没测）。

每一项：复制一份旧库 → 用新代码打开并核对原记录（数量、id、标题、归档字段、`showPeriodDateRanges`、计时器）
→ 写入一个习惯和一条打卡并保存 → 进程退出 → 再开一个进程打开、核对原记录和习惯、打卡逐字段一致。
第 5 项：在上一步成功的库的副本上，用"给 `PersistedMatrix` 再加 `var rehearsalExtraFlag: Bool = false`"的代码
再打开一次，模拟以后 Codex 直接加字段。日志用 `OS_ACTIVITY_DT_MODE=1` 收集 Core Data 输出。

## 结果

| 方案 | 新代码 | 旧库 | 打开 + 写入 | 重开读回 | 第 5 项：再加字段后打开 |
|---|---|---|---|---|---|
| 加进 V1 | rebased | A | 通过 | 通过 | 通过 |
| 加进 V1 | rebased | A+ | 通过 | 通过 | 通过 |
| 加进 V1 | rebased | B | 通过 | 通过 | 通过 |
| 加进 V1 | base | A | 通过 | 通过 | 通过 |
| 加进 V1 | base | B | 通过 | 通过 | 通过 |
| V2 | rebased | A | **打不开** | — | — |
| V2 | rebased | A+ | 通过 | 通过 | **打不开** |
| V2 | rebased | B | **打不开** | — | — |
| V2 | base | A | 通过 | 通过 | **打不开** |
| V2 | base | B | **打不开** | — | — |

"加进 V1"的所有运行：原记录一条不少，归档字段和 `showPeriodDateRanges` 原值保留（B 组读到默认值），
日志里没有任何 error / warning / fault。

V2 的规律：旧库的模型和新代码里 V1 的模型完全一致时能升级（rebased × A+、base × A），否则不能。
rebased × A 打不开，是因为新代码的 V1 已经带上 `showPeriodDateRanges`，A 库没有这个字段。

V2 所有失败的报错原文相同（以 rebased × B 为例，摘要）：

```
CoreData: error: addPersistentStoreWithType:configuration:URL:options:error: returned error NSCocoaErrorDomain (134504)
CoreData: error: 	NSLocalizedDescription : Cannot use staged migration with an unknown model version.
CoreData: error: configuration: DayTimelineLocal
CoreData: annotation: 	NSPersistentStoreStagedMigrationManagerOptionKey : <SwiftData.DefaultMigrationManager: …>
[DataStore] Unresolved error loading container Error Domain=NSCocoaErrorDomain Code=134504 "Cannot use staged migration with an unknown model version."
OPEN FAILED: SwiftDataError(_error: SwiftData.SwiftDataError._Error.loadIssueModelContainer, _explanation: nil)
```

报错指向 `DayTimelineLocal`：本地库的 4 个模型虽然没变，版本校验看的是整个版本化 schema，
所以同步库的模型变化也会让本地库被判为未知版本。

## 对以后的影响

- 现在没有迁移阶段：可以直接加新模型、给模型加带默认值或可选的字段，SwiftData 自动推断轻量迁移。
- 一旦加了迁移阶段，每个旧版本的模型都必须原样冻结；之后任何模型变化（包括只加一个默认值字段）都要开新版本。
  如果哪天真的需要阶段，要先把现有类冻结成 V1 的嵌套类型，而不是和新版本共用同一批类。

## 没有实测的

- 演练关掉了 CloudKit；真实同步库开着 CloudKit（`.private(...)`），带 CloudKit 时的打开和新记录类型的上传没有实测。
- 没有在 iOS 设备或模拟器上演练，只在 macOS 进程里跑。
- 没有碰真实数据库；把 habits 合并进主工作区之前，仍要先备份 Mac 上的真实库。
