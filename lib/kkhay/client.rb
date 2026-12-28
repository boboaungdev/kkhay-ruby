# frozen_string_literal: true

require "net/http"
require "uri"
require "json"

module Kkhay
  class Client
    attr_reader :api_key, :base_url, :timeout

    # Initializes the K Khay Gateway Client
    #
    # @param api_key [String] Your gateway API key
    # @param base_url [String] Custom gateway URL (defaults to https://api.kkhay.com)
    # @param timeout [Integer] Timeout in seconds (defaults to 30)
    def initialize(api_key: nil, base_url: "https://api.kkhay.com", timeout: 30)
      @api_key = (api_key || Kkhay.configuration&.api_key).to_s.strip
      raise ArgumentError, "Kkhay::Client: A valid 'api_key' is required." if @api_key.empty?

      @base_url = (base_url || "https://api.kkhay.com").sub(%r{/+\z}, "")
      @timeout = timeout.to_i
    end

    # Creates a new crypto payment invoice
    #
    # @param params [Hash] Invoice parameters (:amount, :currency, :pay_network, :pay_token, etc.)
    # @return [Hash] Parsed response containing invoice details and hostedUrl
    def create_invoice(params)
      price = params[:price_amount] || params[:amount] || params["priceAmount"] || params["amount"]
      raise ArgumentError, "create_invoice: :amount or :price_amount must be greater than 0" if price.nil? || price.to_f <= 0

      currency = (params[:price_currency] || params[:currency] || params["priceCurrency"] || params["currency"] || "USD").to_s.strip.upcase

      payload = {
        amount: price.to_f,
        priceAmount: price.to_f,
        currency: currency,
        priceCurrency: currency,
      }

      invoice_type = params[:type] || params["type"]
      payload[:type] = invoice_type.to_s.strip.upcase if invoice_type && !invoice_type.to_s.strip.empty?

      network = params[:pay_network] || params[:network] || params["payNetwork"] || params["network"]
      payload[:payNetwork] = network.to_s.strip.downcase if network && !network.to_s.strip.empty?

      token = params[:pay_token] || params[:token] || params["payToken"] || params["token"]
      payload[:payToken] = token.to_s.strip.upcase if token && !token.to_s.strip.empty?

      order_id = params[:order_id] || params["orderId"]
      payload[:orderId] = order_id.to_s if order_id

      title = params[:title] || params["title"]
      payload[:title] = title.to_s if title

      description = params[:description] || params["description"]
      payload[:description] = description.to_s if description

      customer_name = params[:customer_name] || params["customerName"]
      payload[:customerName] = customer_name.to_s if customer_name

      customer_email = params[:customer_email] || params["customerEmail"]
      payload[:customerEmail] = customer_email.to_s if customer_email

      redirect_url = params[:redirect_url] || params[:return_url] || params["redirectUrl"] || params["returnUrl"]
      payload[:redirectUrl] = redirect_url.to_s if redirect_url

      cancel_url = params[:cancel_url] || params["cancelUrl"]
      payload[:cancelUrl] = cancel_url.to_s if cancel_url

      ipn_callback_url = params[:ipn_callback_url] || params[:callback_url] || params["ipnCallbackUrl"] || params["callbackUrl"]
      payload[:ipnCallbackUrl] = ipn_callback_url.to_s if ipn_callback_url

      metadata = params[:metadata] || params["metadata"]
      payload[:metadata] = metadata if metadata

      request("/v1/gateway/invoices", method: :post, body: payload)
    end

    # Retrieves an invoice by UUID
    #
    # @param invoice_id [String] The unique invoice ID
    # @return [Hash] Invoice details and blockchain confirmations
    def get_invoice(invoice_id)
      raise ArgumentError, "get_invoice: invoice_id is required" if invoice_id.to_s.strip.empty?

      request("/v1/gateway/invoices/#{URI.encode_www_form_component(invoice_id.to_s.strip)}", method: :get)
    end

    # Lists and paginates gateway invoices
    #
    # @param query [Hash] Filtering and pagination options (:page, :limit, :status, :type, :search)
    # @return [Hash] Paginated invoice records
    def list_invoices(query = {})
      query_params = {}
      query_params["page"] = query[:page] || query["page"] if query[:page] || query["page"]
      query_params["limit"] = query[:limit] || query["limit"] if query[:limit] || query["limit"]
      query_params["status"] = query[:status] || query["status"] if query[:status] || query["status"]
      query_params["type"] = query[:type] || query["type"] if query[:type] || query["type"]
      query_params["search"] = query[:search] || query["search"] if query[:search] || query["search"]

      query_str = query_params.empty? ? "" : "?#{URI.encode_www_form(query_params)}"
      request("/v1/gateway/invoices#{query_str}", method: :get)
    end

    # Checks the health of the gateway
    def check_health
      request("/health", method: :get)
    end

    private

    def build_url(path)
      clean = path.start_with?("/") ? path : "/#{path}"
      if @base_url.end_with?("/api") || @base_url.include?("api.")
        "#{@base_url}#{clean}"
      else
        "#{@base_url}/api#{clean}"
      end
    end

    def request(path, method: :get, body: nil)
      uri = URI.parse(build_url(path))
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = (uri.scheme == "https")
      http.read_timeout = @timeout
      http.open_timeout = @timeout

      req = case method
            when :post then Net::HTTP::Post.new(uri.request_uri)
            else Net::HTTP::Get.new(uri.request_uri)
            end

      req["Accept"] = "application/json"
      req["x-api-key"] = @api_key
      req["User-Agent"] = "kkhay-ruby/#{Kkhay::VERSION}"

      if body
        req["Content-Type"] = "application/json"
        req.body = JSON.generate(body)
      end

      response = http.request(req)
      parsed = JSON.parse(response.body, symbolize_names: true) rescue {}

      status_code = response.code.to_i
      if status_code >= 400
        msg = parsed[:message] || parsed[:error] || "HTTP #{status_code} Error"
        retry_after = parse_retry_after(response, parsed)
        raise ApiError.new(status_code, msg, parsed[:code], parsed[:details], retry_after: retry_after)
      end

      parsed
    rescue Net::OpenTimeout, Net::ReadTimeout
      raise ApiError.new(408, "Request timed out after #{@timeout}s")
    rescue ApiError
      raise
    rescue StandardError => e
      raise ApiError.new(500, "Network error: #{e.message}")
    end

    def parse_retry_after(response, parsed)
      header_val = response["Retry-After"]
      if header_val && header_val.to_s.strip =~ /\A\d+\z/
        num = header_val.to_s.strip.to_i
        return num if num.positive?
      end

      body_val = parsed[:retryAfter]
      if body_val.is_a?(Integer) && body_val.positive?
        return body_val
      end

      nil
    end
  end
end
