<h1>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/psygames-lab/.github/main/profile/assets/marks/dark/psygodot.png">
    <img align="absmiddle" src="https://raw.githubusercontent.com/psygames-lab/.github/main/profile/assets/marks/psygodot.png?v=2" width="56" height="56" alt="">
  </picture>
  PsyGodot
</h1>

[English](README.md) · [官网](https://psygames-lab.github.io/) · [PsyGames Lab](https://github.com/psygames-lab/.github/blob/main/profile/README.zh-CN.md) · [系统架构](https://github.com/psygames-lab/.github/blob/main/profile/README.zh-CN.md#系统架构) · [设备通信时序](https://github.com/psygames-lab/psybridge/blob/main/README.zh-CN.md#服务架构)

将 `addons/psygodot/` 下的 GDScript 放到项目同名目录。运行时不依赖 Python、设备驱动和分析工具。以下 Godot 4.6.2 纯行为示例可直接粘贴到一个 Node 脚本。

```gdscript
extends Node

var lab = preload("res://addons/psygodot/psych_runtime.gd").new()

func _ready():
    add_child(lab)
    var context = lab.start_session({"game_name": "target"})
    if context.is_empty():
        push_error("无法开始采集")
        return
    lab.begin_block()
    lab.log_event("gameplay", "response", {"hit": true})
    await lab.end_session()
    lab.shutdown()
    if not lab.get_statistics().complete:
        push_error("记录不完整，请检查目录和写入统计")
    print(ProjectSettings.globalize_path(context.output_dir))
```

## 状态与输入回放

游戏提供 `capture_state()` 和 `apply_state(state)`。只记录状态可以用原有采样器。用 `record_input` 记录按键、指针或手柄，输入面板跟随状态时间轴。若还需要输入模拟，按 [PsySpec](https://github.com/psygames-lab/psyspec/blob/main/REPLAY.md) 保存初始条件和版本，每个固定步用 `record_step` 同时写入有序输入和步后状态，替代原采样器。模拟需要隔离的重置和更新回调。逐步核对失败时保留原始状态回放。见[接入示例](README.md#state-and-input-replay)。

## Study Tools 自动连接

Windows 版优先连接本机的 PsyBridge Desktop，退出游戏不会关闭它。没有运行桌面服务时，游戏启动随包或开发环境中的私有服务。OBS 自动选择独立游戏窗口，结束后恢复原场景。视频保存在游戏输出目录。手动连接外部服务用 **Advanced**。

## 设备实验

1. 按 [PsyBridge 说明](https://github.com/psygames-lab/psybridge/blob/main/README.zh-CN.md) 运行服务。先选 mock。打开本仓库的 `project.godot`，F5 后粘贴配对码，点击「Send 2 anchors and 5 check pulses」。屏幕中心将出现色块并播放短音。首尾两次及五个检查点各发一个码。完成后选择「Open session folder」，比较该目录与 Bridge 输出的同名目录。
2. 在自己的任务中，将上例启动、记录和结束部分替换为下面的代码。设置进程环境变量 `PSY_TOKEN` 或传入操作员输入的 `token`。不要将配对码写入项目。选择 `record: true` 前先启动已配置 OBS 的 Bridge。用 `pulses: true` 单独开启声光锚点。
3. 启动前连接 `lab.interrupted.connect(...)`，在信号回调里中止自己的任务。设备模式会等到行为清单写入完毕，结束后检查 `lab.capture_error`。如果启用了 LSL，须在 15 秒内接入订阅端，之后才会收到首个声光脉冲。最后一局调用 `lab.shutdown()` 后再读取文件。退出树时只做紧急收尾。新任务可复用未 shutdown 的节点。

```gdscript
var rules = {"game_name": "target", "catalog_id": "target.pilot", "catalog_version": "1.0.0",
    "rules": [{"id": "hit", "code": 17, "match": {
        "event_type": "gameplay", "event_tag": "response", "payload.hit": true}}]}
var context = await lab.start_lab({"game_name": "target", "marker_config": rules},
    {"driver": "mock", "pulses": true})
if context.is_empty():
    push_error(lab.capture_error)
    return
lab.log_event_with_marker("gameplay", "response", {"hit": true})
await lab.end_session()
```

同一节点可连续采集多局。调用 `end_session()` 后，迟到的任务事件返回空字典，不再发码。等 `await lab.end_session()` 完成后再开始新一局。`get_statistics()` 与事件、episode 和 probe 编号按节点累计，核对单局使用该局清单的 `recording` 和 `transport`。

普通 `log_event` 只记行为。显式 `log_event_with_marker` 命中规则才请求设备。纯行为模式下相同调用只写本地模拟行。分段使用 `begin_block()` 和 `end_block(true)`，休息后再开始。用 `start_episode(type, metadata)`、`start_probe(type, metadata)` 返回的 ID 配对调用 `end_episode(id, metadata)`、`end_probe(id, metadata)`。输入采集通过 `capture_input` 或 `capture_input_actions` 启用，逐帧采样用 `register_frame_sampler(callable, interval)`。

输出默认在 `user://psygodot/<session_id>/`。设备文件可单独存放，验证命令见 [PsySpec](https://github.com/psygames-lab/psyspec/blob/main/README.zh-CN.md)。校准界面只采集观测，设备收码与物理起始时间需要独立测量。

## Capture design

The game thread captures a monotonic timestamp, constructs a minimal record, copies the payload once, and enqueues it. A worker serializes JSONL and performs file writes. Session metadata is stored once in a paired manifest. There is no runtime HED processing, hashing, or repeated wall-clock formatting.

Three bounded buffers hold the producer queue, waiting batch, and writer batch. Default capacity is 4,096 records per buffer; this bounds record count, not bytes. Keep payloads small. Under overload the recorder rejects new events instead of waiting for disk. Optional frame samples stop earlier to reserve space for semantic events. Dropped counts and write errors make incomplete recordings visible.

This reduces work on the game thread but does not promise zero overhead or zero dropped frames. Validate frame-time tails and gameplay results in each host game. Software timestamps do not measure physical display or audio onset.

## Files and validation

Outputs default to `user://psygodot/<session_id>`; set `output_dir` to choose another writable directory. Each session produces `<stem>_raw_events.jsonl` and `<stem>_session_manifest.json`. Participant labels are optional and default to `anonymous`; use a study pseudonym when needed.

```powershell
python analysis/validate_events.py path/to/raw_events.jsonl --manifest path/to/session_manifest.json
python -m unittest discover -s analysis/tests -p test_validate_events.py -v
godot --headless --path . --script tests/runtime/test_capture.gd
```

- `addons/psygodot/`: canonical framework source.
- `analysis/`: offline generic validation and HED conversion.
- `tests/`: runtime correctness checks.
- [Architecture](architecture.md): threading, lifecycle, and integration boundaries.
- [Event schema](event_schema.md): version 0.2.0 records and manifest.
- [Offline HED conversion](analysis/HED.md): mapping format, commands, and validation.
- [Event catalog](analysis/EVENT_CATALOG.md): one editable definition, generated marker/HED configuration, and version tracking.
- [EEG triggers](docs/eeg_triggers.md): source and device timing responsibilities.
