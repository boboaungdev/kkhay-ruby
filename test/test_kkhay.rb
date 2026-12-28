# frozen_string_literal: true

require "minitest/autorun"
require "openssl"
require "json"
require "stringio"
require_relative "../lib/kkhay"

class KkhayTest < Minitest::Test
  def setup
    Kkhay.reset_configuration!
  end

  def test_configuration
    Kkhay.configure do |config|
      config.api_key = "kkhay_live_test_123"
    end

    assert_equal "1.0.5", Kkhay::VERSION
    assert_equal "payment.paid", Kkhay::Webhook::EVENT_PAYMENT_PAID
    assert_equal "payment.finished", Kkhay::Webhook::EVENT_PAYMENT_FINISHED
    assert_equal "payment.confirming", Kkhay::Webhook::EVENT_PAYMENT_CONFIRMING
    assert_equal "payment.failed", Kkhay::Webhook::EVENT_PAYMENT_FAILED
    assert_equal "invoice.canceled", Kkhay::Webhook::EVENT_INVOICE_CANCELED

    assert_equal "kkhay_live_test_123", Kkhay.configuration.api_key
    assert_equal "https://api.kkhay.com", Kkhay.configuration.base_url

    client = Kkhay.client
    assert_equal "kkhay_live_test_123", client.api_key
  end

  def test_client_validation
    assert_raises(ArgumentError) do
      Kkhay::Client.new(api_key: "")
    end
  end

  def test_status_constants
    assert_equal "WAITING", Kkhay::Status::WAITING
    assert_equal "PAID", Kkhay::Status::PAID
    assert_equal "EXPIRED", Kkhay::Status::EXPIRED
    assert_equal "CANCELED", Kkhay::Status::CANCELED

    assert Kkhay::Status.valid?("WAITING")
    assert Kkhay::Status.valid?("waiting")
    assert Kkhay::Status.valid?("PAID")
    assert Kkhay::Status.valid?("EXPIRED")
    assert Kkhay::Status.valid?("CANCELED")
    refute Kkhay::Status.valid?("INVALID_STATUS")
  end

  def test_webhook_verification
    secret = "whsec_test_secret_123"
    payload = JSON.generate({
      event: Kkhay::Webhook::EVENT_PAYMENT_PAID,
      invoice_id: "inv_123",
      gateway_id: "gw_123",
      pay_amount: "50.00",
      pay_token: "USDC",
      pay_network: "base"
    })

    signature = OpenSSL::HMAC.hexdigest("SHA256", secret, payload)

    assert Kkhay::Webhook.verify_signature(payload, signature, secret)
    assert Kkhay::Webhook.verify_signature(payload, "  #{signature}  \n", secret)
    assert Kkhay::Webhook.verify_signature(payload, signature.upcase, secret)
    refute Kkhay::Webhook.verify_signature(payload + "tampered", signature, secret)
    refute Kkhay::Webhook.verify_signature(payload, signature, "wrong_secret")
    refute Kkhay::Webhook.verify_signature(payload, nil, secret)
    refute Kkhay::Webhook.verify_signature(payload, "", secret)
    refute Kkhay::Webhook.verify_signature(payload, "   ", secret)
    refute Kkhay::Webhook.verify_signature(payload, signature, "")
    refute Kkhay::Webhook.verify_signature(payload, signature, "   ")
    refute Kkhay::Webhook.verify_signature(payload, signature, nil)
  end

  def test_parse_event
    secret = "whsec_secret"
    payload = JSON.generate({
      event: Kkhay::Webhook::EVENT_PAYMENT_PAID,
      invoice_id: "inv_abc",
      status: "PAID"
    })
    signature = OpenSSL::HMAC.hexdigest("SHA256", secret, payload)

    event = Kkhay::Webhook.parse_event(payload, signature, secret)
    assert_equal "payment.paid", event[:event]
    assert_equal "inv_abc", event[:invoice_id]
    assert_equal "PAID", event[:status]

    finished_payload = JSON.generate({
      event: Kkhay::Webhook::EVENT_PAYMENT_FINISHED,
      invoice_id: "inv_fin",
      status: "PAID"
    })
    finished_sig = OpenSSL::HMAC.hexdigest("SHA256", secret, finished_payload)
    finished_event = Kkhay::Webhook.parse_event(finished_payload, finished_sig, secret)
    assert_equal "payment.finished", finished_event[:event]

    assert_raises(Kkhay::SignatureVerificationError) do
      Kkhay::Webhook.parse_event(payload, "invalid_sig", secret)
    end
  end

  def test_create_invoice_validation
    client = Kkhay::Client.new(api_key: "test_key")

    assert_raises(ArgumentError) do
      client.create_invoice(amount: 0)
    end

    assert_raises(ArgumentError) do
      client.create_invoice(amount: -10)
    end
  end

  def test_create_invoice_mock_request
    client = Kkhay::Client.new(api_key: "test_pk_123")
    captured_req = nil

    fake_response = Net::HTTPSuccess.new("1.1", "200", "OK")
    response_body = JSON.generate({
      ok: true,
      invoice: {
        id: "inv_001",
        gatewayId: "gw_123",
        amount: 25.0,
        currency: "USD",
        status: "WAITING",
        hostedUrl: "https://kkhay.com/gateway/invoice/inv_001"
      }
    })
    fake_response.instance_variable_set(:@read, true)
    def fake_response.body; @fake_body; end
    fake_response.instance_variable_set(:@fake_body, response_body)

    Net::HTTP.stub(:new, ->(host, port) {
      http = Object.new
      http.define_singleton_method(:use_ssl=) { |_| }
      http.define_singleton_method(:read_timeout=) { |_| }
      http.define_singleton_method(:open_timeout=) { |_| }
      http.define_singleton_method(:request) do |req|
        captured_req = req
        fake_response
      end
      http
    }) do
      res = client.create_invoice(
        amount: 25.0,
        currency: "usd",
        pay_network: "BASE",
        pay_token: "usdc",
        type: "payment",
        order_id: "ORDER-101"
      )

      assert_equal true, res[:ok]
      assert_equal "inv_001", res[:invoice][:id]
      assert_equal "WAITING", res[:invoice][:status]

      assert_equal "/v1/gateway/invoices", captured_req.path
      assert_equal "test_pk_123", captured_req["x-api-key"]
      assert_equal "kkhay-ruby/#{Kkhay::VERSION}", captured_req["User-Agent"]

      parsed_body = JSON.parse(captured_req.body)
      assert_equal 25.0, parsed_body["amount"]
      assert_equal "USD", parsed_body["currency"]
      assert_equal "PAYMENT", parsed_body["type"]
      assert_equal "base", parsed_body["payNetwork"]
      assert_equal "USDC", parsed_body["payToken"]
      assert_equal "ORDER-101", parsed_body["orderId"]
    end
  end

  def test_get_invoice_mock_request
    client = Kkhay::Client.new(api_key: "test_pk_123")
    captured_req = nil

    fake_response = Net::HTTPSuccess.new("1.1", "200", "OK")
    response_body = JSON.generate({
      ok: true,
      invoice: {
        id: "inv_789",
        gatewayId: "gw_123",
        status: "PAID"
      }
    })
    fake_response.instance_variable_set(:@read, true)
    def fake_response.body; @fake_body; end
    fake_response.instance_variable_set(:@fake_body, response_body)

    Net::HTTP.stub(:new, ->(_host, _port) {
      http = Object.new
      http.define_singleton_method(:use_ssl=) { |_| }
      http.define_singleton_method(:read_timeout=) { |_| }
      http.define_singleton_method(:open_timeout=) { |_| }
      http.define_singleton_method(:request) do |req|
        captured_req = req
        fake_response
      end
      http
    }) do
      res = client.get_invoice("inv_789")
      assert_equal true, res[:ok]
      assert_equal "PAID", res[:invoice][:status]
      assert_equal "/v1/gateway/invoices/inv_789", captured_req.path
    end
  end

  def test_check_health_mock_request
    client = Kkhay::Client.new(api_key: "test_pk_123")
    captured_req = nil

    fake_response = Net::HTTPSuccess.new("1.1", "200", "OK")
    fake_response.instance_variable_set(:@read, true)
    def fake_response.body; JSON.generate({ status: "ok" }); end

    Net::HTTP.stub(:new, ->(_host, _port) {
      http = Object.new
      http.define_singleton_method(:use_ssl=) { |_| }
      http.define_singleton_method(:read_timeout=) { |_| }
      http.define_singleton_method(:open_timeout=) { |_| }
      http.define_singleton_method(:request) do |req|
        captured_req = req
        fake_response
      end
      http
    }) do
      res = client.check_health
      assert_equal "ok", res[:status]
      assert_equal "/health", captured_req.path
    end
  end

  def test_list_invoices_mock_request
    client = Kkhay::Client.new(api_key: "test_pk_123")
    captured_req = nil

    fake_response = Net::HTTPSuccess.new("1.1", "200", "OK")
    fake_response.instance_variable_set(:@read, true)
    def fake_response.body; JSON.generate({ ok: true, items: [], totalCount: 0 }); end

    Net::HTTP.stub(:new, ->(_host, _port) {
      http = Object.new
      http.define_singleton_method(:use_ssl=) { |_| }
      http.define_singleton_method(:read_timeout=) { |_| }
      http.define_singleton_method(:open_timeout=) { |_| }
      http.define_singleton_method(:request) do |req|
        captured_req = req
        fake_response
      end
      http
    }) do
      res = client.list_invoices(page: 2, limit: 10, status: "PAID", type: "PAYMENT", search: "ORD-1")
      assert_equal true, res[:ok]
      assert_equal "/v1/gateway/invoices?page=2&limit=10&status=PAID&type=PAYMENT&search=ORD-1", captured_req.path
    end
  end

  def test_rate_limit_retry_after_mock_request
    client = Kkhay::Client.new(api_key: "test_pk_123")

    fake_response = Net::HTTPTooManyRequests.new("1.1", "429", "Too Many Requests")
    fake_response["Retry-After"] = "45"
    fake_response.instance_variable_set(:@read, true)
    def fake_response.body; JSON.generate({ error: "Rate limited", retryAfter: 30 }); end

    Net::HTTP.stub(:new, ->(_host, _port) {
      http = Object.new
      http.define_singleton_method(:use_ssl=) { |_| }
      http.define_singleton_method(:read_timeout=) { |_| }
      http.define_singleton_method(:open_timeout=) { |_| }
      http.define_singleton_method(:request) { |_req| fake_response }
      http
    }) do
      err = assert_raises(Kkhay::ApiError) do
        client.get_invoice("inv_rate_limited")
      end
      assert_equal 429, err.status
      assert_equal 45, err.retry_after
    end
  end
end
