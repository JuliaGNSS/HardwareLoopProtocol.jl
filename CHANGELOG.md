# Changelog

# [4.0.0](https://github.com/JuliaGNSS/HardwareLoopProtocol.jl/compare/v3.0.0...v4.0.0) (2026-12-09)


* feat!: publish each signal's carrier Doppler pull-in range ([68546c5](https://github.com/JuliaGNSS/HardwareLoopProtocol.jl/commit/68546c517da57aa333b1925bc9601f09347700b0))
* feat!: publish the vector loop's carrier phase correction ([0910700](https://github.com/JuliaGNSS/HardwareLoopProtocol.jl/commit/0910700ee1f0745f37fff1ed5af1aeaa01424209))
* feat!: set exactly the configuration fields a command flags, within documented ranges ([9111e91](https://github.com/JuliaGNSS/HardwareLoopProtocol.jl/commit/9111e91b722bf4ad693eacdf0aab7e1fa18a6ea0))
* refactor!: arm a channel with only what the loop process cannot derive ([d075e3a](https://github.com/JuliaGNSS/HardwareLoopProtocol.jl/commit/d075e3a953580562345146c588dee3cecfede28b))
* refactor!: carry C/N₀ in dB-Hz on every record ([90d81e0](https://github.com/JuliaGNSS/HardwareLoopProtocol.jl/commit/90d81e030aae4ec12427a228f4853bb5ccd87498))
* refactor!: name the wire as receiver texts and the sibling packages do ([4f07e60](https://github.com/JuliaGNSS/HardwareLoopProtocol.jl/commit/4f07e60fa9055a49d957745984b8cdd90c88a02b))
* refactor!: publish a navigation satellite only while a channel steps it ([a95c9c2](https://github.com/JuliaGNSS/HardwareLoopProtocol.jl/commit/a95c9c2a49d524b9ab2fe2b69dff009a925f48fe))
* refactor!: publish a navigation solution as PositionVelocityTime 8 gives it ([896a8e6](https://github.com/JuliaGNSS/HardwareLoopProtocol.jl/commit/896a8e695cf5635a7423d3269618786b6cf27bcd))


### Bug Fixes

* refuse correlator offsets an arm cannot carry ([a10947c](https://github.com/JuliaGNSS/HardwareLoopProtocol.jl/commit/a10947c807cebce420a6371472dff36eea2f1846))


### BREAKING CHANGES

* LoopStateEvent has a carrier_phase_correction_cycles
field after accumulated_carrier_phase_cycles, so its positional
constructor takes one argument more there. The layout hash changes.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
* SegmentConfig has a signals field after bands, so code
that calls its positional constructor passes a vector of SignalEntry there;
the keyword constructor defaults it to none. The segment header gains the
signal table and the layout hash changes.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
* ConfigureCommand gains set_fields, loses its padding and
reorders its fields; only flagged fields change. Build it with the keyword
constructor, which sets exactly the keywords given and their flags. A
positional call written for 3.x does not carry over: one that passed zeros
for unchanged fields now builds a command with no field set, which changes
nothing. The layout hash changes.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
* ArmCommand loses el_sample_spacing, carrier_phase_offset,
carrier_loop_bandwidth_hz, code_loop_bandwidth_hz, rf_input, device_index,
sampling_freq_hz, replica_amplitude and code_amplitude (fields and
keywords). Its remaining fields are reordered and it is 120 bytes: band is
followed by secondary_code_mode, want_correlator_outputs and explicit
padding. Use the keyword constructor; select the RF input, device and rate
through band. The layout hash changes.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
* Source code that names a renamed record, field, keyword
or constant must use the new name; RECORD_PRE_SYNC is removed. Renamed,
`old` is `new`:
- RecordEvent is IntegrationEvent and EVENT_RECORD EVENT_INTEGRATION; its
  integrated_samples, block_credit, applied_carrier_hz and applied_code_hz
  are num_integrated_samples, num_code_periods,
  mean_nco_carrier_doppler_hz and mean_nco_code_doppler_hz.
  RECORD_OVERLAY_WIPED and RECORD_FIRST_AFTER_ARM are
  INTEGRATION_SECONDARY_CODE_WIPED and INTEGRATION_FIRST_AFTER_ARM.
- EpochStateEvent is LoopStateEvent and EVENT_EPOCH_STATE
  EVENT_LOOP_STATE; its nco_carrier_hz, nco_code_hz, landing_sample,
  block_count, secondary_phase, polarity and carrier_phase_cycles are
  nco_carrier_doppler_hz, nco_code_doppler_hz, application_sample_index,
  num_code_periods_into_bit, secondary_code_phase, bit_polarity and
  accumulated_carrier_phase_cycles. STATE_SYNC_FOUND, STATE_OBSERVATION_ONLY,
  STATE_BIT_PHASE_ANCHORED and STATE_CODE_PHASE_ANCHORED are
  STATE_BIT_OR_SECONDARY_CODE_SYNCED, STATE_LOOP_OPEN,
  STATE_BIT_EDGE_KNOWN and STATE_CODE_PHASE_KNOWN.
- TapsEvent is CorrelatorOutputsEvent; its taps and integrated_samples are
  correlator_outputs and num_integrated_samples. EVENT_TAPS, EVENTS_TAPS
  and MAX_TAP_VALUES are EVENT_CORRELATOR_OUTPUTS,
  EVENTS_CORRELATOR_OUTPUTS and MAX_CORRELATOR_OUTPUTS.
- EventTag's device_sample (field and positional argument name) and
  num_taps (field and keyword), and StatusEvent's sample, are
  sample_index, num_correlators and sample_index.
- BitEvent's polarity is bit_polarity. STATUS_BIT_CLOCK_RESTART is
  STATUS_SYNC_LOST, TrackingLoops' SYNC_LOST, and bit_index counts bits
  since the arm or the last STATUS_SYNC_LOST.
- NavSolutionEvent's cycle, clock_std_m, time_with_insufficient_meas_s,
  num_members and num_sats are update_index, clock_bias_std_m,
  measurement_deficit_duration_s, num_vector_tracking_members and
  num_observations. NAV_RUNNING and NAV_SEEDED are
  NAV_VECTOR_TRACKING_ACTIVE and NAV_SOLUTION_FROM_NAV_FILTER.
- NavSatelliteEvent's cycle, sat_position_ecef_m and sat_time_s are
  update_index, satellite_position_ecef_m and transmit_time_s, also as
  positional constructor arguments. NAV_SAT_BIT_SYNCED, NAV_SAT_IN_LOCK,
  NAV_SAT_PVT_READY and NAV_SAT_IN_VECTOR_LOOP are
  NAV_SAT_BIT_OR_SECONDARY_CODE_SYNCED, NAV_SAT_MEASUREMENT_READY,
  NAV_SAT_POSITIONING_READY and NAV_SAT_VECTOR_CONTROLLED.
- ArmCommand's valid_at_sample, tap_sample_shifts, num_taps and want_taps
  (fields and keywords) are application_sample_index,
  correlator_sample_offsets, num_correlators and want_correlator_outputs.
  SECONDARY_PRIMARY_ONLY and SECONDARY_WIPEOFF are
  SECONDARY_CODE_LOOP_WIPES and SECONDARY_CODE_DEVICE_WIPES.
- ConfigureCommand's epoch_length_samples, commit_lead_samples,
  coherent_code_blocks, max_integration_time_s, noise_rearm_epochs and
  max_backlog_epochs are nco_update_interval_samples,
  nco_command_delay_samples, num_code_periods_to_integrate,
  max_coherent_integration_time_s, noise_rearm_nco_updates and
  max_backlog_nco_updates.
- BandEntry's sampling_freq_hz field is sampling_frequency_hz; the
  positional argument keeps the short name, as GNSSSignals abbreviates a
  positional frequency and spells out a field.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
* NAV_SAT_TRACKED is removed: a NavSatelliteEvent on the
nav ring means a channel steps its satellite. NAV_SAT_BIT_SYNCED,
NAV_SAT_IN_LOCK, NAV_SAT_PVT_READY, NAV_SAT_IN_VECTOR_LOOP and
NAV_SAT_IN_SOLUTION are 1, 2, 4, 8 and 16 instead of 2 to 32. Code that
names the constants needs no change; flag values recorded by a 3.x loop
read differently. The layout is unchanged.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
* RecordEvent's and EpochStateEvent's cn0_linear_hz is
cn0_dbhz, in dB-Hz (10·log10 of the old value), and -Inf rather than 0
when the loop has no estimate. RECORD_HAS_CN0 is removed: test the C/N₀
for -Inf instead. The layout is unchanged.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
* PROTOCOL_VERSION is 4 and NavSolutionEvent's layout
changed, so 3.x and 4.x builds refuse each other's segments; rebuild both
sides against 4.x. NavSolutionEvent has no clock_bias_m; its clock_drift is
clock_drift_mps, in m/s (multiply the old relative drift by the speed of
light), and its dop tuple swaps VDOP and HDOP. The positional constructor
takes one argument fewer.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>

# [3.0.0](https://github.com/JuliaGNSS/HardwareLoopProtocol.jl/compare/v2.0.0...v3.0.0) (2026-10-07)


* feat!: carry each band's intermediate frequency in the band table ([ef55977](https://github.com/JuliaGNSS/HardwareLoopProtocol.jl/commit/ef55977af41695b76c587d62c8139e553195cda1))


### BREAKING CHANGES

* PROTOCOL_VERSION is 3 and BandEntry's field layout
changed, so 2.x and 3.x builds refuse each other's segments; rebuild
both sides against 3.x. BandEntry's positional constructor now takes
the IF after the sampling frequency and two pad words; the keyword
constructor is unchanged apart from the new
`intermediate_frequency_hz = 0.0` keyword.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>

# [2.0.0](https://github.com/JuliaGNSS/HardwareLoopProtocol.jl/compare/v1.0.2...v2.0.0) (2026-10-07)


* feat!: add a loop-wide nav ring for the vector-tracking solution ([d8ae7e4](https://github.com/JuliaGNSS/HardwareLoopProtocol.jl/commit/d8ae7e44bd21a62dd32fae2014b6d9b27f235e1c))


### BREAKING CHANGES

* PROTOCOL_VERSION is 2 and the segment layout changed
(the nav area sits between the command ring and the channels), so a
receiver and a loop process built against 1.x and 2.x refuse each
other's segments. Rebuild both sides against 2.x. SegmentConfig has a
new nav_capacity field; code that calls its positional constructor
must pass it (the keyword constructor defaults it to 1024).

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>

## [1.0.2](https://github.com/JuliaGNSS/HardwareLoopProtocol.jl/compare/v1.0.1...v1.0.2) (2026-09-30)

No changes to the package. Replaces the accidental 2.0.0 release.

## [1.0.1](https://github.com/JuliaGNSS/HardwareLoopProtocol.jl/compare/v1.0.0...v1.0.1) (2026-09-23)


### Bug Fixes

* **segment:** pass open(2)'s mode as the vararg it is ([87cf48f](https://github.com/JuliaGNSS/HardwareLoopProtocol.jl/commit/87cf48f55d246b13984461f6802e47567fd37b15))

# 1.0.0 (2026-09-23)


### Features

* keyword ArmCommand, commit-lead configuration, splat-free layout hash ([a8212b4](https://github.com/JuliaGNSS/HardwareLoopProtocol.jl/commit/a8212b4e64d5a8e87652f12e1c111af8540f5970))
* the shared-memory protocol between receiver and loop process ([e92b96d](https://github.com/JuliaGNSS/HardwareLoopProtocol.jl/commit/e92b96df6be6f164a7c32dc136283fe33b891e03))
