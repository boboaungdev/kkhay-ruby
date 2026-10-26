# frozen_string_literal: true

module Kkhay
  module Status
    WAITING  = "WAITING"
    PAID     = "PAID"
    EXPIRED  = "EXPIRED"
    CANCELED = "CANCELED"

    ALL = [WAITING, PAID, EXPIRED, CANCELED].freeze

    def self.valid?(status)
      ALL.include?(status.to_s.upcase)
    end
  end
end

