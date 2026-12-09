require "test_helper"
require_relative "../../support/delivery_route_helpers"

# Motivo "Va a otro reparto": quitar un pedido para que lo lleve otro reparto del mismo día.
class DeliveryRoutes::ReassignTest < ActiveSupport::TestCase
  include DeliveryRouteHelpers

  setup do
    setup_delivery_data
    @emilio = create_driver("Emilio")
    @orders = Array.new(12) { |i| create_order(create_customer("Cliente #{format('%02d', i)}", address: "Calle #{i} 100")) }
    @route1 = DeliveryRoutes::Create.call(date: @date, order_ids: @orders.map(&:id), user: @admin, driver: @driver).route
  end

  def editor(route = @route1)
    DeliveryRoutes::Editor.new(route, @admin)
  end

  def stop_for(order, route = @route1)
    route.active_stops.find_by!(order_id: order.id)
  end

  def tracked
    [money_snapshot, Order.order(:id).pluck(:id, :delivery_date, :updated_at), CustomerPayment.count, Obligation.count, OrderEvent.count]
  end

  test "split a route of 12 into two: 5 go back to unassigned and a new route for the same day takes them" do
    before = tracked
    moving = @orders.last(5)

    moving.each do |order|
      result = editor.remove(stop_for(order), removal_kind: "reassign")
      assert result.ok?, result.errors.inspect
    end

    assert_equal 7, @route1.active_stops.count
    assert_equal (1..7).to_a, @route1.active_stops.map(&:position)
    assert_equal moving.map(&:id).sort, DeliveryRoute.unassigned_orders_for(@date).pluck(:id).sort
    assert_equal @route1.unassigned_orders.pluck(:id).sort, moving.map(&:id).sort

    route2 = DeliveryRoutes::Create.call(date: @date, order_ids: moving.map(&:id), user: @admin, driver: @driver).route
    assert route2.persisted?
    assert_equal "Reparto 2", route2.label
    assert_equal moving.map(&:id).sort, route2.active_stops.pluck(:order_id).sort
    assert_empty DeliveryRoute.unassigned_orders_for(@date)
    assert_equal 7, @route1.active_stops.count
    assert_equal 5, @route1.removed_stops.count

    # No se tocó ningún pedido, pago, stock, cuenta corriente ni la fecha de entrega.
    assert_equal before, tracked
    assert(@orders.all? { |order| order.reload.delivery_date == @date })

    # Los dos repartos funcionan normalmente: el repartidor ve cada uno con sus paradas y entrega.
    assert_equal 7, DeliveryStop.visible.where(delivery_route: @route1).count
    assert_equal 5, DeliveryStop.visible.where(delivery_route: route2).count
    result = DeliveryRoutes::Deliveries.new(route2.active_stops.first, @driver).deliver
    assert result.ok?, result.errors.inspect
    result = DeliveryRoutes::Deliveries.new(@route1.active_stops.first, @driver).deliver
    assert result.ok?, result.errors.inspect
  end

  test "a reassigned order can go straight into another existing route and is recorded in the history" do
    route2 = DeliveryRoutes::Create.call(date: @date, order_ids: [], user: @admin, driver: @emilio).route
    order = @orders.first
    stop = stop_for(order)

    assert editor.remove(stop, removal_kind: "reassign").ok?
    stop.reload
    assert_equal ["reassign", @admin.id], [stop.removal_kind, stop.removed_by_id]
    assert_equal "Va a otro reparto", stop.removal_label
    event = @route1.events.last
    assert_equal ["stop_removed", "reassign"], [event.event_type, event.data["removal_kind"]]
    assert_match "va a otro reparto", event.summary
    assert_match order.number, event.summary

    result = editor(route2).add_orders([order.id])
    assert result.ok?, result.errors.inspect
    assert_equal [order.id], route2.active_stops.pluck(:order_id)
    assert_not DeliveryRoute.unassigned_orders_for(@date).exists?(id: order.id)
  end

  test "the other reasons keep leaving the order set aside, as before" do
    reasons = { "owners_deliver" => nil, "rescheduled" => nil, "other" => "Lo retira el cliente" }
    reasons.each_with_index do |(kind, reason), i|
      assert editor.remove(stop_for(@orders[i]), removal_kind: kind, reason: reason).ok?
    end
    assert_empty DeliveryRoute.unassigned_orders_for(@date)
    assert_equal 9, @route1.active_stops.count
  end

  test "no duplicate assignment: once in another route it cannot be added again or restored into the first" do
    order = @orders.first
    stop = stop_for(order)
    editor.remove(stop, removal_kind: "reassign")
    route2 = DeliveryRoutes::Create.call(date: @date, order_ids: [order.id], user: @admin, driver: @emilio).route
    route3 = DeliveryRoutes::Create.call(date: @date, order_ids: [], user: @admin, driver: @driver).route

    result = editor(route3).add_orders([order.id])
    assert_not result.ok?
    assert_match "ya está en #{route2.title}", result.errors.join

    result = editor.restore(stop)
    assert_not result.ok?
    assert_match "ya está en #{route2.title}", result.errors.join
    assert_equal 1, DeliveryStop.active.where(order_id: order.id).count
  end

  test "a reassigned order not yet placed can be restored to its original route" do
    stop = stop_for(@orders.first)
    editor.remove(stop, removal_kind: "reassign")
    assert editor.restore(stop).ok?
    assert_nil stop.reload.removal_kind
    assert_empty DeliveryRoute.unassigned_orders_for(@date)
  end

  test "manual stops cannot use the order-only reasons" do
    assert editor.add_manual(kind: "purchase", title: "Comprar cajas").ok?
    manual = @route1.active_stops.last
    result = editor.remove(manual, removal_kind: "reassign")
    assert_not result.ok?
    assert_match "solo para pedidos", result.errors.join
    assert_not manual.reload.removed?
  end

  test "existing restrictions apply: delivered stops, grouped stops and routes that already left" do
    delivered = stop_for(@orders[0])
    DeliveryRoutes::Deliveries.new(delivered, @driver).deliver
    assert_not editor.remove(delivered.reload, removal_kind: "reassign").ok?

    customer = @orders[1].customer
    extra = create_order(customer)
    assert editor.add_orders([extra.id]).ok?
    leader = stop_for(@orders[1])
    # El recorrido tiene una entrega registrada, así que se agrupa en otro recorrido limpio.
    clean = DeliveryRoutes::Create.call(date: @date, order_ids: [], user: @admin, driver: @emilio).route
    editor.transfer(leader, clean)
    editor.transfer(stop_for(extra), clean)
    leader = stop_for(@orders[1], clean)
    assert editor(clean).group([leader.id, stop_for(extra, clean).id]).ok?, "grouping failed"
    result = editor(clean).remove(leader.reload, removal_kind: "reassign")
    assert_not result.ok?
    assert_match "Desagrupá", result.errors.join

    @route1.update_column(:status, "in_progress")
    result = editor.remove(stop_for(@orders[5]), removal_kind: "reassign")
    assert_not result.ok?
    assert_match "ya no está en preparación", result.errors.join
  end

  test "an unknown reason is refused" do
    result = editor.remove(stop_for(@orders.first), removal_kind: "whatever")
    assert_not result.ok?
    assert_not stop_for(@orders.first).removed?
  end
end
