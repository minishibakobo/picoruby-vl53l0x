require "test_helper"

class SteadyI2C < FakeI2C
  attr_accessor :distance, :steps

  def write(addr, reg, *data, **opts)
    @steps << :trigger if @steps && reg == 0x00
    super
  end

  def read(addr, length, reg = nil, **opts)
    super
    return "\xEE".b if reg == 0xC0
    return "\x00".b * length unless reg == 0x1E
    @steps << :read if @steps
    [@distance >> 8, @distance & 0xFF].pack("C*")
  end
end

class VL53L0XSamplerTest < Picotest::Test
  def setup
    @i2c = SteadyI2C.new
    @i2c.distance = 300
    @vl = VL53L0X.new(@i2c)
  end

  def teardown
    @vl.stop_sampling
  end

  def wait_for
    deadline = Machine.uptime_us + 5_000_000
    sleep_ms(1) until yield || Machine.uptime_us > deadline
    yield
  end

  def test_samples_in_the_background_until_stopped
    @vl.start_sampling(interval_ms: 5)
    assert_true(wait_for { @vl.latest_distance == 300 })
    @i2c.distance = 400
    assert_true(wait_for { @vl.latest_distance == 400 })

    @vl.stop_sampling
    reads = @i2c.reads.size
    sleep_ms(30)
    assert_equal reads, @i2c.reads.size
  end

  def test_waits_the_interval_between_trigger_and_read
    steps = @i2c.steps = []
    @vl.define_singleton_method(:sleep_ms) do |ms|
      steps << ms
      Kernel.sleep_ms(ms)
    end
    @vl.start_sampling(interval_ms: 50)
    assert_true(wait_for { steps.size >= 3 })
    assert_equal [:trigger, 50, :read], steps[0, 3]
  end

  def test_start_sampling_twice_returns_the_same_task
    task = @vl.start_sampling(interval_ms: 5)
    assert_true(task.is_a?(Task))
    assert_true(task.equal?(@vl.start_sampling(interval_ms: 5)))
  end

  def test_can_start_again_after_stop
    @vl.start_sampling(interval_ms: 5)
    @vl.stop_sampling
    @vl.start_sampling(interval_ms: 5)
    assert_true(wait_for { @vl.fresh? })
  end

  def test_tick_reads_the_clock_when_no_time_is_given
    @vl.configure_sampling(interval_ms: 60_000)
    assert_equal true, @vl.tick
    assert_equal false, @vl.tick
  end
end
