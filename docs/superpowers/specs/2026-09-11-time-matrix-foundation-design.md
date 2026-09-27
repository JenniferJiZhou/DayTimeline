# Time Matrix Foundation Design

## 产品目标

Time Matrix 是现有 DO 与日历规划的补充，不是另一个 Deadline 页面。它用于承载没有严格截止时间、但适合在某个阶段推进的事项，例如课前预习、课后复习、运动、旅行准备或个人项目。

真正具有外部截止日期的事情继续使用现有 DDL。Matrix 中的普通内容可以顺延、进入 Catch Up 或被跳过，但不会因为错过原计划时间而显示为 Overdue。这样既保留推进感，也避免大量软性任务变成逾期压力。

第一阶段交付可独立使用的 Matrix 基础功能。Session 关联规则和 AI 导入在基础版本稳定后再设计和接入。

## 第一阶段范围

第一阶段包括：

- Tasks 页面内的 `DO / Matrix` 切换。
- 一张可使用的 Matrix。
- 初始化窗口与 Matrix 内部的结构编辑入口。
- 自定义行、Period 和 Life Category 绑定。
- 直接在格子中创建普通内容。
- 现有 DDL 的同步投影。
- 自动 Catch Up、主动顺延、完成、反悔、跳过和 Needs Placement。
- iCloud 同步、增量渲染及大矩阵下的性能保护。

第一阶段不包括：

- Session 的 Before/After 自动生成规则。
- Course Plan 或 AI 导入。
- 多 Matrix 管理界面。
- 未排期抽屉。
- Priority、复杂任务类型或普通内容的硬 Deadline。
- “显示已完成内容”的用户设置。

## 命名

普通柔性内容在代码和设计文档中称为 `Matrix Item`。这是内部术语，不在每张卡片或创建按钮上重复显示。用户界面只展示具体标题，并使用 `Add`、完成、顺延等自然操作。

Matrix 中有两类内容：

- `Matrix Item`：属于某个 Matrix 行和 Period，可以 Catch Up 或迁移。
- `Hard Deadline`：现有 DDL 的同步投影，保留真实日期且不能迁移。

## 页面入口

Tasks 页面顶部增加 `DO / Matrix` 两段式切换：

- `DO` 保持现有页面和行为不变。
- `Matrix` 替换下方整个内容区域，不与 DO 内容混排。
- 本机记住上次停留的视图，下次进入 Tasks 时直接恢复。
- 该界面偏好不通过 iCloud 同步。
- 切换只改变可见视图，不重新加载整套数据。

第一版只显示一张 Matrix。数据实体从一开始带有稳定的 Matrix ID，以便以后增加多 Matrix 而不迁移既有数据。

## 初始化与整体编辑

首次进入 Matrix 时显示一次初始化窗口，要求用户完成：

1. 输入 Matrix 名称。
2. 选择开始与结束日期。
3. 选择 Period 生成方式。
4. 添加行并为每行绑定一个 Life Category。
5. 预览并创建 Matrix。

Period 支持三种生成方式：

- 默认每周一个 Period。
- 每 N 天一个固定 Period。
- 完全自定义每个 Period 的日期范围。

每个 Period 可以使用自定义标题，例如 `W6`、`Recess Week` 或 `Midterm Week`。Period 之间不允许重叠，可以存在日期空档；任意日期最多属于一个 Period。

初始化只是首次创建流程。Matrix 页面顶部保留 `Edit` 按钮，打开与初始化窗口相同结构的完整编辑界面。它属于 Matrix 页面本身，不进入 App 的全局 Settings。用户可以调整 Matrix 名称、整体日期范围、Period、行及其顺序。

## 行与分类规则

每一行具有：

- 稳定的 Row ID。
- 用户自由填写的显示名称。
- 一个稳定的 Life Category ID。
- 在 Matrix 中的排序位置。

同一张 Matrix 内，一个 Life Category 只能绑定一行。该约束在初始化和后续编辑时立即校验，避免 DDL 自动路由产生歧义。

显示使用用户填写的行名；数据路由使用 Life Category ID。点击格子创建内容时，自动继承该行的 Life Category。

删除一行不会连带删除数据：

- 该行的 Matrix Item 进入 Needs Placement。
- 相关 DDL 暂时不在 Matrix 主表显示，但原始 DDL 完整保留。
- 重新创建或绑定合适的行后，DDL 按规则重新出现。

## 主界面布局

- 横轴是 Period，可横向连续滚动。
- 纵轴是 Matrix 行，可纵向滚动。
- 左侧行标题在横向滚动时固定。
- 顶部 Period 标题在纵向滚动时固定。
- 当前 Period 轻微高亮，并提供回到当前 Period 的快捷操作。
- 行可以重新排序。

每个格子默认最多直接显示四条内容。超过时显示 `+N more`；点击后临时展开整行，再次收起时恢复紧凑高度。默认展示顺序为：

1. Hard Deadline。
2. Catch Up 项目。
3. 普通 Planned 项目。

该顺序决定有限展示位的优先级。完成中的十秒临时状态保留原位置，不引起重排。

## 创建与编辑交互

- 鼠标移入格子时，右上角浮现一个始终位于内容上层的小 `+` 按钮。
- 点击 `+` 创建内容并自动继承当前行与 Period。
- 右键格子提供 Add 等辅助操作，但不是唯一入口。
- 单击 Matrix Item 打开其原有详情卡片。
- 单击 Hard Deadline 打开原始 DDL 卡片。
- 双击行标题快速编辑行名或绑定分类。
- 双击 Period 标题快速编辑标题或日期范围。
- 双击卡片和双击空白格子不承担特殊操作，避免与单击详情及新增入口冲突。
- 顶部 `Edit` 打开整张 Matrix 的结构编辑窗口。

触屏交互不属于第一阶段的独立设计范围，但入口必须可自然映射为显式加号和长按辅助菜单，不能依赖只有鼠标才存在的功能完成核心操作。

## Matrix Item 数据与状态

创建 Matrix Item 时，用户只需填写标题，备注可选。行、Life Category 和当前 Period 从格子自动继承。

Matrix Item 至少保存：

- 稳定 Item ID 与 Matrix ID。
- 标题和可选备注。
- Row ID 与 Life Category ID。
- 当前 Period ID。
- 原始 Period ID。
- 最近一次有效放置所对应的日期范围。
- 状态。
- 创建和更新时间。
- 来源字段；第一阶段只创建手动来源，结构允许以后增加 Session 来源。

状态包括：

- `planned`：当前 Period 中的正常内容。
- `catchUp`：原 Period 已结束但仍未完成。
- `completed`：已完成。
- `skipped`：用户明确放弃。
- `needsPlacement`：无法安全映射到行或 Period。

`completed` 与 `skipped` 默认不在 Matrix 主视图中显示，但记录不会被删除。第一阶段不提供显示已完成内容的设置；以后如有实际需求，可以增加可配置展示策略。

## 自动 Catch Up

Period 结束后，仍处于 Planned 的 Matrix Item 自动迁移到包含“今天”的当前 Period：

- 仍是同一条 Item，不创建副本。
- 标题和备注不变。
- 状态变为 Catch Up，并使用黄色提示。
- 保存原始 Period 和每次迁移历史。
- 如果下一 Period 结束时仍未完成，可继续迁移。

如果 App 没有在 Period 边界运行，在下次打开、恢复前台或同步刷新时执行补偿检查。检查必须具有幂等性：同一 Item 对同一边界只迁移一次。

如果当前日期没有落入任何 Period，Item 进入 Needs Placement，而不是被静默丢弃或强行放到最近 Period。

## 主动顺延

用户可以在 Matrix Item 上选择：

- 顺延到下一个 Period。
- 选择任意未来 Period。

主动顺延后，Item 在目标 Period 中恢复 Planned，不显示黄色 Catch Up。系统保留迁移记录，但主卡片不显示累计顺延次数，避免制造额外压力。

每次迁移由独立的迁移记录保存，包括 Item ID、来源 Period、目标 Period、时间和原因。原因区分自动 Catch Up、用户主动顺延和结构重映射。

## 完成、反悔与隐藏

Matrix Item 和 Hard Deadline 使用相同的十秒确认体验：

1. 用户点击勾选框。
2. 卡片立即变灰并增加删除线，但留在原位置。
3. 十秒内再次点击同一个勾选框，可取消完成并恢复原样。
4. 十秒结束后，卡片从 Matrix 主视图隐藏。

不显示额外 Undo 弹条。每条内容独立计算自己的十秒窗口。十秒期间不改变排序，也不让下方内容跳位。

完成状态立即持久化；十秒内再次点击会执行反向更新。因此如果 App 在等待期间关闭，下次打开时该内容按已完成处理并保持隐藏。

对 Hard Deadline 的勾选和反悔直接更新原始 DDL 的完成状态，不维护第二份状态。Skipped 属于已结束状态，直接隐藏但仍保存历史。

## DDL 投影

Matrix 直接读取现有 DDL：

- 根据 DDL 的 Life Category ID 匹配行。
- 根据截止日期匹配包含该日期的 Period。
- Matrix 只保存或计算对原始 DDL 的引用，不复制 DDL 数据。
- 点击卡片打开原始 DDL。
- 原始 DDL 的标题、日期、分类或完成状态变化后，Matrix 自动更新。
- DDL 不参与自动 Catch Up 或主动顺延。
- 未完成且已经过期的 DDL 继续使用现有 DDL 的 Overdue 语义。

DDL 找不到行或 Period 时进入 Needs Placement 提示区并显示原因。解决方式是修正 DDL 分类、绑定合适的行或调整 Period 范围；用户不能在 Matrix 中把真实 DDL 任意放到不包含截止日期的 Period。

## Period 修改后的重映射

Matrix 结构编辑在保存前校验 Period 不重叠，并以一次事务完成新结构和内容映射。

对手动 Matrix Item：

1. 如果其原放置范围与对应的新 Period 仍有日期重叠，保留在该 Period。
2. 如果原 Period 被删除、拆分或不再重叠，比较原放置范围与全部新 Period 的重叠天数。
3. 移到重叠天数最多的新 Period。
4. 并列时选择日期较早的 Period。
5. 与所有新 Period 均无重叠时进入 Needs Placement。

对 DDL：始终按真实截止日期重新匹配，不使用重叠天数迁移。

保存结构修改前，界面展示将被移动及进入 Needs Placement 的数量。取消保存时不产生任何部分更新。

## Needs Placement

Matrix 顶部显示轻量提示，例如 `Needs Placement · 3`。点击后列出无法安全放置的内容及原因。

- Matrix Item 可以由用户选择新的行与 Period。
- 因行缺失而未显示的 DDL，引导用户绑定正确分类。
- 因日期范围缺失而未显示的 DDL，引导用户扩展或新增 Period。
- 处理完成后项目立即回到主矩阵。

Needs Placement 是可恢复的数据状态，不是错误删除区。

## 数据结构与同步

建议将职责分成独立单元：

- Matrix 配置存储：Matrix、Period 和 Row。
- Matrix Item 存储：柔性内容及其状态。
- Migration 存储：迁移历史与幂等依据。
- DDL Projection：从现有 DDL 生成只含展示和路由信息的视图模型。
- Placement Engine：分类匹配、日期匹配、Period 重映射和 Needs Placement。
- Rollover Engine：Period 结束后的 Catch Up 补偿。
- Matrix View State：滚动位置、展开行与本机 `DO / Matrix` 选择。

Matrix、Period、Row、Matrix Item 和迁移历史加入现有同步数据体系，不创建第二个同名数据库或独立持久化容器。DayTimeline App 继续作为数据写入边界。

Matrix 配置和内容通过 iCloud 在 Mac 与手机间同步。本机视图选择、临时悬浮状态和滚动位置不需要同步。

同步规则：

- 使用稳定 ID 关联，不使用标题作为主键。
- 状态更新带有更新时间或版本信息。
- 自动迁移通过唯一的 Item、边界和目标组合去重。
- 已完成状态不能被较旧的 Planned 更新意外重新打开。
- 十秒内的用户反悔是一个明确的新状态更新，可以合法恢复。
- DDL 始终以原始 DDL 记录为唯一真相来源。

短暂离线时写入本地存储，恢复连接后同步。同步失败不遮住整页，用户继续看到本地数据，并在顶部获得非阻塞提示。

## 性能设计

- 只创建可见行和 Period 的视图，并在滚动方向预加载少量相邻内容。
- 横向滚动不重建整张 Matrix。
- 固定的行标题与 Period 标题使用独立层，仅同步滚动偏移。
- 每格默认最多绘制四条卡片。
- 展开操作只刷新对应行。
- 完成、反悔、顺延和编辑只更新受影响的格子。
- Placement 与 Rollover 在数据层批量执行，不放入每次视图刷新。
- 首先显示 Matrix 框架和本地缓存，再合并 iCloud 更新。
- 不使用遮住整页的同步加载画面。
- 大量内容的排序结果按格子缓存，仅在相关数据变化时失效。

## 错误处理

- 初始化和编辑阶段阻止保存重叠 Period 或重复分类绑定。
- 结构修改使用原子事务；任何校验或保存失败都不留下半套结构。
- 找不到位置的内容进入 Needs Placement。
- DDL 投影失败不修改原始 DDL。
- 同步错误显示非阻塞状态，并保留本地可用版本。
- 删除行、Period 或 Matrix 结构前展示受影响数量。
- 第一版只有一张 Matrix；删除整张 Matrix 属于单独的破坏性动作，不因普通结构编辑隐式发生。

## 验证

### 规则测试

- Period 生成、边界包含关系、空档和重叠拒绝。
- 同一 Life Category 只能绑定一行。
- DDL 按分类和日期映射，且不创建副本。
- Period 修改后的最大重叠映射、并列处理和 Needs Placement。
- 自动 Catch Up 的幂等性及跨多个 Period 的补偿。
- 主动顺延恢复 Planned 并保留历史。
- Completed、Skipped 和十秒反悔状态转换。
- 较旧同步状态不能覆盖较新的完成或迁移结果。

### 界面测试

- `DO / Matrix` 切换与本机选择恢复。
- 初始化、完整 Edit 和标题双击编辑。
- 悬浮加号在满格时仍可点击。
- 四条展示上限、`+N more` 和整行展开。
- 十秒期间原位变灰、删除线、再次勾选恢复以及到期隐藏。
- 固定行标题、固定 Period 标题及双向滚动对齐。
- Needs Placement 的进入和恢复。

### 集成与性能测试

- 修改原始 DDL 后 Matrix 投影同步更新。
- Matrix Item 在两台模拟存储间同步且不重复。
- 离线写入后恢复同步。
- 大量行、Period 和内容下的横纵滚动保持响应。
- 展开一行、勾选和顺延不触发整页重建。
- macOS 与 iOS 构建通过；第一阶段重点验收 macOS 完整交互。

## 后续阶段

基础版本经过实际使用并稳定后，再单独设计：

1. Calendar Session 关联动作，支持一天前、当天、N 天后、Period 结束前和自定义日期规则。
2. Session 来源项目的分类继承和 occurrence 级关联。
3. Course Plan 结构化规则。
4. AI 导入与保存前预览。
5. 多 Matrix 管理。
6. 已完成内容的可配置展示。
7. 未排期内容及移动端专属交互。

后续功能不得改变第一阶段的核心语义：普通 Matrix 内容可以迁移但不叫 Overdue，Hard Deadline 保持真实日期且只有一个数据源。
