# Entregas mayoristas de lunes a sábado (antes no se entregaba martes ni jueves) y corte a las
# 15 h del día anterior (antes, medianoche). Ver DeliveryDateValidator.
class SwitchWholesaleDeliveryToMondayThroughSaturday < ActiveRecord::Migration[7.1]
  def up
    execute <<~SQL
      UPDATE delivery_settings SET cutoff_hour = 15, unavailable_weekdays = '[0]'::jsonb, updated_at = NOW()
    SQL
  end

  def down
    execute <<~SQL
      UPDATE delivery_settings SET cutoff_hour = 0, unavailable_weekdays = '[0, 2, 4]'::jsonb, updated_at = NOW()
    SQL
  end
end
