class DeliveryDateValidator
  UNAVAILABLE_WEEKDAYS = [0].freeze # domingo
  DEFAULT_CUTOFF_HOUR = 15

  # Nombres en plural para el mensaje de error, en el orden habitual de la
  # semana (lunes a domingo) — no el orden numérico de wday (que arranca en
  # domingo=0), para que el mensaje se lea "martes, jueves ni domingos" y
  # no "domingos, martes ni jueves".
  WEEKDAY_DISPLAY_ORDER = [1, 2, 3, 4, 5, 6, 0].freeze
  WEEKDAY_PLURAL_NAMES = {
    0 => "domingos",
    1 => "lunes",
    2 => "martes",
    3 => "miércoles",
    4 => "jueves",
    5 => "viernes",
    6 => "sábados"
  }.freeze

  def self.available?(date, now: Time.zone.now)
    new(date, now: now).available?
  end

  def self.reason(date, now: Time.zone.now)
    new(date, now: now).reason
  end

  def self.unavailable_weekdays
    UNAVAILABLE_WEEKDAYS
  end

  # Primera fecha (desde mañana) cuyo horario de corte todavía no pasó. El calendario del
  # cliente la usa como fecha mínima; si además cae en un día sin entregas, el calendario
  # la deshabilita por su cuenta.
  def self.earliest_open_date(now: Time.zone.now)
    date = now.in_time_zone.to_date + 1
    date += 1 while new(date, now: now).cutoff_passed?
    date
  end

  def initialize(date, now: Time.zone.now)
    @date = date.to_date
    @now = now.in_time_zone
    @settings = DeliverySetting.current
  end

  def available?
    reason.nil?
  end

  def cutoff_passed?
    now >= cutoff_time
  end

  def reason
    return blocked_date.message if blocked_date
    return unavailable_weekday_message if unavailable_weekday?
    return "Los pedidos para esta fecha cerraron #{cutoff_description}. Elegí otra fecha." if cutoff_passed?

    nil
  end

  private

  attr_reader :date, :now, :settings

  # Un bloqueo puntual gana sobre todo lo demás (también sobre una fecha habilitada por
  # excepción) y muestra su propio motivo, ej. "No habrá entregas el sábado 7 de noviembre".
  def blocked_date
    return @blocked_date if defined?(@blocked_date)

    @blocked_date = BlockedDate.for_date(date)
  end

  # Una fecha puntual habilitada por excepción (ver DeliverySetting#exceptional_dates,
  # administrada desde Admin) bypasea el día de semana normalmente
  # bloqueado — pero NO el corte horario (cutoff_passed? sigue aplicando
  # igual que a cualquier otra fecha), así que nunca habilita pedir para el
  # mismo día ni convierte el día de semana en habitual.
  def unavailable_weekday?
    return false if settings.exceptional_date?(date)

    settings.unavailable_weekdays.include?(date.wday)
  end

  # Mensaje derivado de la misma lista de días bloqueados (nunca hardcodea
  # "martes, jueves ni domingos" como texto fijo), así que si el conjunto de
  # días bloqueados cambia de nuevo en el futuro, el mensaje se actualiza
  # solo, sin tocar este método.
  def unavailable_weekday_message
    names = WEEKDAY_DISPLAY_ORDER
      .select { |wday| settings.unavailable_weekdays.include?(wday) }
      .map { |wday| WEEKDAY_PLURAL_NAMES[wday] }

    "No realizamos entregas los #{to_spanish_list(names)}. Elegí otra fecha."
  end

  def to_spanish_list(items)
    return items.first if items.size <= 1

    "#{items[0..-2].join(', ')} ni #{items.last}"
  end

  # Se puede pedir hasta las DeliverySetting#cutoff_hour (15 h, hora local) del día anterior a
  # la entrega: así el equipo, que trabaja hasta las 16 h, prepara a la tarde los pedidos del
  # día siguiente. Ej.: un pedido del martes 15:30 ya no entra para el miércoles, sí para el jueves.
  #
  # Excepción: si el día anterior es domingo (no se trabaja), el corte es la medianoche del
  # propio día de entrega — se puede pedir para el lunes hasta el domingo 23:59.
  def cutoff_time
    return date.in_time_zone.beginning_of_day if previous_day_off?

    (date - 1).in_time_zone.change(hour: cutoff_hour)
  end

  def previous_day_off?
    (date - 1).sunday?
  end

  def cutoff_hour
    settings.cutoff_hour.to_i.positive? ? settings.cutoff_hour : DEFAULT_CUTOFF_HOUR
  end

  def cutoff_description
    return "el domingo a las 23:59" if previous_day_off?

    "el día anterior a las #{cutoff_hour} h"
  end
end
