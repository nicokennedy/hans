require "test_helper"

class DeliveryDateValidatorTest < ActiveSupport::TestCase
  self.fixture_table_names = []
  fixtures :delivery_settings, :blocked_dates

  setup do
    BlockedDate.delete_all
  end

  # Corte: 15 h del día anterior. Si el día anterior es domingo (lunes), medianoche.
  # Semana de referencia: lunes 20/07/2026 a domingo 26/07/2026.

  test "Wednesday delivery is available through Tuesday at 14:59:59" do
    assert DeliveryDateValidator.available?(Date.new(2026, 7, 22), now: Time.zone.local(2026, 7, 21, 14, 59, 59))
  end

  test "Wednesday delivery closes exactly at Tuesday 15:00" do
    refute DeliveryDateValidator.available?(Date.new(2026, 7, 22), now: Time.zone.local(2026, 7, 21, 15, 0, 0))
  end

  test "an order on Tuesday at 15:30 can go to Thursday but not to Wednesday" do
    now = Time.zone.local(2026, 7, 21, 15, 30, 0)

    refute DeliveryDateValidator.available?(Date.new(2026, 7, 22), now: now)
    assert DeliveryDateValidator.available?(Date.new(2026, 7, 23), now: now)
  end

  test "the cutoff message explains the 15 h rule" do
    assert_equal "Los pedidos para esta fecha cerraron el día anterior a las 15 h. Elegí otra fecha.",
      DeliveryDateValidator.reason(Date.new(2026, 7, 22), now: Time.zone.local(2026, 7, 21, 15, 30, 0))
  end

  test "Saturday delivery closes at Friday 15:00, same rule as any other day" do
    saturday = Date.new(2026, 7, 25)

    assert DeliveryDateValidator.available?(saturday, now: Time.zone.local(2026, 7, 24, 14, 59, 0))
    refute DeliveryDateValidator.available?(saturday, now: Time.zone.local(2026, 7, 24, 15, 0, 0))
  end

  test "Monday delivery is available on Saturday afternoon and all day Sunday" do
    monday = Date.new(2026, 7, 27)

    assert DeliveryDateValidator.available?(monday, now: Time.zone.local(2026, 7, 25, 16, 0, 0))
    assert DeliveryDateValidator.available?(monday, now: Time.zone.local(2026, 7, 26, 10, 0, 0))
    assert DeliveryDateValidator.available?(monday, now: Time.zone.local(2026, 7, 26, 21, 0, 0))
    assert DeliveryDateValidator.available?(monday, now: Time.zone.local(2026, 7, 26, 23, 59, 59))
  end

  test "Monday delivery closes exactly at Monday midnight" do
    refute DeliveryDateValidator.available?(Date.new(2026, 7, 27), now: Time.zone.local(2026, 7, 27, 0, 0, 0))
  end

  test "Tuesday delivery closes at Monday 15:00" do
    tuesday = Date.new(2026, 7, 28)

    assert DeliveryDateValidator.available?(tuesday, now: Time.zone.local(2026, 7, 27, 14, 59, 0))
    refute DeliveryDateValidator.available?(tuesday, now: Time.zone.local(2026, 7, 27, 15, 0, 0))
  end

  test "Monday through Saturday are delivery days" do
    now = Time.zone.local(2026, 7, 19, 12, 0, 0) # domingo previo

    (Date.new(2026, 7, 20)..Date.new(2026, 7, 25)).each do |date|
      assert DeliveryDateValidator.available?(date, now: now), "#{date} (#{date.strftime('%A')}) debería estar disponible"
    end
  end

  test "Sunday remains unavailable for delivery" do
    refute DeliveryDateValidator.available?(Date.new(2026, 7, 26), now: Time.zone.local(2026, 7, 20, 12, 0, 0))
  end

  test "the unavailable-weekday message mentions only Sundays" do
    assert_equal "No realizamos entregas los domingos. Elegí otra fecha.",
      DeliveryDateValidator.reason(Date.new(2026, 7, 26), now: Time.zone.local(2026, 7, 20, 12, 0, 0))
  end

  test "manually blocked date remains unavailable" do
    delivery_date = Date.new(2026, 7, 22)
    BlockedDate.create!(date: delivery_date, active: true)

    refute DeliveryDateValidator.available?(delivery_date, now: Time.zone.local(2026, 7, 20, 12, 0, 0))
  end

  test "Friday 01/01/2027, blocked manually, stays closed under the Monday-to-Saturday rules" do
    new_year = Date.new(2027, 1, 1)
    BlockedDate.create!(date: new_year, reason: "No habrá entregas el viernes 1 de enero", active: true)
    now = Time.zone.local(2026, 12, 28, 10, 0, 0)

    refute DeliveryDateValidator.available?(new_year, now: now)
    assert_equal "No habrá entregas el viernes 1 de enero", DeliveryDateValidator.reason(new_year, now: now)
    assert DeliveryDateValidator.available?(Date.new(2027, 1, 2), now: now)
  end

  test "earliest_open_date is tomorrow before 15:00 and the day after from 15:00" do
    assert_equal Date.new(2026, 7, 22), DeliveryDateValidator.earliest_open_date(now: Time.zone.local(2026, 7, 21, 14, 59, 0))
    assert_equal Date.new(2026, 7, 23), DeliveryDateValidator.earliest_open_date(now: Time.zone.local(2026, 7, 21, 15, 0, 0))
  end

  test "earliest_open_date from Saturday afternoon and Sunday is Monday" do
    assert_equal Date.new(2026, 7, 27), DeliveryDateValidator.earliest_open_date(now: Time.zone.local(2026, 7, 25, 16, 0, 0))
    assert_equal Date.new(2026, 7, 27), DeliveryDateValidator.earliest_open_date(now: Time.zone.local(2026, 7, 26, 21, 0, 0))
  end

  # --- Fechas excepcionales persistidas (DeliverySetting#exceptional_dates,
  # administradas desde Admin — ver Admin::ExceptionalDeliveryDatesController).
  # Ya no hay ninguna fecha hardcodeada en el validator: todo pasa por acá. ---

  test "a persisted exceptional date becomes available, without enabling that weekday in general" do
    sunday = Date.new(2026, 10, 11)
    assert_equal 0, sunday.wday # domingo, normalmente bloqueado

    DeliverySetting.current.add_exceptional_date!(sunday)

    # Respeta la misma regla general de corte (15 h del día anterior), no una regla propia.
    assert DeliveryDateValidator.available?(sunday, now: Time.zone.local(2026, 10, 10, 14, 59, 0))
    refute DeliveryDateValidator.available?(sunday, now: Time.zone.local(2026, 10, 10, 15, 0, 0))
  end

  test "a different date on the same weekday, not added as an exception, stays blocked" do
    sunday = Date.new(2026, 10, 11)
    another_sunday = Date.new(2026, 10, 18)
    DeliverySetting.current.add_exceptional_date!(sunday)

    refute DeliveryDateValidator.available?(another_sunday, now: Time.zone.local(2026, 10, 17, 12, 0, 0))
  end

  test "a persisted exceptional date still respects the no-same-day rule, exactly like any other date" do
    sunday = Date.new(2026, 10, 11)
    DeliverySetting.current.add_exceptional_date!(sunday)

    refute DeliveryDateValidator.available?(sunday, now: Time.zone.local(2026, 10, 11, 0, 0, 0))
    refute DeliveryDateValidator.available?(sunday, now: Time.zone.local(2026, 10, 11, 8, 0, 0))
  end

  test "removing a persisted exceptional date reverts it to blocked" do
    sunday = Date.new(2026, 10, 11)
    setting = DeliverySetting.current
    setting.add_exceptional_date!(sunday)
    setting.remove_exceptional_date!(sunday)

    refute DeliveryDateValidator.available?(sunday, now: Time.zone.local(2026, 10, 10, 12, 0, 0))
  end

  test "adding the same exceptional date twice does not create duplicates" do
    sunday = Date.new(2026, 10, 11)
    setting = DeliverySetting.current
    setting.add_exceptional_date!(sunday)
    setting.add_exceptional_date!(sunday)

    assert_equal 1, setting.reload.exceptional_dates.count(sunday)
  end

  test "a manually blocked date still wins over a persisted exceptional date" do
    sunday = Date.new(2026, 10, 11)
    DeliverySetting.current.add_exceptional_date!(sunday)
    BlockedDate.create!(date: sunday, active: true)

    refute DeliveryDateValidator.available?(sunday, now: Time.zone.local(2026, 10, 10, 12, 0, 0))
  end
end
