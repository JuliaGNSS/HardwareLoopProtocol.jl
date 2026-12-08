# Usage

The loop process creates the segment and the receiver attaches to it. Both
sides then use the same handles: the command ring, one event ring per hardware
channel, one snapshot slot per channel, and the loop-wide nav ring with its
snapshot.

The examples on this page use a heap-backed segment (`nothing` for the path),
so they run in one process on any platform. Across two processes, the loop
process calls `create_segment(path, config)` with a file path, conventionally
under `/dev/shm` on Linux, and the receiver calls [`attach_segment`](@ref) with
the same path.

The constants for event, command and status kinds (`EVENT_INTEGRATION`,
`COMMAND_ARM`, `STATUS_ARMED`, ...) are not exported. Qualify them with the
module name.

Each band's entry also carries its intermediate frequency: where a signal at zero
Doppler sits in the band's samples, including any fixed offset the front end's
tuning leaves. Every carrier Doppler in the protocol is relative to it. The loop
process writes the band table; the receiver reads it with [`band_table`](@ref),
for example to acquire around the right frequency.

The loop process also writes a signal table: each signal it tracks with its
tracking loop's carrier Doppler pull-in range. The receiver reads it with
[`signal_table`](@ref) and sizes its acquisition's Doppler bins so that the
Doppler it hands over lies within that range.

```@example usage
using HardwareLoopProtocol
const HLP = HardwareLoopProtocol

config = SegmentConfig(;
    channel_count = 2,
    bands = [BandEntry(:L1, 4e6; intermediate_frequency_hz = -83.0)],
    signals = [SignalEntry(:GPSL1CA, 250.0)],
)
seg = create_segment(nothing, config)
band_table(seg), signal_table(seg)
```

## Commands: receiver → loop

The receiver sends commands with [`try_publish!`](@ref). It returns `false` if
the command ring is full, so a command is never lost silently. Each command
carries a sequence number, which the loop echoes in its acknowledgement.

```@example usage
commands = command_ring(seg)
arm = ArmCommand(;
    signal = :GPSL1CA,
    prn = 7,
    carrier_doppler_hz = 1500.0,
    code_doppler_hz = 1.5,
    code_phase_chips = 100.5,
    application_sample_index = 40_000,
    correlator_sample_offsets = (-2, 0, 2),
    num_correlators = 3,
)
try_publish!(commands, CommandTag(HLP.COMMAND_ARM, 1, 1), arm)
```

The loop process reads the command with [`peek!`](@ref) and [`payload`](@ref),
then consumes it with [`commit!`](@ref):

```@example usage
status, view, lost = peek!(commands, CommandTag)
if status !== :empty && view.tag.kind == HLP.COMMAND_ARM
    received = payload(ArmCommand, commands, view)
    commit!(commands, view)
    (Symbol(received.signal), received.prn)
end
```

## Events: loop → receiver

The loop process writes events to a channel's event ring with
[`publish!`](@ref). It never blocks: if the receiver falls behind, the oldest
events are overwritten.

```@example usage
events = event_ring(seg, 1)
publish!(events, EventTag(HLP.EVENT_STATUS, 1, 40_000; prn = 7),
         StatusEvent(HLP.STATUS_ARMED, HLP.REJECT_NONE, 40_000, 1))
for k = 1:3
    publish!(events, EventTag(HLP.EVENT_INTEGRATION, 1, 40_000 + 4000k; prn = 7),
             IntegrationEvent(1.0 + 0im, 4000, 1, 0, -Inf, 1500.0, 1.5))
end
ring_available(events)
```

The receiver drains the ring. `status` is `:lost` when events were overwritten
before it read them; `lost` then says how many.

```@example usage
while true
    status, view, lost = peek!(events, EventTag)
    status === :empty && break
    status === :lost && println("lost $lost events")
    if view.tag.kind == HLP.EVENT_STATUS
        ack = payload(StatusEvent, events, view)
        println("status $(ack.code) for command $(ack.sequence)")
    elseif view.tag.kind == HLP.EVENT_INTEGRATION
        integration = payload(IntegrationEvent, events, view)
        println("integration ending at sample $(view.tag.sample_index): $(integration.prompt)")
    end
    commit!(events, view)
end
```

## Snapshots

A reader that only needs the newest loop state of a channel can read its
snapshot slot instead of draining the event ring.

```@example usage
slot = snapshot_slot(seg, 1)
state = LoopStateEvent(1500.0, 1.5, 123.5, 0.25, 0.0, 43.0, 1499.0, 1.49, 48_000, 13, 0, 1, 0)
write_snapshot!(slot, EventTag(HLP.EVENT_LOOP_STATE, 1, 44_000; prn = 7), state)
tag, newest = read_snapshot(slot)
newest.carrier_doppler_hz
```

## Navigation

A loop process that runs vector tracking writes `NAV_VECTOR` into the header
with [`set_navigation_mode!`](@ref) before it marks itself running, and
publishes every navigation update on the loop-wide [`nav_ring`](@ref): one
[`NavSatelliteEvent`](@ref) per satellite a channel steps, then the
[`NavSolutionEvent`](@ref), which commits the update. The tags carry channel 0
and the update's measurement epoch as their sample index. [`publish_nav_solution!`](@ref) also writes the
solution into the nav snapshot, which [`read_nav_snapshot`](@ref) reads. A loop
in `NAV_NONE` (the default) publishes nothing there; the receiver decodes the
bits and solves the position itself.

```@example usage
set_navigation_mode!(seg, HLP.NAV_VECTOR)
measurement_epoch_sample_index = 400_000
publish!(nav_ring(seg), EventTag(HLP.EVENT_NAV_SATELLITE, 0, measurement_epoch_sample_index; prn = 7),
         NavSatelliteEvent(1, :GPSL1CA, (2.0e7, 1.0e7, 1.2e7), 0.072, 1.5, -0.1, 45.0, 1,
                           HLP.NAV_SAT_IN_SOLUTION, HLP.NAV_NOT_RELEASED))
solution = NavSolutionEvent(1, (3.9e6, 3.0e5, 5.0e6), (0.0, 0.0, 0.0), 0.03,
                            7_000_000, 0.25, 4.5, 1.5, 0.0, (2.0f0, 1.8f0, 1.2f0, 1.0f0, 0.7f0),
                            Int32(5), Int32(6), HLP.NAV_VECTOR_TRACKING_ACTIVE | HLP.NAV_SOLUTION_FROM_NAV_FILTER | HLP.NAV_VALID)
publish_nav_solution!(seg, EventTag(HLP.EVENT_NAV_SOLUTION, 0, measurement_epoch_sample_index), solution)
navigation_mode(seg), read_nav_snapshot(seg)[2].position_ecef_m
```

## Liveness

Each side stamps its heartbeat regularly. The other side checks it with
[`heartbeat_alive`](@ref).

```@example usage
loop_heartbeat!(seg)
heartbeat_alive(seg, :loop), heartbeat_alive(seg, :receiver)
```

```@example usage
close(seg)
```
