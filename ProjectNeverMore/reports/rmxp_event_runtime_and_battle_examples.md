# RMXP 事件子集与战斗扩展验证

## RMXP 事件运行器

`scripts/events/rmxp_event_runner.gd` 接收 `data/rmxp_event_slice.json` 解析出的对象，并执行地图事件和递归可达公共事件。切片包含地图事件坐标、原始事件/页面/公共事件 ID、页面触发方式和出现条件，以及原始指令序号、参数、缩进和脚本字符串。

实现的事件流程包括显示文字、选项及其分支、开关、变量（常量/变量操作数的设定/加/减）、独立开关、物品数量、公共事件嵌套调用、固定/变量传送和可判定的开关/变量条件。运行器返回页触发方式，但由宿主决定何时启动对应事件页。文字、选项和传送以待处理动作返回，由宿主分别调用 `continue_dialogue()`、`submit_choice(index)` 或 `resolve_transfer(handled)` 继续。未包含目标地图时，宿主应以 `handled=false` 明确拒绝传送，运行器会记录结果但不会改写地图状态。

Ruby 脚本 355/655 从不执行。Ruby 脚本条件及其他不支持条件会记录源位置并跳过整个条件分支（含否则段）；未知命令会记录类型/来源后跳过；循环整段安全跳过。公共事件调用深度和单次执行指令数均有限制。

## 战斗扩展示例

`data/battle_effect_examples.json` 配置一个每回合结束造成 1 点伤害、持续两回合的状态，对全部目标生效的伤害、`ActionResolved` 被动回复和玩家胜利后的回复。状态持续时间由 `TurnEnded` 订阅处理；独立多目标处理器通过效果注册表展开嵌套效果；被动与战后回复分别通过事件订阅处理。效果选择基于效果配置和目标范围，不检查技能 ID。示例处理器默认不挂接到现有林地演示战斗，避免悄然改变当前演示数值。

## 可重复验证

在 Godot 4.7 项目根目录运行：

```text
<Godot 4.7 executable> --headless --path ProjectNeverMore --script res://scripts/tests/rmxp_event_runner_smoke_test.gd
<Godot 4.7 executable> --headless --path ProjectNeverMore --script res://scripts/tests/battle_effect_examples_test.gd
```

事件烟测覆盖页面条件、嵌套公共事件、分支选择、开关/变量/独立开关、物品、Ruby 安全跳过、未知命令定位，以及固定和变量传送。战斗烟测覆盖状态过期、多个目标、被动订阅和胜利后回调。退出码为 0 表示通过。
