# K Khay Ruby Gem 💎

[![Gem Version](https://badge.fury.io/rb/kkhay.svg)](https://badge.fury.io/rb/kkhay)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Ruby](https://img.shields.io/badge/Ruby-%3E%3D3.0.0-red.svg)](https://www.ruby-lang.org/)
[![CI Status](https://img.shields.io/github/actions/workflow/status/boboaungdev/kkhay-ruby/ci.yml?branch=main&label=CI)](https://github.com/boboaungdev/kkhay-ruby/actions)

Official Ruby gem for the **[K Khay Gateway](https://kkhay.com)** — the sovereign cryptocurrency payment gateway.

Accept sovereign, non-custodial crypto payments (**USDT, USDC, BTC, ETH, SOL, TON, BNB, TRX, DOGE, XRP, LTC** across **190+ blockchain networks**) directly in **Ruby on Rails**, Sinatra, Hanami, or standalone Ruby backends with **zero external dependencies**.

---

## 🌟 Highlights

* **Zero External Dependencies**: Built strictly using Ruby's standard library (`net/http`, `openssl`, `json`, `uri`).
* **190+ Blockchain Networks**: Native support for EVM chains (BNB Chain, Polygon, Arbitrum, Base, Ethereum), Solana, TON, Tron, Bitcoin, XRPL, Dogecoin, and Litecoin.
* **Database Enum Alignment**: Strictly aligned with gateway invoice states (`WAITING`, `PAID`, `EXPIRED`, `CANCELED`).
* **Timing-Safe HMAC Verification**: Built-in webhook signature validation preventing timing attacks.
* **Rails Ready**: Seamless integration with Rails initializers and ActiveSupport.

---

## 📦 Installation

Add to your application's `Gemfile`:

```ruby
gem "kkhay"
```

And execute:

```bash
bundle install
```

Or install it directly via `gem`:

```bash
gem install kkhay
```

---

## ⚡ Quick Start

### 1. Global Rails Initializer (`config/initializers/kkhay.rb`)

```ruby
Kkhay.configure do |config|
  config.api_key = ENV["KKHAY_API_KEY"]
  # config.base_url = "https://api.kkhay.com" # default
  # config.timeout = 30 # default in seconds
end
```

### 2. Create an Invoice

```ruby
client = Kkhay.client

# Dynamic multi-currency checkout:
response = client.create_invoice(
  amount: 49.99,
  currency: "USD",
  order_id: "ORDER-7721",
  title: "Pro Membership",
  customer_email: "buyer@example.com",
  redirect_url: "https://myshop.com/orders/success",
  cancel_url: "https://myshop.com/cart"
)

invoice = response[:invoice]
puts "Invoice ID: #{invoice[:id]}"
puts "Hosted Checkout URL: #{invoice[:hostedUrl]}"
```

Or create an invoice locked to a specific cryptocurrency and chain:

```ruby
response = client.create_invoice(
  amount: 50.00,
  currency: "USD",
  pay_network: "solana",
  pay_token: "USDC",
  order_id: "ORDER-7722"
)
```

### 3. Check Invoice Status

```ruby
data = client.get_invoice("inv_9f81a7b2")
status = data[:invoice][:status]

case status
when Kkhay::Status::PAID
  puts "Payment confirmed on-chain!"
when Kkhay::Status::WAITING
  puts "Waiting for customer payment..."
when Kkhay::Status::EXPIRED
  puts "Invoice expired."
when Kkhay::Status::CANCELED
  puts "Invoice canceled."
end
```

---

## 🔐 Webhook / IPN Verification (Rails Controller)

Verify incoming webhook requests from K Khay Gateway with timing-safe HMAC-SHA256 signatures:

```ruby
# app/controllers/kkhay_webhooks_controller.rb
class KkhayWebhooksController < ApplicationController
  skip_before_action :verify_authenticity_token

  def create
    payload = request.raw_post
    signature = request.headers["x-kkhay-signature"]
    secret = ENV["KKHAY_WEBHOOK_SECRET"]

    event = Kkhay::Webhook.parse_event(payload, signature, secret)

    case event[:event]
    when "invoice.paid"
      order = Order.find_by(id: event.dig(:data, :orderId))
      order&.update!(
        status: "paid",
        tx_hash: event.dig(:data, :txHash),
        amount_paid: event.dig(:data, :amountPaid)
      )
    when "invoice.expired"
      order = Order.find_by(id: event.dig(:data, :orderId))
      order&.update!(status: "expired")
    end

    head :ok
  rescue Kkhay::SignatureVerificationError => e
    render json: { error: e.message }, status: :bad_request
  end
end
```

---

## 🌐 Supported Cryptocurrencies & Networks

Supports 190+ blockchain networks and 500+ cryptocurrencies:

| Ecosystem | Networks | Supported Assets |
| :--- | :--- | :--- |
| **BNB Smart Chain** | BSC Mainnet, BSC Testnet | USDT, USDC, BNB, and BEP-20 tokens |
| **Polygon** | Polygon PoS, Amoy Testnet | USDT, USDC, POL, and ERC-20 tokens |
| **Arbitrum** | Arbitrum One, Nova, Sepolia | USDT, USDC, ETH, ARB |
| **Base** | Base Mainnet, Base Sepolia | USDC, ETH, and Base tokens |
| **Ethereum** | Ethereum Mainnet, Sepolia | USDT, USDC, ETH, and ERC-20 tokens |
| **Solana** | Solana Mainnet, Devnet | SOL, USDT, USDC, and SPL tokens |
| **TON** | TON Mainnet, Testnet | TON, USDT, and Jettons |
| **Tron** | Tron Mainnet, Shasta | TRX, USDT (TRC-20), USDC |
| **Bitcoin** | Bitcoin Mainnet, Testnet | BTC |
| **XRPL** | XRP Ledger Mainnet, Testnet | XRP |
| **Dogecoin** | Dogecoin Mainnet | DOGE |
| **Litecoin** | Litecoin Mainnet | LTC |

---

## ⚙️ Configuration Reference

| Option | Type | Default | Description |
| :--- | :--- | :--- | :--- |
| `api_key` | `String` | **Required** | Your K Khay Gateway API Key. |
| `base_url` | `String` | `"https://api.kkhay.com"` | Base Gateway API URL. |
| `timeout` | `Integer` | `30` | Request timeout in seconds. |

---

## 📄 License

MIT © [K Khay](https://kkhay.com)
