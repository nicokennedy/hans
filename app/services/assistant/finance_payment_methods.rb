module Assistant
  # Claves de medio de pago de gastos y compras que entiende Proposals::FinancePayment.
  module FinancePaymentMethods
    KEYS = Proposals::FinancePayment::METHODS.keys.freeze
  end
end
