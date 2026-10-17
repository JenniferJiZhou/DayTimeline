# Mac Session 创建交互验证 — 2026-10-17

## 本次范围

- Mac Day、Week、Compare 空白日历拖动创建：靠近上下边缘持续滚动，起点保持不变，终点随滚动延伸。
- 松开鼠标只完成一次；取消、切走窗口、移除视图时停止滚动。切换日期或视图清理旧选区。
- 新建 Plan / Actual 的空标题使用分类名作为灰色提示及保存名称；聚焦后提示消失，不向输入内容插入分类名。
- 已输入或已由链接任务填入的标题优先保留。没有改已有 Session、DDL、Memo 的编辑流程，也没有更改手机交互。

## 已通过

- Mac Debug 编译、iOS Simulator 编译、`git diff --check`。
- `TimelineCreationAutoscrollTests`：上下边缘速度、中心区域不滚动、范围约束、延迟帧限速；先 RED 后 GREEN。
- `SessionCreationTitlePolicyTests`：20 项空白标题、分类变更、焦点/失焦、手写及链接标题保留检查；先 RED 后 GREEN。
- `Tests/Native/MacTimelineCreationSurfaceTests.swift`：真实 NSScrollView、固定起点、上下滚动、当天边界、松开和取消、窗口切换、实际计时脉冲及停止、SwiftUI contentMargins 向原生滚动区域的传递。
- 原生计时脉冲测试暴露全局鼠标按钮轮询与 mouseUp 的冲突，移除轮询后通过：mouseUp 独立负责完成创建。
- 隔离窗口使用内存数据库，实测 Day 拖动创建 10:00–16:00，Compare 反向拖动 17:00–20:00，Week 拖动创建 10:00–17:30。
- 实测选完分类返回后显示灰色 Connect，单击标题后提示消失且字段仍为空；留空保存后读回分类名称。
- 实测输入 `Session title check` 后换为 Care 分类，标题仍保留，保存后读回同名 Session。
- 实测发现分类弹窗自动恢复标题焦点，已通过仅 Mac 新建流程的弹窗关闭回调清除焦点，再次检查通过。

没有进行量化帧率/CPU 性能测量，也没有进行 iPhone 真机 UI 验证。持续停留边缘的滚动由原生实际计时测试验证；界面自动化的拖动检查为有限长度手势。

## 全量检查限制

`Scripts/run-tests.sh` 本次结果为 **45 passed, 7 compile failed**，并非全绿。

- `AppearanceLabRenderingTests`：独立脚本没有链接 DayTimeline app module，报 `no such module 'DayTimeline'`。
- `CalendarStoreObservationTests`、`CalendarStoreSessionQueryTests`、`MatrixPersistenceTests`、`MatrixStoreTests`、`PlanActualAssociationTests`、`PlanArchiveTests`：当前执行沙箱阻止 SwiftData 宏插件，报 `sandbox_apply: Operation not permitted` / 宏实现加载失败。

这些与前次检查相同；本次没有绕过限制或扩大修改范围去修测试基础设施。
本地日志：`/tmp/daytimeline-creation-9cb4d7/`（`mac-final.log`、`ios-final.log`、`native-final.log`、`suite-final.log`）。

所有界面写入都只发生在临时内存日历；未修改或重启用户正在使用的正式 App 和数据。
