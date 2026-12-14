# 事件与设备

游戏在观察到事件时调用 `log_event_with_marker`，由 SDK 的 `trigger_manager.gd` 根据规则选择研究码。普通 `log_event` 不发码。没有配对时只保留明确标记为 mock 的软件行。设备模式下 SDK 记录请求和结果，由本机 Bridge 独占驱动。

- [SDK 使用方法](../README.md)
- [设备配置和录像](../../psybridge/README.md)
- [数据与协议](../../psyspec/README.md)

事件时间、请求时间、驱动返回、EEG 实际记录和物理刺激起始是不同观测。LSL 输出额外保留 LSL 时钟的推送时间。串口字节输出不承诺 TTL 脉宽、复位方式或采集端已收码。离线工作以采集端导出的触发样本和独立光电或音频回环证据为准。
