# Events and EEG markers

When the game observes an event, call `log_event_with_marker` to apply the study rules in `trigger_manager.gd`. Use `log_event` for behavior alone. An offline match writes a mock record. In a device session the SDK records each request and reply, and PsyBridge owns the output driver.

Distinguish the time the game observed the event, the request time, the driver return time, the sample that contains the marker and the physical stimulus onset. LSL results also include the LSL timestamp used for the push. A serial byte alone establishes neither TTL pulse width nor receipt. Check the acquisition file and use an independent photodiode or audio loopback to measure onset.

[SDK guide](../README.md) · [Device setup](https://github.com/psygames-lab/psybridge#devices) · [Protocol](https://github.com/psygames-lab/psyspec#protocol)
