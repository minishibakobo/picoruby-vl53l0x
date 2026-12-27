# picoruby-vl53l0x

A PicoRuby gem in pure Ruby. Do not add a C extension.

## Public API contract

### Stable

Existing user code depends on these, so keep the signatures and return values:

- `VL53L0X.new(i2c)`, `VL53L0X.new(i2c, address)`, `VL53L0X.new(i2c, address, read_wait_ms)`
- `vl53l0x.ready?` → Boolean
- `vl53l0x.read_distance` → Integer (mm or -1)

### Experimental (v0.1.0 — may change before v1.0.0)

Manual non-blocking primitives:
- `vl53l0x.start_measurement` → Boolean
- `vl53l0x.ready_to_get_distance?` → Boolean
- `vl53l0x.get_distance` → Integer (mm or -1)

Async / sampler:
- `vl53l0x.configure_sampling(interval_ms:)`
- `vl53l0x.tick(now_ms = nil)` → Boolean (true when fresh sample stored)
- `vl53l0x.fresh?` → Boolean
- `vl53l0x.latest_distance` → Integer | nil
- `vl53l0x.start_sampling(interval_ms:)` → Task
- `vl53l0x.stop_sampling`

Renames / removals in this group are permitted with a CHANGELOG entry until
v1.0.0; the stable surface above is not.

## PicoRuby compatibility

- Keep these out of `mrblib/`, so that the code also runs on mruby/c: `defined?` (use
  `Object.const_defined?(:Sym)`), `Hash#fetch`, `String#reverse`, `String#rjust`, inline `rescue`, `proc`,
  `lambda`. The tests run on mruby only, so they do not catch these.

`sleep_ms` is the cooperative-yield delay (`mrubyc/src/rrt0.c`). Use it
freely — it allows other Tasks to run during the wait.

## Task-spawn pattern

Start a Task as `start_sampling` does: `Task.create` with a compiled script on mruby/c, which does not pass a block
to `Task.new`, and `Task.new { ... }` on mruby.

## Tick design — single-call cooperative cycle

`tick` performs ONE full measurement cycle per call, mirroring the proven
`_run_sampler_loop` pattern:

```ruby
start_measurement → sleep_ms(TIMING_BUDGET_DEFAULT) → @latest = get_distance → return true
```

- Keep it in one method call. A state machine over two calls (`:idle` / `:measuring`) fails in the main Task on
  mruby/c: instance variables do not survive the `sleep_ms` between the calls.
- Do not use `ready_to_get_distance?` in `tick`. Register 0x13 (RESULT_INTERRUPT_STATUS_GPIO) needs
  `REG_SYSTEM_INTERRUPT_CONFIG_GPIO (0x0A) = 0x04` during init, which this driver leaves out, so it never fires.
- Do not time the measurement with `Machine.uptime_us`. On femtoruby (mruby/c) it returned 0 on the device, and
  `sleep_ms` is the wait that works. The `now_ms > 0` guard skips the interval check there.

## Sampler timing

`DEFAULT_SAMPLER_INTERVAL_MS = TIMING_BUDGET_DEFAULT = 33`. In `_run_sampler_loop`,
the sequence is `start_measurement → sleep_ms(interval_ms) → get_distance`. The
`interval_ms` must be ≥ 33ms so the measurement completes before `get_distance`
is called. Do not reduce this below 33.

## Machine.uptime_us constraint

`_now_ms` calls `Machine.uptime_us / 1000`. Only call it from the main Task
context (inside `tick`). Calling `Machine.uptime_us` from within a background
Task causes silent Task death on mruby/c. `_run_sampler_loop` must NOT call `_now_ms`.

## Checks

`picorake test` or `rake test` runs `test/` on the PicoRuby VM of `pico.lock`. Run it after a change to `mrblib/`
or `test/`. `pico lock` writes `pico.lock`; do not edit it by hand.

The tests run on mruby with a fake I2C bus. The mruby/c branch of `start_sampling`, the mruby/c constraints above and
a real sensor need a device: run the README examples (`read_distance`, `tick`, `start_sampling`) there.

## Git

- Conventional Commits: `feat` / `fix` / `docs` / `test` / `refactor` / `chore`
- Imperative mood, English only
- RED, GREEN and REFACTOR are independent commits
