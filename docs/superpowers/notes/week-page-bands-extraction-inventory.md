# WeekTimelinePage 三段拆分调查清单

调查基线：2026-08-31 工作区当前代码。本文的行号均按调查时文件内容记录；行号变化后应以符号位置复核。

## 结论摘要

当前 `WeekTimelinePage` 是一个私有 SwiftUI view，准确范围为 `Views/WeekTimelineView.swift:1257-2258`。它同时拥有星期头部、24 小时 body、tiny-task footer、每页垂直 `ScrollView`、滚动同步桥、拖拽状态、折叠状态和三个外观 `@AppStorage`。

拆分可以保持现有功能，但不能把整个 `body` 原样拆成三个 view：`body` 在 `Views/WeekTimelineView.swift:1373-1416` 负责创建每页纵向滚动容器和绑定 `WeekVerticalScrollBridge`，而新设计要求三个星期共享一个由 native host 创建的垂直滚动容器。可复用的主体是 band 内的纯渲染、布局和交互函数；滚动宿主、跨 band 高度、sheet 状态和 logical-week 生命周期必须上移到共同父容器。

另外，设计/计划使用的 `WeekTimelineSnapshot` 名称目前并不存在。`Shared/Models/WeekTimelineSnapshot.swift:33-49` 定义的是 `WeekTimelineDay` 和 `WeekTimelineBufferWeek`；后者含有 SwiftData reference type 的 `PersistedTinyTaskItem` 数组，并不是严格的 immutable value snapshot。下面因此以 `WeekTimelineBufferWeek` 作为当前代码中 `snapshot` 参数的等价物，并把这个契约差异单独标出。

## 1. `WeekTimelinePage` 的准确边界与主要函数

### 边界

- 起点：`private struct WeekTimelinePage: View`，`Views/WeekTimelineView.swift:1257`。
- 终点：该 struct 的结束大括号，`Views/WeekTimelineView.swift:2258`。
- 起点前的 `WeekTimelineView` 外层 toolbar、List/Timeline 切换、sheet 和虚拟周数据加载不属于 `WeekTimelinePage`；外层入口位于 `Views/WeekTimelineView.swift:331-1246`。
- 起点后的 `WeekTinyMiniFooterView`、`WeekTinyMiniTaskRowView`、布局值类型和 `WeekColumnTimelineBlock` 是同文件的相邻辅助类型，不在 `WeekTimelinePage` struct 内：`Views/WeekTimelineView.swift:2260-2637`。

当前 Timeline 路径由 `virtualWeekPage` 传入单个 week：`Views/WeekTimelineView.swift:632-654`，其中 `weeks` 实际为 `[week]`；`WeekTimelinePage` 的 `weeks` 数组和 `allDays` 聚合仍保留了多 week 形状。

### 字段和主要函数清单

| 位置 | 内容 | 归属建议 |
| --- | --- | --- |
| `1258-1270` | `weeks`、`calendar`、`logicalIndex`、`viewportState`、九个内容回调 | 拆成 band 输入和共同 callback contract；`viewportState` 不应进入单周 band |
| `1271-1276` | `collapsedDueDays`、`collapsedTinyDays`、`expandedTinyDays`、pending-hide 集合、`dragSelection` | 分别留在 header、footer、body 的单周状态；必须按 logical week 保持 identity |
| `1277-1282` | session surface、background、category theme 三个 `@AppStorage` | 目前由 body block 读取；建议由父层读取后作为 plain appearance value 传入 |
| `1284-1301` | 56 pt hour、header/footer row 常量、padding、默认滚动小时等 | 作为 band/host 的明确 layout constants；不得误用 `TimelineLayout.hourHeight` |
| `1303-1371` | `totalHeight`、days、deadline/high-importance/all-day header 高度、tiny footer 高度 | header/footer 的 metric 计算；需要向共同 host 报告 shared max |
| `1373-1416` | `body`、`GeometryReader`、`TimelineView`、每页纵向 `ScrollView`、指标上报 | 必须重写；只有 `TimelineView` 可按需求保留在 body band |
| `1418-1433` | `stickyWeekHeader` | 单周输出应改为一个 header root；当前多 week `LazyHStack` wrapper 不能原样保留 |
| `1435-1455` | `timelineBody` | 单周 body 的横向七列 wrapper；去掉多 week/滚动职责后可重写为纯内容 |
| `1457-1499` | `tinyFooterRow` | 单周 footer root；高度必须和共同 host 的 shared footer metric 对齐 |
| `1501-1582` | metric 上报、tiny task 过滤、footer 高度、折叠、完成延迟、pending-hide | 逻辑可移动，但状态和 metric 回调要注入单周 band |
| `1584-1690` | `dayColumn`、block 渲染、`nowIndicator` | body band 的主要纯渲染路径 |
| `1692-1791` | scroll anchor marker、三个 `ScrollViewProxy` 滚动函数、默认滚动目标 | 当前实现没有调用这些函数；若保留功能，必须改成 native host 的 scroll request；不能原样搬入无 `ScrollViewProxy` 的 band |
| `1793-1897` | 空白处点击建 block、drag preview、macOS drag-to-create | body band 交互；坐标必须继续使用 56 pt/hour |
| `1899-2108` | weekday/date header、高优先级、all-day、deadline、折叠状态 | header band；其中 `normalizedDayKey` 可成为共享日期工具 |
| `2110-2257` | hour guide、overlap grouping/columns、block 宽度/位置、高度和 y 坐标 | body band 纯布局；当前使用的是 Page 内局部算法 |

外层 `WeekTimelineView.header`（view mode、周标题、Quick Calendar、Timeline/List、Now）位于 `Views/WeekTimelineView.swift:500-555`，不应误认为 band header。外层 `content` 和 List/Timeline 路由位于 `Views/WeekTimelineView.swift:557-565`。

## 2. Header band 清单

### 星期和日期

- `stickyWeekHeader(dayColumnWidth:)`：`Views/WeekTimelineView.swift:1418-1433`。当前遍历 `weeks`，每周宽度是 `dayColumnWidth * 7`，每列由 `stickyDayHeader` 渲染。
- `stickyDayHeader(_:width:)`：`Views/WeekTimelineView.swift:1899-1956`。负责窄列/宽列 weekday typography、day number、today blue dot、点击 `onSelectDate`、header 高度、底部和右侧分隔线。
- 需要保留的排版细节：width `< 64` 时使用 narrow weekday 和 14 pt 字体，普通宽度使用 abbreviated weekday 和 title3/body；today dot 由 `calendar.isDateInToday` 决定，见 `1900-1926`。

### 高优先级任务

- `highImportanceHeaderRows(for:)`：`Views/WeekTimelineView.swift:1958-1991`。只显示前两个 `day.highImportanceMemos`，超出的数量显示为 `+N`；每个任务调用 `HighImportanceMemoChipView(isCompact: true, ...)`。
- `highImportanceDisplayRowCount(for:)`：`Views/WeekTimelineView.swift:2018-2025`。决定每个 day 的 rows，且 `maxHighImportanceHeaderRowCount` 在 `1357-1359` 对所有当前 `allDays` 取最大值。
- 数据产生在 `makeWeekTimelineDay`：`Views/WeekTimelineView.swift:821-831`，其中 high-importance 任务来自 `highImportanceMemos(for:)` `1146-1153`；过滤和排序的实现是 `TinyTaskPresentation.highImportanceTasks`，`Views/TasksView.swift:496-520`。
- 视觉/操作依赖 `HighImportanceMemoChipView`：`Views/TasksView.swift:286-335`。toggle、edit、context-menu delete 都由 callback 传入；它自身没有 `@Environment` 或 `@AppStorage`。

### all-day event

- `allDayHeaderRows(for:)`：`Views/WeekTimelineView.swift:1993-2016`。遍历 `day.allDayEvents`，调用 `AllDayScheduledEventRowView`，并以 occurrence 的 event id、start/end 构建 `SelectedTimelineItem.scheduledEvent`。
- `maxAllDayHeaderRowCount`：`Views/WeekTimelineView.swift:1361-1363`；`allDayHeaderHeight`：`1342-1351`。
- `AllDayScheduledEventRowView` 的实际实现是 `Views/TimelineBlockView.swift:182-214`，点击由 `onTap` 继续交给 `onSelectItem`。该 row 是纯内容，没有纵向滚动。

### deadline

- `deadlineHeaderRows(for:)`：`Views/WeekTimelineView.swift:2027-2080`。根据 `deadlinePresentation` 显示未完成 deadline，并在超过折叠阈值时显示 chevron。
- `deadlinePresentation(for:)`：`Views/WeekTimelineView.swift:2082-2087`，调用 `WeekDeadlineHeaderLayoutPolicy.presentation`；政策和 `collapsedLimit = 3` 位于 `Shared/Utils/TimelineLayout.swift:34-60`。
- `deadlineDisplayRowCount(for:)`：`Views/WeekTimelineView.swift:2089-2091`；`maxDeadlineHeaderRowCount`、`deadlineHeaderHeight` 位于 `1353-1355`、`1315-1325`。
- `isDueItemsCollapsed(for:)`、`toggleDueItems(for:)`、`normalizedDayKey(for:)`：`Views/WeekTimelineView.swift:2093-2108`。折叠 key 是 `calendar.startOfDay`，必须随同 header band 的单周状态移动。
- deadline row 使用 `CompactDeadlineListView`：调用点为 `Views/WeekTimelineView.swift:2037-2050`，实现为 `Views/CompactDeadlineListView.swift:3-307`。header 调用时使用 `.constant(true)` / `.constant(false)` 的 binding，并把 completion/edit 交给 `onToggleDeadlineCompletion` / `onSelectDeadline`；因此 deadline 的 chevron 折叠是 Page 自己的状态，不是 `CompactDeadlineListView` 内部 expansion state。

### Header 高度和外观

`stickyHeaderHeight` 是 day title、high-importance、all-day、deadline 四段高度之和，见 `Views/WeekTimelineView.swift:1327-1329`。当前每个 Page 把自己的 metric 写入共同 `WeekTimelineViewportState`，再由 visible weeks 取 max，见 `Views/WeekTimelineView.swift:61-68`、`99-103`。三-slot host 仍需要 shared max，但不应由 dominant week 决定。

## 3. 24 小时 body band 清单

### 网格和时间线

- `timelineBody(currentTime:dayColumnWidth:)`：`Views/WeekTimelineView.swift:1435-1455`。当前是多 week 的 `LazyHStack`，每周再包含七个 `dayColumn`。
- `dayColumn(_:currentTime:width:)`：`Views/WeekTimelineView.swift:1584-1655`。叠放顺序是空白点击层、scroll anchor、hour guide、drag preview、positioned blocks、current-time indicator；总高度为 `totalHeight = 24 * 56 = 1344`，见 `1303-1305`、`1649`。
- `hourGuideLines(width:)`：`Views/WeekTimelineView.swift:2110-2119`，绘制 `0...24` 小时线。
- 新 body band 的固定内容高度应直接保持 `24 * 56`，对应计划 Task 4 的固定 body 高度要求：`docs/superpowers/plans/2026-08-31-three-week-circular-carousel.md:372-374`。

### scheduled / actual session

- 上游数据转换：`makeWeekTimelineDay` 在 `Views/WeekTimelineView.swift:810-831` 先按日过滤 occurrence/session，再把非 all-day scheduled event 和 actual session交给 `timelineItems`。
- `timelineItems(scheduledOccurrences:actualSessions:)`：`Views/WeekTimelineView.swift:1056-1122`，将 scheduled occurrence / actual session 都转换为 `WeekTimelineItem`，补上 linked metadata，并按 start/end 排序。
- `WeekTimelineItem` 的字段定义在 `Shared/Models/WeekTimelineSnapshot.swift:17-31`；day 将 timed items 放在 `items`，all-day 放在 `allDayEvents`，deadline/high-importance/tiny task 分列于 `33-42`。
- `WeekColumnTimelineBlock` 是 Week 页面当前真正使用的 block，调用点为 `Views/WeekTimelineView.swift:1616-1624`，实现为 `Views/WeekTimelineView.swift:2451-2637`。它不是对 `TimelineBlockView` 的直接调用，而是一个 Week 专用 duplicate；`TimelineBlockView` 的通用实现位于 `Views/TimelineBlockView.swift:41-180`。拆分时不要以为替换成通用 view 是无行为变化的重构。
- Week 专用 block 在 `2452-2455` 接收三个外观 raw value，并在 `2592-2615` 解析 `SessionSurfaceStyle`、`AppBackgroundChoice`、`CategoryTheme`，因此这些值必须继续和每个 body block 一致。

### overlap layout

- Week 页面当前使用自己的算法：`positionedItems` `Views/WeekTimelineView.swift:2121-2146` 先裁剪到 day interval 并计算 y/height；`layoutVisibleItems` `2148-2180` 以时间相交建立 clusters；`layoutCluster` `2182-2208` 用 `columnEndTimes` 分配 column；宽度和 x offset 在 `2210-2229`。
- `Shared/Utils/TimelineOverlapLayout.swift:37-148` 存在另一套通用算法，但 Week 页面没有调用它。它的输入是 `TimelineDisplayItem`，而 Page 的输入是 `WeekTimelineItem`；拆分时直接切换到该 utility 会改变类型转换和边界裁剪路径，不能视为原样提取。

### current-time indicator

- `nowIndicator(for:currentTime:width:)`：`Views/WeekTimelineView.swift:1657-1690`。只在当前 day 显示，y 由 `yPosition` 得到；外层 `TimelineView(.periodic(from: .now, by: 60))` 位于 `1383-1411`，负责每分钟更新。
- indicator 不接收 callback、不参与滚动同步，属于 body band 纯渲染；但 `TimelineView` 要留在稳定的 body root 内，避免三 slot 重建时出现重复计时器/刷新抖动。

### 点击、编辑和 drag-to-create

- 空白点击：`blankTimelineTapLayer` `Views/WeekTimelineView.swift:1793-1811`，通过 `SpatialTapGesture` 把 y 交给 `handleBlankTimelineTap`；后者 `1813-1846` 按 15 分钟附近的 `TimelineLayout.clampedEntryStartTime` 建立 `TimelineAddRequest`。
- block 点击：`dayColumn` 中同时存在透明 hit target 的 `onTapGesture` `1608-1614` 和 `WeekColumnTimelineBlock` 自己的 `onTap` `1621-1623`，两者都调用 `onSelectItem`。提取时必须确保不会再叠加一层导致一次点击打开两次详情。
- macOS drag-to-create：`timelineDragGesture(for:)` `Views/WeekTimelineView.swift:1862-1897`，在 `onChanged` 更新 `dragSelection`，在 `onEnded` 创建 `TimelineAddRequest`。`TimelineDragSelection` 的核心实现位于 `Views/DayTimelineView.swift:2082-2155`；预览 view 位于 `2157-2191`，Week 调用点为 `Views/WeekTimelineView.swift:1848-1860`。
- body 的选择/编辑最终经 `onSelectItem` 回到外层 `WeekTimelineView` 的 `selectTimelineItem` `Views/WeekTimelineView.swift:1219-1221`，再由 `selectedDetailItem` sheet 和 `pendingEditItem` 流程处理，sheet 状态及流程位于 `389-423`、`1223-1232`。

## 4. Footer band 清单

### tiny task 内容和高度

- `tinyFooterRow(dayColumnWidth:)`：`Views/WeekTimelineView.swift:1457-1499`。每个 day 生成 `WeekTinyMiniFooterView`，把 `day.tinyTasks` 过滤后的结果传入，并把 add/toggle/edit/delete 回调接出。
- `visibleTinyTasks(for:)`：`Views/WeekTimelineView.swift:1509-1517`，调用 `TinyTaskPresentation.dailyVisibleTasks`。该 presentation 会排除 archived/high-importance、应用 pending-hide 和日期可见性，代码在 `Views/TasksView.swift:468-494`。
- `tinyFooterHeight(for:)`：`Views/WeekTimelineView.swift:1519-1528`，按折叠/展开和最多三条任务计算高度；`tinyFooterRowHeight` 及 `maxTinyFooterHeight` 在 `1365-1371`。

### 完成延迟

- `toggleTinyTask(_:)`：`Views/WeekTimelineView.swift:1556-1567`。未完成任务先加入 `pendingHideTinyIDs`，立即调用外层 toggle，再以 token 调度隐藏。
- `schedulePendingHide(for:token:)`、`clearPendingHide(for:)`：`Views/WeekTimelineView.swift:1569-1582`。延迟常量来自 `TinyTaskPresentation.completedHideDelay = 3`，`Views/TasksView.swift:451-453`。
- 这个延迟只在 footer 的普通 tiny task row 上使用。header 的 high-importance row 直接调用 `onToggleTinyTask`，见 `Views/WeekTimelineView.swift:1963-1975`，不会经过 Page 的 pending-hide 流程；拆分时应保留这个现状，不能把两种完成语义合并。

### 展开、收起、编辑和删除

- 单日折叠：`isTinyFooterCollapsed` / `toggleTinyFooter`，`Views/WeekTimelineView.swift:1530-1545`，状态来自 `collapsedTinyDays`。
- 单日展开更多：`isTinyFooterExpanded` / `toggleTinyFooterExpanded`，`1534-1554`，状态来自 `expandedTinyDays`。
- `WeekTinyMiniFooterView`：`Views/WeekTimelineView.swift:2260-2369`。它渲染标题、折叠按钮、plus add、最多三条/全部任务和 `+N more`；按钮 action 通过参数回调。
- `WeekTinyMiniTaskRowView`：`Views/WeekTimelineView.swift:2371-2422`。圆形完成按钮调用 toggle，标题按钮调用 edit，context menu 的 Delete 调用 delete。
- footer 删除包装在 `tinyFooterRow` `1484-1488`：先清除 pending hide，再调用 `onDeleteTinyTask`。这个清理不能在迁移时漏掉。
- tiny-task 编辑/duplicate sheet 不是 footer 的局部 view，而是父层状态和 sheet：`Views/WeekTimelineView.swift:350-353`、`424-497`；实际 `TinyTaskEditSheet` 的 dismiss environment 和内部 draft state 位于 `Views/TasksView.swift:906-1072`，`TinyTaskDuplicateSheet` 位于 `379-411`。

## 5. 每个 band 的状态、回调、环境和 AppStorage

### Header band

| 类别 | 当前依赖 |
| --- | --- |
| 输入数据 | `WeekTimelineBufferWeek.days`；每个 `WeekTimelineDay.date`、`highImportanceMemos`、`allDayEvents`、`deadlines`，字段见 `Shared/Models/WeekTimelineSnapshot.swift:33-42` |
| 状态 | `collapsedDueDays: Set<Date>`，`Views/WeekTimelineView.swift:1271`；key 通过 `calendar.startOfDay` 归一化 |
| 回调 | `onSelectDate`、`onToggleTinyTask`、`onEditTinyTask`、`onDeleteTinyTask`、`onToggleDeadlineCompletion`、`onSelectDeadline`，声明于 `1262-1270` |
| 计算 | `stickyHeaderHeight`、三个 row-count 和 height 计算 `1315-1363`；deadline policy `Shared/Utils/TimelineLayout.swift:43-60` |
| 直接调用的视图 | `HighImportanceMemoChipView`、`AllDayScheduledEventRowView`、`CompactDeadlineListView` |
| Environment | `WeekTimelinePage` 本身没有显式 `@Environment`；其子视图也没有影响 header 行为的环境依赖 |
| AppStorage | Page header 没有 `@AppStorage`；`HighImportanceMemoChipView` 也没有 |
| 共享 metric | 当前通过 `viewportState.updateMetrics` 间接上报；新结构应通过 plain metric/metric callback 让 host 重新计算三 slot 的 max |

### 24 小时 body band

| 类别 | 当前依赖 |
| --- | --- |
| 输入数据 | `WeekTimelineBufferWeek.days` 的 `items`；每项含 scheduled/actual、时间、category、linked metadata、selection，见 `WeekTimelineItem` `Shared/Models/WeekTimelineSnapshot.swift:17-31` |
| 状态 | `dragSelection: TimelineDragSelection?`，`Views/WeekTimelineView.swift:1276` |
| 回调 | `onCreateEntry`、`onSelectItem`，声明于 `1262-1264`；编辑通过 `onSelectItem` 进入父层 detail/editor 流程 |
| 时间 | `TimelineView(.periodic(from: .now, by: 60))` `1383`；`currentTime` 传给 `dayColumn` 和 `nowIndicator` |
| Layout constants | `hourHeight = 56`、`totalHeight = 1344`、block padding/spacing，`1284-1301` |
| AppStorage | `sessionSurfaceStyleRawValue`、`backgroundChoiceRawValue`、`categoryThemeRawValue`，`1277-1282`；实际在 `WeekColumnTimelineBlock` `2451-2637` 使用 |
| Environment | Page body 没有显式 `@Environment`；如果沿用 `TimelineDragSelectionPreview`，其行为只依赖显式 `calendar` 和 hourHeight，定义在 `DayTimelineView.swift:2157-2191` |
| 当前滚动依赖 | `viewportState`、`WeekVerticalScrollBridge`、`ScrollViewProxy` anchors；这些必须移除/改成 host contract，不属于单周 body 的持久状态 |

### Footer band

| 类别 | 当前依赖 |
| --- | --- |
| 输入数据 | `WeekTimelineDay.tinyTasks`；通过 `TinyTaskPresentation.dailyVisibleTasks` 过滤 |
| 状态 | `collapsedTinyDays`、`expandedTinyDays`、`pendingHideTinyIDs`、`pendingHideTokens`，`Views/WeekTimelineView.swift:1272-1275` |
| 回调 | `onAddTinyTask`、`onToggleTinyTask`、`onEditTinyTask`、`onDeleteTinyTask`，`1267-1270` |
| 外部 delay | `TinyTaskPresentation.completedHideDelay` `Views/TasksView.swift:451-453` |
| 直接调用的视图 | `WeekTinyMiniFooterView` 和 `WeekTinyMiniTaskRowView`，同文件 `2260-2422` |
| Environment | footer row 本身没有显式 `@Environment`；编辑 sheet 的 `@Environment(\.dismiss)` 属于父层 sheet 内容 `Views/TasksView.swift:919` |
| AppStorage | footer 没有 `@AppStorage` |
| 共享 metric | `tinyFooterRowHeight` 受任务完成、折叠和展开即时改变；必须触发共同 host 重新计算 shared footer height |

### 非 band 的父层依赖

- `store` 是 `@ObservedObject`，`Views/WeekTimelineView.swift:332`；所有 store 写操作和 store invalidation 留在父层。
- `anchorDate`、`viewMode` 是 bindings，`333-334`；周导航和 List/Timeline 切换留在父层。
- `personalTaskItems` 是 `@Query`，`354-355`，用于上游 `linkedDisplayMetadata`，不要把 SwiftData query 放进单周 band。
- 生成 day snapshot 的 `makeWeeks` / `makeWeekTimelineDay` 在 `694-832`，属于共同数据层，不应由三个 band 各自查询 store。

## 6. 状态应留在共同父容器还是单周 band

### 必须留在共同父容器 / host

1. `CalendarStore`、`anchorDate`、`viewMode`、`displayMode` 和所有外层 navigation callback：`Views/WeekTimelineView.swift:331-380`。
2. 三个 logical week slot、slot 到 `WeekTimelineBufferWeek` 的映射、logical position、content version 和 directional loading。当前旧状态是 `virtualBaseWeekStart`、`virtualDominantLogicalIndex`、`virtualVisibleLogicalIndices`、`virtualWeekStore`、`virtualContentVersion`、`virtualNavigationRequest`、`virtualIsInteracting`，`335-343`；新实现应由 circular working set/native host 替换。
3. 唯一的垂直 scroll view、body offset、header/footer shared max height、固定 hour gutter 的 offset。当前这些被 `WeekTimelineViewportState` 和 `WeekTimelineFixedGutter` 分散持有，`40-104`、`279-328`；新设计明确要求一个 vertical source，见设计文档 `docs/superpowers/specs/2026-08-31-three-week-circular-carousel-design.md:48-52`。
4. selected detail、pending edit、selected/pending deadline、deadline editor，以及 new/edit/duplicate tiny-task sheet 状态：`Views/WeekTimelineView.swift:344-353` 和 sheet modifier `389-497`。这些 action 跨 band，不能各自维护一套 sheet state。
5. `personalTaskItems` query、snapshot 构建和 store change invalidation：`Views/WeekTimelineView.swift:354-355`、`694-832`、`621-628`。
6. appearance 读取最好集中为一份 plain value，再传给所有 body slot；即使保留 band 内 `@AppStorage`，也不能让不同 slot 在更新时读取不一致的 raw value。

### 可以留在单周 band，但必须以 logical week identity 保持

- Header：`collapsedDueDays`。
- Footer：`collapsedTinyDays`、`expandedTinyDays`、`pendingHideTinyIDs`、`pendingHideTokens`。
- Body：`dragSelection`，且只在对应 body slot 当前接受 macOS drag 时有效。
- 所有上述 state 的 key 现在是 `Date` 或 `UUID`；native host 做 physical slot rotation 时，root 必须以 `logicalIndex` 稳定 identity，否则 previous/center/next 轮换会把一个星期的折叠或 pending-hide 状态带到另一个星期。
- `WeekTimelineDay`、`WeekTimelineItem` 等 snapshot 值可传给 band；但当前 `PersistedTinyTaskItem` 是持久化引用对象，store 更新后可能改变 band 正在使用的数组元素，若要求真正 immutable snapshot 需要先调整模型边界。

## 7. 当前所有 Week 路径中的纵向滚动、offset 监听和 dominant 依赖

以下只列 Week Timeline 路径；其他 Day/Month/Tasks 页面自己的纵向滚动不属于本次 band 拆分范围。

### 会创建纵向 `ScrollView` 的位置

1. List mode：`Views/WeekTimelineView.swift:672-681` 的 `ScrollView { ... }`。它包住 `LazyVStack` 的七个 day card；拆 timeline bands 时不要删除或把它错误地改成新 body host。
2. Timeline mode：`Views/WeekTimelineView.swift:1391-1403` 的 `ScrollView(.vertical)`。这是每一个 `WeekTimelinePage` 当前的纵向滚动容器，内部是 `timelineBody`，背景挂 `WeekVerticalScrollBridge`。
3. 新设计要求禁止 band 创建上述第二类容器；Task 4 明确写在 `docs/superpowers/plans/2026-08-31-three-week-circular-carousel.md:355-358`，并要求 body 固定高度于 `372-374`。

`CompactDeadlineListView` 没有创建纵向 `ScrollView`，只有普通 VStack/LazyVGrid，定义见 `Views/CompactDeadlineListView.swift:125-189`。Week footer 也没有 scroll view。tiny-task edit sheet 中的 reminder options 是横向 `ScrollView`，`Views/TasksView.swift:1436-1463`，不属于 Week body vertical source。

### 监听或写入纵向 offset 的位置

- `WeekTimelineGutterState.verticalOffsetY`、pending throttle 和 30 fps 更新：`Views/WeekTimelineView.swift:18-37`。
- `WeekTimelineViewportState.currentVerticalOffsetY`、gutter schedule、sink 注册和广播：`Views/WeekTimelineView.swift:40-104`。关键过滤为 `updateVerticalOffset` 的 `guard sourceLogicalIndex == dominantLogicalIndex`，`70-75`；这正是新架构必须消除的 dominant-source 规则。
- iOS `WeekVerticalScrollBridge`：`Views/WeekTimelineView.swift:109-188`。它向上找祖先 `UIScrollView` `152-174`，监听 `contentOffset` KVO `160-168`，再调用 `updateVerticalOffset`；写回 offset 在 `177-186`。
- macOS `WeekVerticalScrollBridge`：`Views/WeekTimelineView.swift:192-276`。它向上找可滚动 `NSScrollView` `234-260`，监听 `NSView.boundsDidChangeNotification` `242-255`，写回 document offset 在 `263-270`。
- 固定 hour gutter 直接以 `gutterState.verticalOffsetY` 对小时 label 做 y offset：`Views/WeekTimelineView.swift:300-318`；其 header/footer 高度也依赖 `viewportState` `292-326`。

### 依赖 dominant week 的位置

- 父层 state `virtualDominantLogicalIndex`：`Views/WeekTimelineView.swift:337`。
- `VirtualWeekScrollerCallbacks.onDominantLogicalIndexChanged` 的回调：`Views/WeekTimelineView.swift:575-582`。它更新 anchorDate、viewportState dominant index。
- visible logical indices 回调和交互结束刷新：`Views/WeekTimelineView.swift:583-599`；初始 navigation request 使用 dominant index：`609-619`。
- scroller contract 暴露 dominant callback：`Views/VirtualWeekScroller.swift:13-23`。
- iOS collection scroller 的 `reportSemantics` 以 rounded horizontal index 计算 dominant，并调用 callback：`Views/VirtualWeekScroller+iOS.swift:243-267`，其 collection 为固定 `VirtualWeekIndexPolicy.itemCount`：`112-117`。
- macOS collection scroller 同样在 `reportSemantics` 以 rounded horizontal offset 计算 dominant：`Views/VirtualWeekScroller+macOS.swift:372-394`，item count 为 `181-182`。
- `WeekTimelineViewportState.updateVerticalOffset` 只接受 dominant source 的纵向输入：`Views/WeekTimelineView.swift:70-75`，因此两个可见页中从非 dominant 页开始的滚动会被丢弃，然后不会更新 gutter 或其他页。

旧横向 scroller 还会对内容版本执行整个 collection reload：iOS `Views/VirtualWeekScroller+iOS.swift:214-218`，macOS `Views/VirtualWeekScroller+macOS.swift:253-257`。这不是 band 本身，但说明 `virtualTimelineContent` `Views/WeekTimelineView.swift:567-630` 不能只换 pageProvider；host 和 loading/identity 一起替换才符合设计。

## 8. 拆分时最容易造成行为回归的五个风险

1. **垂直手势和 gutter 对不齐。** 当前每页有自己的 vertical `ScrollView`，bridge 通过 dominant index 过滤输入并广播；若仅把 bridge 删除而未由 host 提供一个真正共享的 vertical source，两个可见星期会出现不同 offset，gutter 也会停在旧位置。依据：`Views/WeekTimelineView.swift:70-95`、`1391-1403`、`300-318`。
2. **动态 header/footer 高度导致 body 跳动或三 slot 高度不一致。** header 高度取 high-importance/all-day/deadline 最大 row，footer 高度受 tiny-task 折叠/完成延迟影响；当前由 `viewportState` 在 `reportIntrinsicMetrics` 后取 visible max，`Views/WeekTimelineView.swift:1315-1371`、`1501-1507`。新 host 需要在任何 slot 状态变化后更新 shared max，并保持 body 固定 1344 pt。
3. **physical slot rotation 泄漏单周 state。** Page 的 `@State` 是 `collapsedDueDays`、tiny footer sets、pending-hide token 和 drag selection，`Views/WeekTimelineView.swift:1271-1276`。如果 root 只按 previous/center/next 物理位置复用，轮换后会把 A 周折叠/延迟隐藏状态显示到 B 周；必须以 logicalIndex 或稳定 week start 作为 identity，并在不再 live 时清理 pending work。
4. **时间坐标被错误换算。** Week Page 本地 hourHeight 是 56，固定总高为 1344，`Views/WeekTimelineView.swift:1284`、`1303-1305`；共享 `TimelineLayout` 的 hourHeight 却是 72，`Shared/Utils/TimelineLayout.swift:62-66`。空白点击、drag selection、block y/height、current-time indicator 任何一个改用 72 都会产生系统性的点击和视觉错位。
5. **交互/外观/编辑流被重复或断开。** block 同时有透明 hit target 和 block 自己的 tap，`Views/WeekTimelineView.swift:1608-1624`；Week 使用本地 `WeekColumnTimelineBlock` 而非通用 `TimelineBlockView`，`2451-2637`；detail/deadline/tiny-task 的 sheets 在父层，`331-497`。提取时若复制 tap、替换 block、把 sheet state 放到单 slot，容易产生双开、样式变化、编辑后无法回到正确详情或 duplicate 流程丢失。

## 9. 建议的 `WeekTimelinePageBands.make(...)` 参数和返回结构

### 建议的 plain-value 输入

当前计划只写出了接口形状：`docs/superpowers/plans/2026-08-31-three-week-circular-carousel.md:348-358`。为使它能够支撑当前实现，建议明确以下类型：

```swift
struct WeekTimelineViewportMetrics: Equatable {
    var dayColumnWidth: CGFloat
    var hourHeight: CGFloat = 56
}

struct WeekTimelineAppearanceValues: Equatable {
    var sessionSurfaceStyleRawValue: String
    var backgroundChoiceRawValue: String
    var categoryThemeRawValue: String
}

struct WeekTimelinePageBandCallbacks {
    var onCreateEntry: (TimelineAddRequest) -> Void
    var onSelectItem: (SelectedTimelineItem) -> Void
    var onSelectDate: (Date) -> Void
    var onToggleDeadlineCompletion: (DeadlineItem) -> Void
    var onSelectDeadline: (DeadlineItem) -> Void
    var onAddTinyTask: (Date) -> Void
    var onToggleTinyTask: (PersistedTinyTaskItem) -> Void
    var onEditTinyTask: (PersistedTinyTaskItem) -> Void
    var onDeleteTinyTask: (PersistedTinyTaskItem) -> Void
    var onMetricsChanged: (WeekTimelineBandMetrics) -> Void
}
```

其中 `onMetricsChanged` 是为当前代码的动态折叠/完成延迟补足的建议 callback；如果 host 采用固定的预留 header/footer 高度，也可以去掉它，但那会改变当前 content-height 行为。垂直 offset、dominant week、横向 position 和 snap callbacks 不放入这个 band callback；它们属于计划 Task 3 的 `CircularWeekTimelineCallbacks`，接口定义在 `docs/superpowers/plans/2026-08-31-three-week-circular-carousel.md:275-323`。

### 建议的 make 签名

```swift
static func make(
    snapshot: WeekTimelineBufferWeek,
    logicalIndex: Int,
    calendar: Calendar,
    viewportMetrics: WeekTimelineViewportMetrics,
    appearance: WeekTimelineAppearanceValues,
    callbacks: WeekTimelinePageBandCallbacks
) -> CircularWeekPageBands
```

`snapshot` 在当前代码中应先用 `WeekTimelineBufferWeek`；如果后续真的新增 `WeekTimelineSnapshot` value type，再替换参数类型。`calendar` 必须是已由 `MondayFirstWeekPolicy.calendar(from:)` 规范化的 calendar，父层构造位置为 `Views/WeekTimelineView.swift:363-380`。

### 返回结构

返回值应严格符合 Task 3 的 `CircularWeekPageBands` 形状：

```swift
struct CircularWeekPageBands: Identifiable {
    let logicalIndex: Int
    let header: AnyView
    let body: AnyView
    let footer: AnyView
    let headerHeight: CGFloat
    let bodyHeight: CGFloat       // 24 * 56 = 1344
    let footerHeight: CGFloat

    var id: Int { logicalIndex }
}
```

建议 `make` 内部只组装三个稳定 root：`headerBand(snapshot:...)`、`bodyBand(snapshot:...)`、`footerBand(snapshot:...)`。三个 root 都不能创建纵向 `ScrollView`；body 只返回 1344 pt 的内容，native host 在外部把三个 body root 放进同一个 vertical scroll content。`headerHeight`、`footerHeight` 应是当前 single-week band metric，但 host 以 live logical slots 的 max 作为 shared container height，并在 `onMetricsChanged` 后刷新。

`AnyView` 的 root identity 不能只靠 factory 每次重算的 closure；host 或 wrapper 需要以 `logicalIndex` 给每个 slot 稳定 `.id`。否则 SwiftUI 会重置上述 band 的 `@State`，违背 pending-hide 和折叠行为。

## 10. 可原样移动的函数与必须重写的函数

“可原样移动”表示逻辑和渲染可以复制到对应 band，只需把依赖改为该 band 的 stored properties/callback；不表示可以不处理 access level 或 identity。

### 可原样移动或近似原样移动

#### Header

- `stickyDayHeader` `Views/WeekTimelineView.swift:1899-1956`。
- `highImportanceHeaderRows` `1958-1991`。
- `highImportanceDisplayRowCount` `2018-2025`。
- `allDayHeaderRows` `1993-2016`。
- `deadlinePresentation` `2082-2087`。
- `deadlineDisplayRowCount` `2089-2091`。
- `isDueItemsCollapsed`、`toggleDueItems`、`normalizedDayKey` `2093-2108`，前提是 state 存在于新的 header band。
- `HighImportanceMemoChipView`、`AllDayScheduledEventRowView`、`CompactDeadlineListView` 保持现有类型，不需要为了 band 拆分而改动：`Views/TasksView.swift:286-335`、`Views/TimelineBlockView.swift:182-214`、`Views/CompactDeadlineListView.swift:3-307`。

#### Body

- `dayColumn` `Views/WeekTimelineView.swift:1584-1655`，在保证只存在一层 tap hit target 的前提下移动。
- `nowIndicator` `1657-1690`。
- `hourGuideLines` `2110-2119`。
- `positionedItems` `2121-2146`、`layoutVisibleItems` `2148-2180`、`layoutCluster` `2182-2208`。
- `blockWidth`、`blockXOffset` `2210-2229`、`weekTimelineVisualHeight` `2231-2241`、`yPosition` `2243-2257`。
- `blankTimelineTapLayer` `1793-1811`、`handleBlankTimelineTap` `1813-1846`、`dragSelectionPreview` `1848-1860`、macOS `timelineDragGesture` `1862-1897`；这些需要接收新的 callbacks，但内部时间/坐标逻辑可保留。
- `WeekColumnVisibleItem`、`WeekColumnPositionedItem` `Views/WeekTimelineView.swift:2424-2444`，以及 `WeekColumnTimelineBlock` `2451-2637`，可随 body band 搬移；不要替换为通用 `TimelineBlockView`，除非另有视觉回归验证。

#### Footer

- `visibleTinyTasks` `Views/WeekTimelineView.swift:1509-1517`。
- `tinyFooterHeight` `1519-1528`。
- `isTinyFooterCollapsed`、`isTinyFooterExpanded`、两个 toggle `1530-1554`。
- `toggleTinyTask`、`schedulePendingHide`、`clearPendingHide` `1556-1582`。
- `WeekTinyMiniFooterView`、`WeekTinyMiniTaskRowView` `Views/WeekTimelineView.swift:2260-2422`。

### 必须重写或移除后由新 host 替代

- `WeekTimelinePage` 的声明和 stored properties `Views/WeekTimelineView.swift:1257-1282`：改为三个 band view 加 `WeekTimelinePageBands.make`，不再把 `viewportState`、per-page scroll bridge 注入 band。
- `body` `1373-1416`：移除每页 vertical `ScrollView`、`viewportHeight` 计算和 `WeekVerticalScrollBridge`。保留 `TimelineView` 需要重新确定稳定 root；body height 固定 1344。
- `stickyWeekHeader` `1418-1433`、`timelineBody` `1435-1455`、`tinyFooterRow` `1457-1499`：当前是多 week + per-page container wrapper，必须改成单 `snapshot` 的三 band root；不要把 shared header/footer max height复制到三个独立滚动容器。
- `reportIntrinsicMetrics` `1501-1507`：由直接写 `viewportState` 改成返回/上报 `WeekTimelineBandMetrics`，供共同 host 计算 shared max。
- `scrollAnchorMarkers` `1692-1706`、`WeekTimelineScrollTarget` `Views/WeekTimelineView.swift:2446-2449`：若 native host 仍需要按 day/hour 定位，改为 host 可识别的 scroll request/anchor；不能继续依赖 SwiftUI `ScrollViewProxy`。
- `scrollToCurrentTime` `1708-1726`、`scrollToDefaultPosition` `1728-1734`、`scrollToTimelineMinute` `1776-1791`：当前在文件内没有调用点，属于遗留的 `ScrollViewProxy` 路径；应明确删除或改为 native host 的 `scrollToHour` API，不能静默复制成无效 helper。
- `WeekTimelineViewportState` `Views/WeekTimelineView.swift:40-104`、iOS/macOS `WeekVerticalScrollBridge` `109-276`、`WeekTimelineFixedGutter` `279-328`：整个 dominant-based multi-scroll synchronization 要由单 vertical host + shared gutter offset 重写。
- `virtualTimelineContent` `Views/WeekTimelineView.swift:567-630`、`virtualWeekPage` `632-654`：不能只换 `pageProvider`。它们仍绑定 20,001 collection、dominant callback、visible-page prefetch 和 `reloadData` 语义；要与 circular host、working set、三 slot identity 一起改。
- `refreshVirtualWeekStore`、`scheduleVirtualWeekStoreRefresh`、`virtualWeekStart`、`virtualLogicalIndex` `Views/WeekTimelineView.swift:728-783`：属于旧窗口/虚拟 collection 数据路径，不是 band 内容；按 Task 5 的 working-set 设计整体替换。
- `virtualWeekLoadingPage` `656-670`：Task 5 要求邻居缺失时显示空 grid 而非 full-screen loading；不应作为 band header/body/footer 的 fallback 原样保留。

## 11. 与当前代码的兼容性判断

没有发现 header、24 小时 body、footer 的现有视觉内容或业务 action 与“三个无纵向 ScrollView 的 band”存在不可实现的硬冲突；这些内容可以通过 single-week snapshot 加 callback 保留。

发现的是需要在实施前补齐的契约缺口，而不是可以忽略的命名差异：

1. 计划中的 `WeekTimelineSnapshot` 当前不存在；现有 `WeekTimelineBufferWeek` 不是严格不可变值，尤其 `tinyTasks` 是 `PersistedTinyTaskItem` reference type：`Shared/Models/WeekTimelineSnapshot.swift:33-49`。
2. `WeekTimelinePageBands.make` 所需的 `viewportMetrics`、appearance value、band callback 和动态 metric 更新在现有代码中没有类型定义；Task 4 只给出了方法形状：`docs/superpowers/plans/2026-08-31-three-week-circular-carousel.md:348-378`。
3. 当前 `Now` 通过 `virtualViewportState.navigateToHour` 改写所有旧 page scroll offset，`Views/WeekTimelineView.swift:531-547`、`WeekTimelineView.swift:78-83`；新 host 必须提供等价的单 scroll view 定位 API，否则 Now 行为会丢失。
4. current page 的 metric 依赖 `onAppear`/`onChange` 副作用，`Views/WeekTimelineView.swift:1412-1415`；如果 `CircularWeekPageBands` 只在 factory 返回一次高度而没有 metric update 通道，footer/header 折叠和 tiny-task 完成后的布局会失效。
5. Week 局部时间轴使用 56 pt/hour，但通用 `TimelineLayout` 是 72 pt/hour：`Views/WeekTimelineView.swift:1284`、`Shared/Utils/TimelineLayout.swift:62-66`。这要求 band API 显式携带 Week 的 56，而不是复用通用常量。

因此判断为：设计方向与现有内容兼容，但 Task 4 不能作为单纯的文件搬移执行；必须先明确 snapshot 类型、metric 更新方式、Now/scroll target host API 以及 logicalIndex-stable state identity。
