# frozen_string_literal: true

module Kkhay
  class Error < StandardError; end

  class ApiError < Error
    attr_reader :status, :code, :details, :retry_after

    def initialize(status, message, code = nil, details = nil, retry_after: nil)
      @status = status
      @code = code
      @details = details
      @retry_after = retry_after
      super("Kkhay::ApiError [HTTP #{status}]: #{message}")
    end
  end

  class SignatureVerificationError < Error; end
end

