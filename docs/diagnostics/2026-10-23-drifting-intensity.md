# Drifting 程度滑条与 Calendar 控件配色

## 已实现

- 原 Actual 详情、Edit Actual、Plan → Log Actual 卡片中的 Drifting 改为独立一行滑条；没有在日历主页面新增滑条。
- 0% 关闭，向右增加程度；棋盘格从约 3pt 增大至 17pt。旧记录未修改程度时保持原有 7pt。
- 保留 Whole / Part、多段范围、保存取消，以及移动和调整时长的范围保护。
- App Capture 合并时保留各段的程度；重叠部分取较强程度，不将强程度扩散至其他时间。
- 合并记录从 Part 切到 Whole 时使用当前显示的程度；新增范围同样继承显示程度，原有各段不被覆盖。
- Calendar 按钮与 Actual 选择标记使用现有背景/counterpart；普通系统外观保持原生行为。共享 Memo/DDL 编辑器只有从 Calendar 进入时才采用该配色，Actual 三个卡片则按确认的设计独立适配。
- 分类色、Nowline 和删除操作的语义没有更改；没有重建数据库或批量修改现有记录。

## 验证记录

- 修改前完整测试：73 通过，0 失败。
- 首次实现后完整测试：75 通过，0 失败。
- 独立复核发现四项重要边界，均已补复现测试：混合程度切换/新增范围、调整时长时改变程度、Tasks 共享编辑器的配色越界、Actual 选择框仍固定蓝色。
- 修正后七项原生测试通过：DriftingHeaderLayoutTests、DriftingEditorResizeTests、DriftingIntensityInputTests、DriftingMixedCoverageTests、DriftingSurfaceTests、CalendarControlPaletteTests、CalendarControlScopeTests。
- Actual 详情的 Save/Cancel 通过真实控件输入与点击验证，Save 后用新 ModelContext 读取核实；三个原有入口均已装载验证，拖动不提前提交。
- 深浅背景/系统卡片配色及 Actual 选择框经过像素验证；显示器 ICC 配置差异用同张截图中独立指定的参考色块处理。
- 复核修正后完整测试：75 通过，0 失败；macOS 与 iOS Simulator 最终编译均通过。
- 额外全天事件测试传入进程级参数：`-dayTimeline.appBackground system -dayTimeline.temporalBackground seaBlueBeige`。原测试只等待固定时间，实际测得原生滚动位置从指定 500 变为 509/556，导致截图比较不稳定。仅在测试夹具中关闭动画并等待实际位置连续稳定在 500 后，全天标签/时网格/点击/Memo/DDL 共存检查通过；未修改生产日历布局或滚动逻辑。
- 原生测试仍有工程已有的 Neucha 字重警告，编译仍有既有 AppIntents 元数据提示；不声称无警告。

临时日志和修改前快照：`/tmp/daytimeline-drifting.VkvqiD/`。最终日志使用 `verified-*.log`、`mac-verified.log`、`ios-verified.log`、`post-review-suite.log`；早期带 `red` 或 `final` 的失败日志不是最终结论。

## 执行取舍与代价

1. 在用户批准的原目录修改，保留既有未提交内容，不提交或推送。代价：没有额外 Git 隔离；用修改前快照比对本次改动。
2. 程度和配色断言放入两个独立的普通测试文件，保留原来的旧数据测试。代价：多两个小测试入口。
3. 主题主按钮显式使用配对的底色/字色，避免原生白字配浅底。代价：主题主按钮采用 7pt 圆角的自绘表面；无自定义背景时仍用原生样式。
4. 新增范围运算提取为 `addingRange(duration:)`，用实际模型操作验证程度与时间边界。代价：离屏测试中 Add 按钮的模拟点击不可靠，其转发动作由源码复核，未声称成功模拟点击该按钮；覆盖范围切换及详情保存取消仍为真实装载的交互测试。
5. 真实设备、iCloud 传递及真实 app 重启不在隔离验证内。代价：实体设备布局和同步交付仍需实机确认。
6. 复核排除实施前已存在的无关改动，只比较快照后的本次变化。代价：没有评价其他任务留下的代码。
7. 修正额外截图测试的等待方式，以连续稳定位置而不是固定延时为准。代价：测试不验证日历首次滚动动画本身；实际 app 的动画行为未变。

## 暂缓的小项

- 尚未逐像素断言滑条、Coverage 选择和删除红色；已断言主题主按钮的底/字色和 Actual 选中边框。
- 340pt 窄布局验证的是共享编辑控件，尚未单独逐像素验证整个窄卡片的操作栏；保存取消输入在 600pt 卡片上验证。

本次没有重启正在运行的真实 app，也没有给实体手机安装新构建。
