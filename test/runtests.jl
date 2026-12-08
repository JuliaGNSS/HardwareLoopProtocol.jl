using Test
using HardwareLoopProtocol
const HLP = HardwareLoopProtocol

const BANDS = [BandEntry(:L1, 4e6; intermediate_frequency_hz = -83.0), BandEntry(:L5, 25e6; rf_input = 2)]
const SIGNALS = [SignalEntry(:GPSL1CA, 250.0), SignalEntry(:GPSL5I, 25.0)]

integration(k) = IntegrationEvent(ComplexF64(k, -k), 4000, 1, HLP.INTEGRATION_FIRST_AFTER_ARM, 40.0, 100.0 + k, 0.1)
tag(k; channel = 1) = EventTag(HLP.EVENT_INTEGRATION, channel, 4000k; band = 1, prn = 7)

@testset "Fixed names round-trip" begin
    n = FixedName(:GalileoE1B_BOC11)
    @test String(n) == "GalileoE1B_BOC11"
    @test Symbol(n) === :GalileoE1B_BOC11
    @test length(n) == 16
    @test isempty(FixedName())
    @test_throws ArgumentError FixedName("x"^(NAME_BYTES + 1))
    @test FixedName(:GPSL1CA) == FixedName("GPSL1CA")
end

@testset "Record geometry is what the wire contract says" begin
    @test sizeof(EventTag) == 16
    @test sizeof(CommandTag) == 16
    @test sizeof(BandEntry) == 64
    @test fieldoffset(BandEntry, 3) == 32    # intermediate_frequency_hz
    @test sizeof(SignalEntry) == 32
    @test HLP.OFF_SIGNAL_TABLE + HLP.MAX_SIGNALS * HLP.SIGNAL_ENTRY_BYTES <= HLP.HEADER_BYTES
    @test sizeof(ArmCommand) == 120
    @test sum(sizeof, fieldtypes(ArmCommand)) == sizeof(ArmCommand)    # no implicit padding
    for T in (IntegrationEvent, BitEvent, LoopStateEvent, StatusEvent, CorrelatorOutputsEvent, NavSolutionEvent, NavSatelliteEvent)
        @test isbitstype(T)
        @test sizeof(T) <= HLP.EVENT_PAYLOAD_BYTES
    end
    for T in (ArmCommand, ConfigureCommand)
        @test isbitstype(T)
        @test sizeof(T) <= HLP.COMMAND_PAYLOAD_BYTES
    end
    @test HLP.layout_hash() == HLP.layout_hash()
    @test HLP.layout_hash() != HLP._fnv1a_mix(0xcbf29ce484222325, 1)
end

@testset "An arm refuses correlator offsets it cannot carry" begin
    arm(; kwargs...) = ArmCommand(; signal = :GPSL1CA, prn = 7, carrier_doppler_hz = 0.0, code_doppler_hz = 0.0,
        code_phase_chips = 0.0, application_sample_index = 0, kwargs...)
    @test arm(; correlator_sample_offsets = (-2, 0, 2), num_correlators = 3).num_correlators == 3
    @test_throws ArgumentError arm(; correlator_sample_offsets = (-3, -2, -1, 0, 1, 2), num_correlators = 5)
    @test_throws ArgumentError arm(; correlator_sample_offsets = (-2, 0, 2), num_correlators = 4)
    @test_throws ArgumentError arm(; correlator_sample_offsets = (-2, 0, 2), num_correlators = 0)
    # A noise reference's correlators are the loop process's choice.
    @test arm(; correlator_sample_offsets = (), num_correlators = 0, signal_index = 0).signal_index == 0
end

@testset "A configure command sets exactly the fields it is given" begin
    cfg = ConfigureCommand(; num_code_periods_to_integrate = HLP.INTEGRATE_WHOLE_BIT, event_flags = 0)
    @test cfg.set_fields == HLP.CONFIGURE_SET_NUM_CODE_PERIODS_TO_INTEGRATE | HLP.CONFIGURE_SET_EVENT_FLAGS
    @test cfg.num_code_periods_to_integrate == 0 && cfg.event_flags == 0
    @test ConfigureCommand().set_fields == 0
    all_set = ConfigureCommand(; nco_update_interval_samples = 4000, max_coherent_integration_time_s = 0.02,
        nco_command_delay_samples = 2, num_code_periods_to_integrate = 1, noise_rearm_nco_updates = 1000,
        max_backlog_nco_updates = 4, event_flags = HLP.EVENTS_CORRELATOR_OUTPUTS)
    @test all_set.set_fields == HLP.CONFIGURE_SET_ALL
    @test all_set == ConfigureCommand(4000, 0.02, 2, 1, 1000, 4, HLP.EVENTS_CORRELATOR_OUTPUTS, 127)
end

@testset "A configure command is valid only within the documented ranges" begin
    @test isvalid(ConfigureCommand())
    @test isvalid(ConfigureCommand(; nco_command_delay_samples = 0, num_code_periods_to_integrate = HLP.INTEGRATE_WHOLE_BIT,
        max_backlog_nco_updates = 0, event_flags = HLP.EVENTS_ALL))
    @test !isvalid(ConfigureCommand(; nco_update_interval_samples = 0))
    @test !isvalid(ConfigureCommand(; max_coherent_integration_time_s = 0.0))
    @test !isvalid(ConfigureCommand(; max_coherent_integration_time_s = Inf))
    @test !isvalid(ConfigureCommand(; nco_command_delay_samples = -1))
    @test !isvalid(ConfigureCommand(; num_code_periods_to_integrate = -1))
    @test !isvalid(ConfigureCommand(; noise_rearm_nco_updates = 0))
    @test !isvalid(ConfigureCommand(; max_backlog_nco_updates = -1))
    @test !isvalid(ConfigureCommand(; event_flags = UInt32(2)))
    @test !isvalid(ConfigureCommand(0, 0.0, 0, 0, 0, 0, 0, UInt32(128)))
    # An unset field is not checked.
    @test isvalid(ConfigureCommand(0, 0.0, -1, -1, 0, -1, UInt32(2), 0))
end

@testset "A heap-backed segment carries its configuration" begin
    config = SegmentConfig(; channel_count = 3, bands = BANDS, signals = SIGNALS, event_capacity = 100,
        command_capacity = 5)
    @test config.event_capacity == 128     # rounded up to a power of two
    @test config.command_capacity == 8
    seg = create_segment(nothing, config)
    @test HLP.channel_count(seg) == 3
    @test band_table(seg) == BANDS
    @test band_table(seg)[1].intermediate_frequency_hz == -83.0
    @test band_table(seg)[2].intermediate_frequency_hz == 0.0
    @test BANDS[1] != BandEntry(:L1, 4e6)
    @test signal_table(seg) == SIGNALS
    @test signal_table(seg)[1].signal == FixedName(:GPSL1CA)
    @test signal_table(seg)[2].carrier_doppler_pull_in_range_hz == 25.0
    @test segment_config(seg).signals == SIGNALS
    @test segment_config(seg).event_capacity == 128
    @test loop_state(seg) == HLP.LOOP_STATE_STARTING
    set_loop_state!(seg, HLP.LOOP_STATE_RUNNING)
    @test loop_state(seg) == HLP.LOOP_STATE_RUNNING
    @test !heartbeat_alive(seg, :loop)
    loop_heartbeat!(seg)
    @test heartbeat_alive(seg, :loop)
    @test !heartbeat_alive(seg, :loop; now_ns = time_ns() + 10^10)
    @test_throws ArgumentError event_ring(seg, 4)
    @test ring_capacity(event_ring(seg, 1)) == 128
    @test ring_capacity(command_ring(seg)) == 8
    @test_throws ArgumentError SegmentConfig(; channel_count = 0, bands = BANDS)
    @test_throws ArgumentError SegmentConfig(; channel_count = 1, bands = BANDS,
        signals = fill(SIGNALS[1], HLP.MAX_SIGNALS + 1))
    @test isempty(SegmentConfig(; channel_count = 1, bands = BANDS).signals)
    close(seg)
    @test seg.base == Ptr{UInt8}(0)
end

@testset "Events cross a ring in order with their payloads intact" begin
    seg = create_segment(nothing, SegmentConfig(; channel_count = 1, bands = BANDS, event_capacity = 16))
    ring = event_ring(seg, 1)
    status, _, _ = peek!(ring, EventTag)
    @test status === :empty
    for k = 1:10
        @test publish!(ring, tag(k), integration(k)) == k - 1
    end
    @test ring_available(ring) == 10
    @test ring_space(ring) == 6
    for k = 1:10
        status, view, lost = peek!(ring, EventTag)
        @test status === :ok
        @test lost == 0
        @test view.tag.kind == HLP.EVENT_INTEGRATION
        @test view.tag.sample_index == 4000k
        @test view.tag.prn == 7
        body = payload(IntegrationEvent, ring, view)
        @test body == integration(k)
        # Peeking again without committing returns the same slot.
        @test peek!(ring, EventTag)[2].index == view.index
        commit!(ring, view)
    end
    @test peek!(ring, EventTag)[1] === :empty
    @test consumer_lost(ring) == 0
    @test producer_overruns(ring) == 0
    # Mixed kinds share one ring; the tag says which payload to read.
    publish!(ring, EventTag(HLP.EVENT_BIT, 1, 8000), BitEvent(-3.5, -1, 42))
    publish!(ring, EventTag(HLP.EVENT_STATUS, 1, 8000),
             StatusEvent(HLP.STATUS_ARMED, HLP.REJECT_NONE, 8000, 3, 1500.0, 1.5, 512.25,
                         FixedName(:GPSL1CA), FixedName(:GPSL1CA)))
    _, view, _ = peek!(ring, EventTag)
    @test view.tag.kind == HLP.EVENT_BIT
    bit = payload(BitEvent, ring, view)
    @test bit.soft_bit == -3.5f0 && bit.bit_polarity == -1 && bit.bit_index == 42
    commit!(ring, view)
    _, view, _ = peek!(ring, EventTag)
    st = payload(StatusEvent, ring, view)
    @test st.code == HLP.STATUS_ARMED && st.sequence == 3 && Symbol(st.signal) === :GPSL1CA
    @test st.code_phase_chips == 512.25
    commit!(ring, view)
    close(seg)
end

@testset "A full event ring drops the oldest and the consumer counts the loss" begin
    seg = create_segment(nothing, SegmentConfig(; channel_count = 1, bands = BANDS, event_capacity = 8))
    ring = event_ring(seg, 1)
    for k = 1:20
        publish!(ring, tag(k), integration(k))
    end
    @test producer_overruns(ring) == 12
    status, view, lost = peek!(ring, EventTag)
    @test status === :lost
    @test lost == 12
    @test consumer_lost(ring) == 12
    # The oldest intact slot is integration 13.
    @test payload(IntegrationEvent, ring, view) == integration(13)
    commit!(ring, view)
    for k = 14:20
        status, view, lost = peek!(ring, EventTag)
        @test status === :ok && lost == 0
        @test payload(IntegrationEvent, ring, view) == integration(k)
        commit!(ring, view)
    end
    @test peek!(ring, EventTag)[1] === :empty
    close(seg)
end

@testset "A full command ring refuses rather than overwrites" begin
    seg = create_segment(nothing, SegmentConfig(; channel_count = 1, bands = BANDS, command_capacity = 4))
    ring = command_ring(seg)
    arm = ArmCommand(
        FixedName(:GPSL1CA), FixedName(:GPSL1CA), 7, 1, 1500.0, 1.5, 100.5, 40_000,
        (-2, 0, 2, 0, 0), 3, 1, HLP.SECONDARY_CODE_LOOP_WIPES, 0, 0x0000,
    )
    for seq = 1:4
        @test try_publish!(ring, CommandTag(HLP.COMMAND_ARM, 1, seq), arm)
    end
    @test !try_publish!(ring, CommandTag(HLP.COMMAND_ARM, 1, 5), arm)
    @test ring_space(ring) == 0
    _, view, _ = peek!(ring, CommandTag)
    @test view.tag.kind == HLP.COMMAND_ARM && view.tag.sequence == 1
    got = payload(ArmCommand, ring, view)
    @test got == arm
    @test got.correlator_sample_offsets == (-2, 0, 2, 0, 0)
    commit!(ring, view)
    @test try_publish!(ring, CommandTag(HLP.COMMAND_RELEASE, 1, 5), ReleaseCommand())
    @test try_publish!(ring, CommandTag(HLP.COMMAND_SHUTDOWN, 0, 6), ShutdownCommand()) == false
    close(seg)
end

@testset "The snapshot slot is a seqlock" begin
    seg = create_segment(nothing, SegmentConfig(; channel_count = 2, bands = BANDS, event_capacity = 8))
    slot = snapshot_slot(seg, 2)
    @test isnothing(read_snapshot(slot))
    state = LoopStateEvent(1500.0, 1.5, 123.5, 0.25, 0.0, 43.0, 1499.0, 1.49, 48_000, 13, 0, 1,
                            HLP.STATE_BIT_OR_SECONDARY_CODE_SYNCED | HLP.STATE_CODE_PHASE_KNOWN)
    write_snapshot!(slot, EventTag(HLP.EVENT_LOOP_STATE, 2, 44_000; prn = 9), state)
    got = read_snapshot(slot)
    @test !isnothing(got)
    @test got[1].prn == 9 && got[1].sample_index == 44_000
    @test got[2] == state
    @test HLP.snapshot_sequence(slot) == 2
    # The other channel's slot is untouched.
    @test isnothing(read_snapshot(snapshot_slot(seg, 1)))
    close(seg)
end

nav_solution(k; flags = HLP.NAV_VECTOR_TRACKING_ACTIVE | HLP.NAV_SOLUTION_FROM_NAV_FILTER | HLP.NAV_VALID) = NavSolutionEvent(
    k, (3.9e6, 3.0e5, 5.0e6), (0.1, -0.2, 0.3), 0.03, 7_000_000 + k, 0.25, 4.5, 1.5, 0.0,
    (2.0f0, 1.8f0, 1.2f0, 1.0f0, 0.7f0), Int32(6), Int32(7), flags,
)

@testset "Navigation events have the wire geometry" begin
    @test sizeof(NavSolutionEvent) == 136
    @test sizeof(NavSatelliteEvent) == 96
    @test fieldoffset(NavSolutionEvent, 10) == 104    # dop
    @test fieldoffset(NavSatelliteEvent, 8) == 88     # channel
    @test sizeof(NavSolutionEvent) <= HLP.SNAPSHOT_BYTES - 8 - HLP.SLOT_TAG_BYTES
    sat = NavSatelliteEvent(3, :GPSL1CA, (1.0, 2.0, 3.0), 0.07, 1.5, -0.1, 45.0, 2,
                            HLP.NAV_SAT_IN_SOLUTION, HLP.NAV_NOT_RELEASED)
    @test sat.signal == FixedName(:GPSL1CA)
    @test sat.channel == 2 && sat.pad == 0
end

@testset "The nav ring and its snapshot carry an update, solution last" begin
    seg = create_segment(nothing, SegmentConfig(; channel_count = 2, bands = BANDS, event_capacity = 8, nav_capacity = 3))
    @test segment_config(seg).nav_capacity == 4
    @test navigation_mode(seg) == HLP.NAV_NONE
    set_navigation_mode!(seg, HLP.NAV_VECTOR)
    @test navigation_mode(seg) == HLP.NAV_VECTOR
    ring = nav_ring(seg)
    @test ring_capacity(ring) == 4
    @test peek!(ring, EventTag)[1] === :empty
    @test isnothing(read_nav_snapshot(seg))
    measurement_epoch_sample_index = 400_000
    for prn in (5, 9)
        publish!(ring, EventTag(HLP.EVENT_NAV_SATELLITE, 0, measurement_epoch_sample_index; prn),
                 NavSatelliteEvent(1, :GPSL1CA, (1.0, 2.0, 3.0), 0.07, 1.5, -0.1, 45.0, prn,
                                   0x00, HLP.NAV_NOT_RELEASED))
    end
    publish_nav_solution!(seg, EventTag(HLP.EVENT_NAV_SOLUTION, 0, measurement_epoch_sample_index), nav_solution(1))
    kinds = UInt8[]
    prns = Int[]
    while true
        status, view, lost = peek!(ring, EventTag)
        status === :empty && break
        @test lost == 0
        push!(kinds, view.tag.kind)
        @test view.tag.channel == 0 && view.tag.sample_index == measurement_epoch_sample_index
        if view.tag.kind == HLP.EVENT_NAV_SATELLITE
            sat = payload(NavSatelliteEvent, ring, view)
            push!(prns, view.tag.prn)
            @test sat.channel == view.tag.prn && sat.update_index == 1
        else
            @test payload(NavSolutionEvent, ring, view) == nav_solution(1)
        end
        commit!(ring, view)
    end
    @test kinds == [HLP.EVENT_NAV_SATELLITE, HLP.EVENT_NAV_SATELLITE, HLP.EVENT_NAV_SOLUTION]
    @test prns == [5, 9]
    tag, solution = read_nav_snapshot(seg)
    @test tag.kind == HLP.EVENT_NAV_SOLUTION && tag.sample_index == measurement_epoch_sample_index
    @test solution == nav_solution(1)
    # The snapshot keeps the newest when the ring overruns.
    for k = 2:7
        publish_nav_solution!(seg, EventTag(HLP.EVENT_NAV_SOLUTION, 0, k * measurement_epoch_sample_index), nav_solution(k))
    end
    @test read_nav_snapshot(seg)[2].update_index == 7
    status, view, lost = peek!(ring, EventTag)
    @test status === :lost && lost == 2
    # The channels' rings and snapshots are elsewhere.
    @test peek!(event_ring(seg, 1), EventTag)[1] === :empty
    @test isnothing(read_snapshot(snapshot_slot(seg, 1)))
    close(seg)
end

@testset "Two threads: producer and consumer never see a torn slot" begin
    if Threads.nthreads() < 2
        @info "skipping the two-thread ring test: started with one thread"
    else
        seg = create_segment(nothing, SegmentConfig(; channel_count = 1, bands = BANDS, event_capacity = 64))
        ring = event_ring(seg, 1)
        n = 200_000
        consumer = Threads.@spawn begin
            seen = 0
            lost = 0        # slots `peek!` skipped (counted by the ring)
            torn_payload = 0 # slots overwritten between `peek!` and `payload`
            torn = 0
            checksum = 0.0
            while seen + lost + torn_payload < n
                status, view, l = peek!(ring, EventTag)
                lost += Int(l)
                status === :empty && continue
                body = payload(IntegrationEvent, ring, view)
                if isnothing(body)
                    torn_payload += 1
                else
                    # Every field of an integration is derived from its index; a torn
                    # read would break the relation.
                    k = Int(view.tag.sample_index ÷ 4000)
                    body == integration(k) || (torn += 1)
                    seen += 1
                    checksum += real(body.prompt)
                end
                commit!(ring, view)
            end
            (seen, lost, torn_payload, torn, checksum)
        end
        producer = Threads.@spawn begin
            for k = 1:n
                publish!(ring, tag(k), integration(k))
            end
        end
        wait(producer)
        seen, lost, torn_payload, torn, checksum = fetch(consumer)
        @test torn == 0
        @test seen + lost + torn_payload == n
        @test seen > 0
        @test consumer_lost(ring) == lost
        close(seg)
    end
end

@testset "Two processes share a file-backed segment" begin
    dir = Sys.islinux() && isdir("/dev/shm") ? "/dev/shm" : mktempdir()
    path = joinpath(dir, "gnss-loop-test-$(getpid())")
    isfile(path) && rm(path)
    config = SegmentConfig(; channel_count = 2, bands = BANDS, event_capacity = 1024, command_capacity = 8)
    seg = create_segment(path, config)
    @test segment_exists(path)
    @test filesize(path) == HLP.Layout(config).total
    set_loop_pid!(seg, getpid())
    ring = event_ring(seg, 1)
    commands = command_ring(seg)
    n = 5000
    child = run(
        pipeline(`$(Base.julia_cmd()) --project=$(dirname(@__DIR__)) $(joinpath(@__DIR__, "child_consumer.jl")) $path $n`;
                 stdout = joinpath(dir, "gnss-loop-test-child-$(getpid()).out")),
        wait = false,
    )
    # Produce once the child is polling, never more than half a ring ahead. It
    # stamps its heartbeat only from inside its polling loop, so a heartbeat
    # means it attached and has run (and compiled) its first `peek!`; a fixed
    # wait raced the child's start-up and overran the ring when it started late.
    deadline = time() + 120
    while receiver_heartbeat(seg) == 0 && process_running(child) && time() < deadline
        sleep(0.05)
    end
    @test receiver_heartbeat(seg) > 0
    for k = 1:n
        # Flow control for the test only (`publish!` never waits): stay within
        # half a ring of the consumer, whose first events still compile.
        while ring_available(ring) >= ring_capacity(ring) ÷ 2 && time() < deadline
            sleep(0.001)
        end
        publish!(ring, tag(k), integration(k))
    end
    loop_heartbeat!(seg)
    wait(child)
    out = read(joinpath(dir, "gnss-loop-test-child-$(getpid()).out"), String)
    @test occursin("seen=$n lost=0 checksum=$(sum(1:n))", out)
    # The child (the receiver side) published a command; this side consumes it.
    cstatus, cview, _ = peek!(commands, CommandTag)
    @test cstatus === :ok
    @test cview.tag.kind == HLP.COMMAND_CONFIGURE && cview.tag.sequence == 77
    cfg = payload(ConfigureCommand, commands, cview)
    @test cfg.nco_update_interval_samples == 4000 && cfg.nco_command_delay_samples == 2
    @test cfg.set_fields == HLP.CONFIGURE_SET_NCO_UPDATE_INTERVAL | HLP.CONFIGURE_SET_NCO_COMMAND_DELAY |
                            HLP.CONFIGURE_SET_MAX_COHERENT_INTEGRATION_TIME
    commit!(commands, cview)
    @test peek!(commands, CommandTag)[1] === :empty
    @test receiver_pid(seg) > 0
    @test heartbeat_alive(seg, :receiver; stale_after_ns = 60_000_000_000)
    # Attaching once more verifies the header; a corrupted magic is refused.
    other = attach_segment(path)
    @test HLP.channel_count(other) == 2
    @test band_table(other) == BANDS
    close(other)
    unsafe_store!(Ptr{UInt64}(seg.base), UInt64(0))
    @test_throws ArgumentError attach_segment(path)
    unsafe_store!(Ptr{UInt64}(seg.base), HLP.MAGIC)
    unsafe_store!(Ptr{UInt32}(seg.base + HLP.OFF_VERSION), UInt32(99))
    @test_throws ArgumentError attach_segment(path)
    # A protocol-1 (no nav area) or protocol-2 (no band IF) segment is refused
    # by version, and by the layout hash if its version word were forged.
    unsafe_store!(Ptr{UInt32}(seg.base + HLP.OFF_VERSION), UInt32(1))
    @test_throws "speaks protocol version 1" attach_segment(path)
    unsafe_store!(Ptr{UInt32}(seg.base + HLP.OFF_VERSION), UInt32(2))
    @test_throws "speaks protocol version 2" attach_segment(path)
    unsafe_store!(Ptr{UInt32}(seg.base + HLP.OFF_VERSION), HLP.PROTOCOL_VERSION)
    unsafe_store!(Ptr{UInt64}(seg.base + HLP.OFF_LAYOUT_HASH), HLP.layout_hash() ⊻ 1)
    @test_throws "another record layout" attach_segment(path)
    close(seg)
    unlink_segment(path)
    @test !segment_exists(path)
    rm(joinpath(dir, "gnss-loop-test-child-$(getpid()).out"))
end

@testset "open_or_attach picks up a live loop and replaces a dead one" begin
    dir = Sys.islinux() && isdir("/dev/shm") ? "/dev/shm" : mktempdir()
    path = joinpath(dir, "gnss-loop-test-attach-$(getpid())")
    config = SegmentConfig(; channel_count = 1, bands = BANDS, event_capacity = 8)
    seg, attached = open_or_attach_segment(path, config)
    @test !attached
    # No heartbeat yet: a second opener treats it as dead and recreates it.
    seg2, attached2 = open_or_attach_segment(path, config)
    @test !attached2
    close(seg)
    loop_heartbeat!(seg2)
    seg3, attached3 = open_or_attach_segment(path, config)
    @test attached3
    close(seg2)
    close(seg3)
    unlink_segment(path)
end
