# RMXP 迁移数据目录

本目录描述项目根目录中已有的RMXP静态导出及其Godot运行时子集。原始ID、来源文件和复合键约定以 `data/migration_index.json` 为机器可读版本。

## 快速统计

| 项目 | 数量 |
|---|---:|
| 地图 | 576 |
| 地图事件 | 30191 |
| 事件页 | 58810 |
| 地图事件指令 | 176186 |
| 非空图块层单元 | 349810 |
| Tileset | 113 |
| 图块属性行 | 21272 |
| 敌人记录 | 999 |
| 敌人技能参数行 | 1667 |
| 完整数据库文件 | 17 |
| 数据库记录/根对象 | 652 |
| 数据库数组槽位 | 507 |
| 未知Marshal对象 | 1712 |
| 素材引用行 | 31906 |
| 地图关系边 | 5546 |
| 未解析地图引用 | 118 |

## 数据集

| 数据集ID | 来源 | 条数 | 主键/关联键 | Godot资源路径 |
|---|---|---:|---|---|
| `maps.overview` | `地图数据导出/地图概览.csv` | 576 | `地图ID` | `源导出（项目外）` |
| `maps.events` | `地图数据导出/地图事件.csv` | 30191 | `地图ID+事件ID` | `源导出（项目外）` |
| `maps.event_pages` | `地图数据导出/地图事件页面.csv` | 58810 | `地图ID+事件ID+页面` | `源导出（项目外）` |
| `maps.event_commands` | `地图数据导出/地图事件指令.csv` | 176186 | `地图ID+事件ID+页面+指令序号` | `源导出（项目外）` |
| `maps.tile_layers` | `地图数据导出/地图图块.csv` | 349810 | `地图ID+X+Y+层` | `源导出（项目外）` |
| `maps.tilesets` | `地图数据导出/图块集.csv` | 113 | `图块集ID` | `源导出（项目外）` |
| `maps.tileset_properties` | `地图数据导出/图块属性.csv` | 21272 | `图块集ID+图块ID` | `源导出（项目外）` |
| `enemies.catalog` | `敌人数据导出/敌人基础属性.csv` | 999 | `怪物ID` | `源导出（项目外）` |
| `enemies.map_placements` | `敌人数据导出/地图敌人位置.csv` | 8046 | `地图ID+事件ID+怪物ID` | `源导出（项目外）` |
| `enemies.skill_parameters` | `敌人数据导出/敌人技能与参数.csv` | 1667 | `怪物ID+技能ID+怪物名参数序号` | `源导出（项目外）` |
| `enemies.skill_references` | `敌人数据导出/技能被敌人引用.csv` | 1667 | `怪物ID+技能ID+技能顺序` | `源导出（项目外）` |
| `enemies.script_overrides` | `敌人数据导出/怪物属性脚本覆盖.csv` | 663 | `怪物ID+脚本+方法+行号` | `源导出（项目外）` |
| `enemies.script_name_candidates` | `敌人数据导出/脚本内敌人名称与参数.csv` | 30 | `怪物ID+脚本+行号` | `源导出（项目外）` |
| `enemies.explicit_overrides` | `敌人数据导出/脚本显式怪物覆盖.csv` | 728 | `脚本+行号+怪物ID+字段` | `源导出（项目外）` |
| `relations.edges` | `章节地图关系分析/地图关系边.csv` | 5546 | `relation_type+source_type+source_id+event_id+page+command_index` | `源导出（项目外）` |
| `relations.unresolved` | `章节地图关系分析/未解析地图引用.csv` | 118 | `issue_type+source_type+source_id+event_id+page+command_index` | `源导出（项目外）` |
| `relations.chapter_map_stats` | `章节地图关系分析/章节地图统计.csv` | 8 | `chapter_map_id` | `源导出（项目外）` |
| `assets.object_references` | `原项目素材引用映射/对象素材引用.csv` | 31906 | `对象类型+对象ID+来源文件+来源上下文+字段` | `源导出（项目外）` |
| `assets.enemy_map_sprites` | `原项目素材引用映射/敌人地图角色形象映射.csv` | 8294 | `地图ID+事件ID+事件页+敌人ID` | `源导出（项目外）` |
| `assets.animation_references` | `原项目素材引用映射/动画ID素材关联.csv` | 283 | `引用对象类型+引用对象ID+动画ID` | `源导出（项目外）` |
| `assets.map_tilesets` | `原项目素材引用映射/地图图块集素材关联.csv` | 576 | `地图ID+图块集ID` | `源导出（项目外）` |
| `assets.empty_classification` | `原项目素材引用映射/空素材字段判定.csv` | 2116 | `对象类型+对象ID+字段` | `源导出（项目外）` |
| `assets.file_inventory` | `原项目素材引用映射/Graphics与Audio文件清单.csv` | 2021 | `素材相对路径` | `源导出（项目外）` |
| `database.diagnostics.解析错误` | `数据库完整导出/解析错误.csv` | 0 | `—` | `源导出（项目外）` |
| `database.diagnostics.未知对象与类型` | `数据库完整导出/未知对象与类型.csv` | 1712 | `—` | `源导出（项目外）` |
| `database.diagnostics.引用异常` | `数据库完整导出/引用异常.csv` | 0 | `—` | `源导出（项目外）` |
| `database.actors` | `数据库完整导出/Actors.json` | 10 | `@id` | `源导出（项目外）` |
| `database.classes` | `数据库完整导出/Classes.json` | 2 | `@id` | `源导出（项目外）` |
| `database.items` | `数据库完整导出/Items.json` | 200 | `@id` | `源导出（项目外）` |
| `database.weapons` | `数据库完整导出/Weapons.json` | 200 | `@id` | `源导出（项目外）` |
| `database.armors` | `数据库完整导出/Armors.json` | 22 | `@id` | `源导出（项目外）` |
| `database.states` | `数据库完整导出/States.json` | 4 | `@id` | `源导出（项目外）` |
| `database.troops` | `数据库完整导出/Troops.json` | 1 | `@id` | `源导出（项目外）` |
| `database.commonevents` | `数据库完整导出/CommonEvents.json` | 60 | `@id` | `源导出（项目外）` |
| `database.system` | `数据库完整导出/System.json` | 1 | `root_object_order` | `源导出（项目外）` |
| `database.challenge1` | `数据库完整导出/Challenge1.json` | 19 | `source_file+root_object_order+component_path` | `源导出（项目外）` |
| `database.challenge2` | `数据库完整导出/Challenge2.json` | 19 | `source_file+root_object_order+component_path` | `源导出（项目外）` |
| `database.challenge3` | `数据库完整导出/Challenge3.json` | 19 | `source_file+root_object_order+component_path` | `源导出（项目外）` |
| `database.challenge4` | `数据库完整导出/Challenge4.json` | 19 | `source_file+root_object_order+component_path` | `源导出（项目外）` |
| `database.challenge5` | `数据库完整导出/Challenge5.json` | 19 | `source_file+root_object_order+component_path` | `源导出（项目外）` |
| `database.challenge6` | `数据库完整导出/Challenge6.json` | 19 | `source_file+root_object_order+component_path` | `源导出（项目外）` |
| `database.challenge7` | `数据库完整导出/Challenge7.json` | 19 | `source_file+root_object_order+component_path` | `源导出（项目外）` |
| `database.challenge8` | `数据库完整导出/Challenge8.json` | 19 | `source_file+root_object_order+component_path` | `源导出（项目外）` |
| `database.field_overview` | `数据库完整导出/记录数与字段概览.csv` | 4542 | `source+field` | `源导出（项目外）` |
| `assets.reference_summary` | `原项目素材引用映射/素材引用汇总.csv` | 30 | `素材目录+匹配状态` | `源导出（项目外）` |
| `database.export_summary` | `数据库完整导出/导出总览.json` | None | `—` | `源导出（项目外）` |
| `database.parse_errors_json` | `数据库完整导出/解析错误.json` | 0 | `—` | `源导出（项目外）` |
| `database.unknown_objects_json` | `数据库完整导出/未知对象与类型.json` | 1712 | `—` | `源导出（项目外）` |
| `database.reference_anomalies_json` | `数据库完整导出/引用异常.json` | 0 | `—` | `源导出（项目外）` |
| `relations.statistics` | `章节地图关系分析/关系分析统计.json` | None | `—` | `源导出（项目外）` |
| `assets.reference_statistics` | `原项目素材引用映射/素材引用统计.json` | None | `—` | `源导出（项目外）` |
| `assets.empty_field_statistics` | `原项目素材引用映射/空素材字段判定统计.json` | None | `—` | `源导出（项目外）` |
| `runtime.database_records` | `ProjectNeverMore/data/rmxp_runtime_database.json` | None | `table_name+legacy_id` | `res://data/rmxp_runtime_database.json` |
| `runtime.asset_preview_catalog` | `ProjectNeverMore/data/rmxp_asset_preview_catalog.json` | None | `legacy_actor_id+legacy_map_id+legacy_event_id+legacy_enemy_id` | `res://data/rmxp_asset_preview_catalog.json` |
| `runtime.forest_slice` | `ProjectNeverMore/data/forest_slice.json` | 54 | `legacy_map_id+event_id+enemy_id` | `res://data/forest_slice.json` |
| `runtime.chapter1_demo_profile` | `ProjectNeverMore/data/chapter1_demo_profile.json` | None | `chapter_root_map_id+start_map_id+actor_id` | `res://data/chapter1_demo_profile.json` |
| `runtime.rmxp_event_slice` | `ProjectNeverMore/data/rmxp_event_slice.json` | 53 | `map_id+event_id+page+source_index+common_event_id` | `res://data/rmxp_event_slice.json` |
| `runtime.autotile_demo` | `ProjectNeverMore/data/rmxp_xp_autotile_demo.json` | 54 | `legacy_map_id+layer+x+y+tile_id` | `res://data/rmxp_xp_autotile_demo.json` |
| `runtime.autotile_shape_mapping` | `ProjectNeverMore/data/rmxp_xp_autotile_mapping.json` | None | `shape` | `res://data/rmxp_xp_autotile_mapping.json` |
| `runtime.battle_effect_examples` | `ProjectNeverMore/data/battle_effect_examples.json` | None | `effect_type+event_name` | `res://data/battle_effect_examples.json` |

## ID与关联规则

- **map**：`map_id` ← `地图ID`
- **map_event**：`map_id + event_id` ← `地图ID, 事件ID`
- **event_page**：`map_id + event_id + page` ← `地图ID, 事件ID, 页面`
- **event_command**：`map_id + event_id + page + source_index` ← `地图ID, 事件ID, 页面, 指令序号`
- **database_record**：`@id` ← `@id`；数组槽位空洞保留；不要将压缩后的列表下标重新解释为原ID。
- **enemy**：`enemy_id` ← `怪物ID`
- **tile_cell**：`map_id + x + y + layer` ← `地图ID, X, Y, 层`
- **asset_reference**：`object_type + object_id + source_file + source_context + field` ← `对象类型, 对象ID, 来源文件, 来源上下文, 字段`
- **challenge_payload**：`source_file + root_object_order + component_path` ← ``；自定义载荷中未验证的数字不推断为数据库ID。

## 已知缺口和处理建议

- **marshal_unknown_classes**（review）：数据库完整导出记录了1712个非白名单Marshal对象类型。 仅对所选章节实际依赖的对象补解析；未知类型报告保留偏移和对象路径。
- **map_relation_unresolved**（review）：静态地图关系分析有118条未解析引用。 固定目标578/580先核对扫描边界；运行时变量引用与固定缺失目标分开处理。
- **asset_reference_gaps**（review）：静态素材名映射存在空字段、缺失文件和跨目录候选。 参考空素材分类和敌人地图角色图像映射；空值不自动猜素材。
- **ruby_event_scripts**（unsupported_runtime_semantics）：事件指令355/655和动态Ruby逻辑保留原文，但不会由Godot运行器eval。 只将所选流程实际需要的脚本行为逐项移植成受控命令/处理器，并保留来源位置。
- **export_scope**（scope）：CSV/JSON导出是静态快照；脚本覆盖、运行时地图变量和未知Marshal载荷不会自动成为确定行为。 每个迁移数据保留source_file、legacy_id和source context，避免把推断结果冒充原始字段。

## RXDATA源文件覆盖状态

| 原文件 | 状态 | 已有索引数据集 | 说明 |
|---|---|---|---|
| `Data/MapInfos.rxdata` | `projected_export` | `maps.overview`, `relations.edges` | 地图ID、名称/层级等已投影导出；不是原始Marshal对象副本。 |
| `Data/MapXXX.rxdata` | `projected_export` | `maps.overview`, `maps.events`, `maps.event_pages`, `maps.event_commands`, `maps.tile_layers` | 全地图静态切片在地图数据导出目录；地图指令参数和字符串保留为导出字段。 |
| `Data/Tilesets.rxdata` | `projected_export` | `maps.tilesets`, `maps.tileset_properties`, `assets.map_tilesets` | Tileset素材名、自动图块槽位与通行属性已投影；不重建原始对象图。 |
| `Data/Enemies.rxdata` | `projected_export_with_script_audit` | `enemies.catalog`, `enemies.skill_parameters`, `enemies.skill_references`, `enemies.script_overrides`, `enemies.explicit_overrides` | 基础数据库字段与静态识别的脚本覆盖分表保存；动态Ruby计算未必可静态归并。 |
| `Data/Actors.rxdata, Classes.rxdata, Items.rxdata, Weapons.rxdata, Armors.rxdata, States.rxdata, Troops.rxdata, CommonEvents.rxdata, System.rxdata` | `projected_export` | `database.actors`, `database.classes`, `database.items`, `database.weapons`, `database.armors`, `database.states`, `database.troops`, `database.commonevents`, `database.system` | 原始ID/数组槽位和字段已导出为JSON；Challenge文件另保留为源定位和嵌套载荷。 |
| `Data/Skills.rxdata` | `parsed_runtime_projection_encoding_unverified` | `database.skills`, `enemies.skill_parameters`, `enemies.skill_references`, `enemies.skill_loadouts` | 保留原数组ID和Marshal字段；字符串编码尚未核验，Ruby名称参数不会执行。 |
| `Data/Animations.rxdata` | `parsed_runtime_projection_raw_tables_preserved` | `database.animations`, `assets.animation_references` | 保留原始帧/时序Marshal字段和Table十六进制载荷，尚未转换成Godot动画资源。 |
| `Data/Scripts.rxdata` | `code_not_runtime_export` | `enemies.script_overrides`, `enemies.script_name_candidates`, `enemies.explicit_overrides`, `maps.event_commands` | 仅脚本扫描命中和事件脚本文本审计；未将整个RGSS脚本库转换为Godot运行逻辑。 |

## Godot数据读取约定

- 运行时从 `res://data/migration_index.json` 读取目录；每个数据集的 `godot_resource_path` 仅指项目内已存在的JSON。
- `source_file` 相对工作区根目录定位，只用于开发工具、导入器和审计；不是 `res://` 资源路径。
- 运行时数据应以显式字段保留 `legacy_id` 或复合来源键；不要把压缩数组的新下标当成RMXP ID。
- 需要新数据时，按范围生成到 `ProjectNeverMore/data/`，并将生成器和来源追踪一并纳入版本管理。
