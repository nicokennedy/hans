require "test_helper"
require_relative "../../support/delivery_route_helpers"

# Interfaz del motivo "Va a otro reparto" y su efecto en la vista del repartidor.
class Admin::DeliveryRoutesReassignTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include DeliveryRouteHelpers

  setup do
    setup_delivery_data
    @today = Date.current
    @orders = %w[Kersen Honey Guillito].map { |n| create_order(create_customer(n, address: "#{n} 100"), date: @today) }
    @route = DeliveryRoutes::Create.call(date: @today, order_ids: @orders.map(&:id), user: @admin, driver: @driver).route
  end

  test "remove with 'Va a otro reparto', see it unassigned, create the second route and check the driver view" do
    before = money_snapshot
    sign_in @admin
    get admin_delivery_route_path(@route)
    assert_select "input[type=radio][name=removal_kind][value=reassign]", 3
    assert_select "label", text: "Va a otro reparto"

    stop = @route.active_stops.find_by!(order_id: @orders.last.id)
    patch remove_admin_delivery_route_stop_path(@route, stop), params: { removal_kind: "reassign" }
    assert_redirected_to admin_delivery_route_path(@route)
    assert_match "Pedidos del día sin asignar", flash[:notice]
    follow_redirect!
    assert_match "Pedidos del día sin asignar · 1", response.body
    assert_select "input[type=checkbox][name='order_ids[]'][value='#{@orders.last.id}']"
    assert_match "Sin asignar: falta sumarlo a un reparto", response.body

    get admin_delivery_routes_path(date: @today.iso8601)
    assert_match "Pedidos sin asignar · 1", response.body

    post admin_delivery_routes_path, params: { date: @today.iso8601, order_ids: [@orders.last.id], driver_id: @driver.id }
    route2 = DeliveryRoute.where(date: @today, driver: @driver).where.not(id: @route.id).sole
    assert_equal [@orders.last.id], route2.active_stops.pluck(:order_id)

    get admin_delivery_route_path(@route)
    assert_match "Pedidos del día sin asignar · 0", response.body
    assert_match "Ahora en #{route2.title}", response.body
    assert_equal before, money_snapshot

    sign_out @admin
    sign_in @driver
    get reparto_root_path
    assert_match "Hoy tenés <strong>2 repartos</strong>", response.body
    assert_select "a[href=?]", reparto_route_path(@route), text: /2 paradas/
    assert_select "a[href=?]", reparto_route_path(route2), text: /1 parada/
    get reparto_route_stops_path(@route)
    assert_no_match "Guillito", response.body
    get reparto_route_stops_path(route2)
    assert_match "Guillito", response.body
  end

  test "manual stops do not offer 'Va a otro reparto' and 'Otro motivo' still sets the order aside" do
    DeliveryRoutes::Editor.new(@route, @admin).add_manual(kind: "purchase", title: "Comprar cajas")
    manual = @route.active_stops.last
    sign_in @admin
    get admin_delivery_route_path(@route)
    assert_select "#remove-#{manual.id}-reassign", 0
    assert_select "#remove-#{manual.id}-other", 1

    stop = @route.active_stops.find_by!(order_id: @orders.first.id)
    patch remove_admin_delivery_route_stop_path(@route, stop), params: { removal_kind: "other", removal_reason: "Lo retira" }
    follow_redirect!
    assert_match "Pedidos del día sin asignar · 0", response.body
  end
end
