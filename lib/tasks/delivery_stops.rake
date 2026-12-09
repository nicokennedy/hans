# Herramientas de soporte para paradas quitadas de recorridos (Repartos).
#
#   bin/rails "delivery_stops:removed_on[2026-12-09]"
#     Solo lectura: lista las paradas de pedidos quitadas ese día (por fecha de quitado, hora
#     de Argentina), con motivo, recorrido y dónde está hoy el pedido.
#
#   bin/rails "delivery_stops:mark_reassign[123 456]"
#     Simulación (no cambia nada): muestra qué pasaría con esas paradas.
#   CONFIRM=yes bin/rails "delivery_stops:mark_reassign[123 456]"
#     Pasa esas paradas (quitadas con "Otro motivo") a "Va a otro reparto": el pedido vuelve a
#     "Pedidos del día sin asignar". Solo cambia removal_kind de esas paradas y deja un evento en
#     el historial del recorrido. No toca pedidos, pagos, stock ni cuentas corrientes.
namespace :delivery_stops do
  desc "Lista (solo lectura) las paradas de pedidos quitadas en una fecha"
  task :removed_on, [:date] => :environment do |_, args|
    date = Date.iso8601(args[:date].presence || Date.current.iso8601)
    range = date.in_time_zone.all_day
    stops = DeliveryStop.removed.where(kind: "order", removed_at: range)
                        .includes(:removed_by, :delivery_route, order: :customer).order(:removed_at, :id)
    puts "Paradas de pedidos quitadas el #{date.strftime('%d/%m/%Y')}: #{stops.size}"
    stops.each do |stop|
      order = stop.order
      now = DeliveryStop.active.where(order_id: order.id).includes(delivery_route: :driver).first
      unassigned = DeliveryRoute.unassigned_orders_for(stop.delivery_route.date).where(id: order.id).exists?
      puts [
        "parada=#{stop.id}", "recorrido=#{stop.delivery_route_id} (#{stop.delivery_route.title}, #{stop.delivery_route.date.strftime('%d/%m')}, #{stop.delivery_route.status_label})",
        "pedido=#{order.number} (id #{order.id})", "cliente=#{order.customer.name}",
        "motivo=#{stop.removal_label}#{": #{stop.removal_reason}" if stop.removal_reason.present?}",
        "quitado=#{I18n.l(stop.removed_at, format: '%H:%M')} por #{stop.removed_by&.display_name}",
        "fecha_pedido=#{order.delivery_date.strftime('%d/%m')}#{' CANCELADO' if order.canceled?}",
        "hoy=#{now ? "en #{now.delivery_route.title} (recorrido #{now.delivery_route_id})" : (unassigned ? 'sin asignar' : 'apartado (no aparece en sin asignar)')}"
      ].join(" | ")
    end
  end

  desc "Pasa paradas quitadas con 'Otro motivo' a 'Va a otro reparto' (simulación salvo CONFIRM=yes)"
  task :mark_reassign, [:stop_ids] => :environment do |_, args|
    ids = args[:stop_ids].to_s.split(/[\s,;]+/).map(&:to_i).reject(&:zero?).uniq
    abort "Indicá los IDs de parada: bin/rails \"delivery_stops:mark_reassign[123 456]\"" if ids.empty?
    apply = ENV["CONFIRM"] == "yes"
    puts apply ? "APLICANDO cambios" : "SIMULACIÓN (no se cambia nada). Para aplicar: CONFIRM=yes"

    DeliveryStop.transaction do
      stops = DeliveryStop.where(id: ids).lock.includes(:removed_by, :delivery_route, order: :customer).index_by(&:id)
      problems = []
      ids.each do |id|
        stop = stops[id]
        problem =
          if stop.nil? then "no existe"
          elsif !stop.removed? then "no está quitada"
          elsif !stop.order? then "no es una parada de pedido"
          elsif stop.removal_kind != "other" then "su motivo es «#{stop.removal_label}», no «Otro motivo»"
          elsif stop.removed_by.nil? then "no tiene registrado quién la quitó"
          end
        if problem
          problems << "parada=#{id}: #{problem}"
          next
        end

        order = stop.order
        now = DeliveryStop.active.find_by(order_id: order.id)
        result =
          if now then "el pedido ya está en el recorrido #{now.delivery_route_id}: no aparecerá en sin asignar"
          elsif order.canceled? then "el pedido está cancelado: no aparecerá en sin asignar"
          elsif order.delivery_date != stop.delivery_route.date then "la fecha del pedido cambió: aparecerá en sin asignar del #{order.delivery_date.strftime('%d/%m')}"
          else "vuelve a «Pedidos del día sin asignar» del #{stop.delivery_route.date.strftime('%d/%m')}"
          end
        puts "parada=#{stop.id} | recorrido=#{stop.delivery_route_id} | pedido=#{order.number} | cliente=#{order.customer.name} | motivo actual=#{stop.removal_reason} | #{result}"
        next unless apply

        stop.update_columns(removal_kind: "reassign", updated_at: Time.current)
        DeliveryRoutes::Events.record(stop.delivery_route, stop.removed_by, "stop_removal_corrected", stop: stop,
                                      before: "other", after: "reassign", corrected_by: "soporte (tarea delivery_stops:mark_reassign)",
                                      summary: "Corrección de soporte: #{stop.display_name} (#{order.number}) se había quitado con «Otro motivo» " \
                                               "(#{stop.removal_reason}); pasa a «Va a otro reparto» y vuelve a sin asignar.")
      end
      if problems.any?
        puts "No se cambió nada por estos problemas:", *problems
        raise ActiveRecord::Rollback
      end
    end
  end
end
