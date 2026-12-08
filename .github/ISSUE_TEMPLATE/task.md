---
name: Task / Bug / Enhancement
about: Propose a scoped change for Padraw before implementation
title: ""
labels: needs-triage
assignees: ""
---

## 背景与问题
<!-- 用简短直白的话说明现状问题或想实现的效果（遵循 GLOSSARY.md 术语） -->

## 改动范围
<!-- 涉及哪些模块（如 LaunchWheelUI / StageUI / PadrawSession / PadrawMac）以及不改什么 -->

## 方案要点
<!-- 关键实现思路与约束（如不抢焦点、减少动态效果、零横向依赖等） -->

## 验收标准
- [ ] `./scripts/check.sh` 全部通过（含新增/更新单元测试）
- [ ] 如涉及 UI / 动效 / 窗口交互：完成 `/verify` 真机验证并附上截图或录屏
- [ ] 如涉及 `PadrawSession` 状态机：完成 `/session-lifecycle`（TLC）验证
- [ ] 具体业务验收项 1：
- [ ] 具体业务验收项 2：
