# 未完成问题（Known Issues）

> 记录已确认但尚未修复、或暂缓处理的问题。每条问题单独一个 Markdown 文件，修复后更新状态（保留 git 历史）。
> 这里只写“当前还没做完的事”，不替代 `docs/` 下的系统设计文档。

## 状态约定

- **待修（open）**：已确认，计划修复。
- **暂缓（deferred）**：当前玩法路径不触发，等触发条件明确再修。
- **修复中（in progress）**：正在处理。

## 清单

| 文件 | 状态 | 摘要 |
|---|---|---|
| [enemy-bullet-static.md](enemy-bullet-static.md) | 暂缓 | 敌人 `delay_shooting()` 生成的子弹没有 motion，会静止在枪口 |
