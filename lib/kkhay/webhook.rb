# frozen_string_literal: true

require "openssl"
require "json"

module Kkhay
  module Webhook
    EVENT_PAYMENT_PAID       = "payment.paid"
    EVENT_PAYMENT_FINISHED   = "payment.finished"
    EVENT_PAYMENT_CONFIRMING = "payment.confirming"
    EVENT_PAYMENT_FAILED     = "payment.failed"
    EVENT_INVOICE_CANCELED   = "invoice.canceled"

    class << self
      # Verifies the cryptographic HMAC-SHA256 signature sent with incoming K Khay IPN webhooks.
      #
      # @param payload [String, Hash] The raw request body or hash
      # @param signature [String] The x-kkhay-signature header value
      # @param secret [String] Your gateway Webhook/IPN Secret Key
      # @return [Boolean] true if signature matches
      def verify_signature(payload, signature, secret)
        return false if signature.nil? || secret.nil?

        clean_sig = signature.to_s.strip.downcase
        clean_secret = secret.to_s.strip
        return false if clean_sig.empty? || clean_secret.empty?

        raw_body = payload.is_a?(String) ? payload : JSON.generate(payload)
        expected = OpenSSL::HMAC.hexdigest("SHA256", clean_secret, raw_body)

        secure_compare(expected, clean_sig)
      rescue StandardError
        false
      end

      # Validates and parses incoming webhook payload into a Ruby Hash with symbolize_names.
      #
      # @param raw_body [String] The raw request body
      # @param signature [String] The x-kkhay-signature header value
      # @param secret [String] Your gateway Webhook/IPN Secret Key
      # @return [Hash] Parsed webhook payload
      # @raise [SignatureVerificationError] if signature is invalid
      def parse_event(raw_body, signature, secret)
        unless verify_signature(raw_body, signature, secret)
          raise SignatureVerificationError, "Invalid K Khay webhook signature: Request rejected."
        end

        JSON.parse(raw_body, symbolize_names: true)
      rescue JSON::ParserError => e
        raise ArgumentError, "Failed to parse webhook JSON payload: #{e.message}"
      end

      private

      def secure_compare(a, b)
        if OpenSSL.respond_to?(:fixed_length_secure_compare)
          return false unless a.bytesize == b.bytesize

          OpenSSL.fixed_length_secure_compare(a, b)
        else
          return false unless a.bytesize == b.bytesize

          l = a.unpack("C*")
          r = b.unpack("C*")
          res = 0
          l.each_with_index do |byte, i|
            res |= byte ^ r[i]
          end
          res.zero?
        end
      end
    end
  end
end
