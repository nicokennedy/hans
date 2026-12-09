require "test_helper"
require "rake"
require_relative "../support/delivery_route_helpers"

# Corrección de soporte: paradas quitadas con "Otro motivo" que en realidad iban a otro reparto.
class DeliveryStopsTaskTest < ActiveSupport::TestCase
  include DeliveryRouteHelpers

  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?("delivery_stops:mark_reassign")
    setup_delivery_data
    @orders = Array.new(3) { |i| create_order(create_customer("Cliente #{i}", address: "Calle #{i}")) }
    @route = DeliveryRoutes::Create.call(date: @date, order_ids: @orders.map(&:id), user: @admin, driver: @driver).route
    @editor = DeliveryRoutes::Editor.new(@route, @admin)
    @other = @route.active_stops.find_by!(order_id: @orders[0].id)
    @owners = @route.active_stops.find_by!(order_id: @orders[1].id)
    @editor.remove(@other, removal_kind: "other", reason: "Lo lleva el otro reparto")
    @editor.remove(@owners, removal_kind: "owners_deliver")
  end

  def run_task(name, arg)
    task = Rake::Task[name]
    task.reenable
    capture_io { task.invoke(arg) }.first
  end

  test "the listing is read-only and shows today's removed stops" do
    out = nil
    assert_no_difference -> { DeliveryEvent.count } do
      out = run_task("delivery_stops:removed_on", Date.current.iso8601)
    end
    assert_match "parada=#{@other.id}", out
    assert_match "Otro motivo: Lo lleva el otro reparto", out
    assert_match "apartado", out
  end

  test "without CONFIRM it only simulates" do
    out = run_task("delivery_stops:mark_reassign", @other.id.to_s)
    assert_match "SIMULACIÓN", out
    assert_equal "other", @other.reload.removal_kind
    assert_empty DeliveryRoute.unassigned_orders_for(@date)
  end

  test "with CONFIRM it changes only the listed 'other' stops and records it" do
    before = money_snapshot
    ENV["CONFIRM"] = "yes"
    run_task("delivery_stops:mark_reassign", @other.id.to_s)
    assert_equal "reassign", @other.reload.removal_kind
    assert_equal "Lo lleva el otro reparto", @other.removal_reason
    assert_equal "owners_deliver", @owners.reload.removal_kind
    assert_equal [@orders[0].id], DeliveryRoute.unassigned_orders_for(@date).pluck(:id)
    assert_equal "stop_removal_corrected", @route.events.last.event_type
    assert_equal before, money_snapshot
  ensure
    ENV.delete("CONFIRM")
  end

  test "it refuses the whole batch when a stop is not an 'other' removal" do
    ENV["CONFIRM"] = "yes"
    out = run_task("delivery_stops:mark_reassign", "#{@other.id} #{@owners.id}")
    assert_match "No se cambió nada", out
    assert_equal "other", @other.reload.removal_kind
    assert_equal "owners_deliver", @owners.reload.removal_kind
  ensure
    ENV.delete("CONFIRM")
  end
end
