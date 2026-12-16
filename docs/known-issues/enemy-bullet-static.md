# 敌人子弹静止（Enemy.delay_shooting 未注入 motion）

- **状态**：已修复（2026-12-10，见文末「修复记录」）
- **发现日期**：2026-12-03
- **影响范围**：所有使用 `Enemy`（`Scenes/Enemy/enemy_base.gd`）自动射击的敌人

## 相关文件

- `Scenes/Enemy/enemy_base.gd`（`delay_shooting()`）
- `Scenes/Enemy/enemy_base.tscn`（`shot_cd = 1.5`，子弹为 `TomatoBullet`）
- `Scenes/Bullet/ConcreateScene/TomatoBullet.tscn`（无默认 motion；现由 `tomato_bullet.gd` 兜底注入）
- `Scenes/BulletLayer/bullet_layer.gd`（`spawn_bullet`）
- `Scenes/Bullet/BulletBase/bullet_base.gd`（`setup()` / `_process()`）

## 现象

敌人按 `shot_cd` 正常生成子弹：子弹出现在 `ShotPoint` 位置、播放动画，但**不会移动**，卡在枪口。

## 根因

`enemy_base.gd` 的 `delay_shooting()` 调用 `BulletLayer.spawn_bullet` 时，`init_data` 只传了 `direction / damage / collision_layer / collision_mask`，**没有 `motion`**（也没有旧的 `speed`）。

`BulletBase.setup()` 从 `init_data["motion"]` 取运动策略：

```gdscript
motion = init_data.get("motion", null)
if motion != null:
    motion.setup(self, init_data)
```

取不到时 `motion = null`；而 `BulletBase._process()` 只在 `motion != null` 时更新位置。`TomatoBullet` 是纯 `bullet_base.gd`，不会像 `PlayerBullet` 那样在 `setup()` 里补一个 `LinearMotion`，因此子弹永远停在生成点。

附带问题：`Enemy.bullet_speed = 200` 导出字段当前没有任何读取方，是运动系统重构后的遗留死字段。

## 为什么现在没有异常

- 当前 `Scenes/Main/main.tscn` 加载 `data/levels/level_eyeboss_test.tres`，其中只有 EyeBoss 的 `BossSegment`，**没有 `MinionWaveSegment`**。
- `BossSegment.summoned_enemy_scenes` 为空，EyeBoss 不会召唤小怪。
- `Scenes/Enemy/enemy_base.tscn` 目前只在 `Scenes/Main/Test/level_flow_smoke_test.gd` 的小怪波次冒烟测试里实例化；该测试只验证生成/清场，不检查子弹是否移动。

## 触发条件

启用小怪波次（`MinionWaveSegment.enemy_scene`）或给 Boss 配置 `summoned_enemy_scenes` 后，敌人开枪即会暴露。

## 修复方向（二选一）

1. 给 `TomatoBullet`（或对应敌人子弹场景）加默认 `LinearMotion`，参照 `PlayerBullet.setup()` 的写法。
2. 在 `Enemy.delay_shooting()` 中显式注入 `motion`，例如 `LinearMotion` 并把 `speed` 设为 `bullet_speed`（顺便让该字段生效）。

## 验证建议

- 构造最小敌人场景，运行 2 秒以上，断言子弹 `global_position` 随时间移动。
- 或复用 `level_flow_smoke_test`，额外检查敌人子弹的位移。

## 修复记录（2026-12-10）

采用「修复方向 1」，且不改发射方：`tomato_bullet.gd` 覆盖 `setup()`，当 `init_data` 未提供 `motion` 时注入 `LinearMotion`（默认速度 200，方向取 `init_data["direction"]`，缺省 `Vector2.DOWN`），与 `PlayerBullet` 的兜底策略一致。发射方仍可用 `init_data["motion"]` 显式覆盖；`Enemy.bullet_speed` 仍是未被读取的死字段，未纳入本次修复。

验证：

- 新增 headless 冒烟测试 `Scenes/Bullet/Test/bullet_default_motion_test.tscn`：断言只传 `direction` 时子弹沿该方向直线移动。
- `Scenes/Player/Test/gameover_reload_integration_test.tscn` 由持续硬超时转为通过（子弹成功命中玩家并触发 GameOver 重载）。
