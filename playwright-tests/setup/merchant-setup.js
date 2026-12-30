// @ts-check
"use strict";

/**
 * Merchant provisioning for the live test tier (plain Node.js, no Playwright).
 *
 * setupAllCredentials() is called once per run by the `live-setup` project
 * (setup/credentials.setup.ts) when no valid credentials file exists. It
 * creates a fresh Hyperswitch merchant account and API key, then for each
 * connector found in creds.json:
 *   1. Creates a dedicated business profile
 *   2. Creates a merchant connector account (MCA) on that profile
 *
 * Returns { publishableKey, secretKey, merchantId, connectorProfileIds } and
 * writes it to the credentials file (see credentialsPath()), which the
 * `credentials` fixture reads in every worker.
 *
 * creds.json format (mirrors juspay/hyperswitch backend test convention):
 * {
 *   "stripe": {
 *     "connector_account_details": { "auth_type": "HeaderKey", "api_key": "sk_test_..." }
 *   },
 *   "adyen": {
 *     "connector_1": {
 *       "connector_account_details": { "auth_type": "SignatureKey", "api_key": "...", ... }
 *     }
 *   }
 * }
 */

const fs = require("fs");
const path = require("path");

// ---------------------------------------------------------------------------
// Per-process cache. Node caches modules, so a second setupAllCredentials()
// call in the same process returns the merchant created by the first one
// instead of provisioning another.
// ---------------------------------------------------------------------------
/** @type {{ publishableKey: string, secretKey: string, merchantId: string, connectorProfileIds: Record<string, string> } | null} */
let _credentialsCache = null;

// ---------------------------------------------------------------------------
// Connector type overrides.
//
// Most connectors are "payment_processor", but some are not:
//   - netcetera: a 3DS authentication server (connector_type: "three_ds_server")
//
// Any connector not listed here defaults to "payment_processor".
// ---------------------------------------------------------------------------
const CONNECTOR_TYPE_MAP = {
  netcetera: "authentication_processor",
};

// ---------------------------------------------------------------------------
// Maps a connector name to the key used in connectorProfileIds.
//
// Most connectors use their own name as the key, but some payment methods
// (like Interac) are provided by multiple sub-connectors (loonie, gigadat)
// that share a single business profile.  The test looks up the profile via
// connectorEnum.INTERAC which maps to the key "interac", so both sub-connectors
// must store their shared profile_id under "interac".
// ---------------------------------------------------------------------------
const PROFILE_KEY_MAP = {
  loonio: "interac",
  gigadat: "interac",
  // Netcetera is an authentication_processor that must share the same
  // business profile as cybersource (the payment_processor). Adding both
  // connectors to the same profile allows 3DS authentication to work.
  netcetera: "cybersource",
};

// ---------------------------------------------------------------------------
// Connectors that require authentication_connector_details to be set on the
// business profile AFTER both the payment processor and auth processor MCAs
// have been created.
//
// Key   = profile key (as stored in connectorProfileIds)
// Value = connector name to register as the authentication_connector
// ---------------------------------------------------------------------------
const AUTH_CONNECTOR_FOR_PROFILE = {
  cybersource: "netcetera",
};

// ---------------------------------------------------------------------------
// Extra MCAs added to another connector's business profile, after every
// connector has its own profile.
//
// Key   = profile key (as stored in connectorProfileIds)
// Value = [{ connector, paymentMethods }] — `connector` is read from creds.json,
//         `paymentMethods` replaces its CONNECTOR_PAYMENT_METHODS entry so the
//         extra MCA only offers what the profile's tests need.
//
// truelayer + paypal: popups.spec.ts pays with PayPal (redirect flow), cancels
// on PayPal's page, then pays with TrueLayer (Pay by Bank) on the same payment,
// so both must be on one profile.
// ---------------------------------------------------------------------------
const EXTRA_CONNECTORS_FOR_PROFILE = {
  truelayer: [
    {
      connector: "paypal",
      paymentMethods: [
        {
          payment_method: "wallet",
          payment_method_types: [
            {
              payment_method_type: "paypal",
              payment_experience: "redirect_to_url",
              minimum_amount: 1,
              maximum_amount: 99999999,
              recurring_enabled: false,
              installment_payment_enabled: false,
            },
          ],
        },
      ],
    },
  ],
};

// Connectors whose profile allows another attempt on a failed payment. TrueLayer:
// cancelling PayPal leaves the payment `failed`, and without this the router
// refuses the Pay by Bank attempt that popups.spec.ts makes next (IR_16).
const MANUAL_RETRY_PROFILES = ["truelayer"];

// ---------------------------------------------------------------------------
// Whitelist of connectors actually used by the web SDK e2e tests.
//
// The shared backend creds.json may contain 60+ connectors, but the web SDK
// suite only exercises the ones listed below.  Filtering here avoids
// creating unnecessary business profiles and MCAs on every test run.
// ---------------------------------------------------------------------------
const REQUIRED_CONNECTORS = [
  "stripe",
  "adyen",
  "fiuu",
  "klarna",
  "cybersource",
  "trustpay",
  "bankofamerica",
  "netcetera",
  "redsys",
  "juspay",
  "mifinity",
  "cryptopay",
  "cashtocode",
  "loonio",
  "gigadat",
  "trustly",
  "truelayer",
];

// ---------------------------------------------------------------------------
// Payment methods enabled per connector.
//
// "default" applies to every card-based processor not listed explicitly below.
//
// Connector-specific overrides are needed when:
//   - The payment method type is not "card" (wallets, crypto, voucher, redirect)
//   - A specific card network not in the default list must be enabled
//     (e.g. CartesBancaires for Cybersource cobadge tests)
//   - Both card AND non-card methods must be enabled (e.g. TrustPay)
//
// Test-file-level differences (currency, authentication_type,
// setup_future_usage, connector routing) are set on the payment body at
// runtime — they do NOT require a different MCA or merchant.
// ---------------------------------------------------------------------------
const CONNECTOR_PAYMENT_METHODS = {
  // ── Card processors (default) ───────────────────────────────────────────
  // Covers: netcetera, redsys, bankofamerica, juspay
  // recurring_enabled: true  → supports mandate / setup_future_usage flows
  default: [
    {
      payment_method: "card",
      payment_method_types: [
        {
          payment_method_type: "credit",
          card_networks: [
            "Visa",
            "Mastercard",
            "AmericanExpress",
            "UnionPay",
            "DinersClub",
          ],
          minimum_amount: 100,
          maximum_amount: 99999999,
          recurring_enabled: true,
          installment_payment_enabled: false,
        },
        {
          payment_method_type: "debit",
          card_networks: ["Visa", "Mastercard"],
          minimum_amount: 100,
          maximum_amount: 99999999,
          recurring_enabled: true,
          installment_payment_enabled: false,
        },
      ],
    },
  ],

  // ── Stripe ──────────────────────────────────────────────────────────────
  // Card coverage + Bancontact redirect + pay_later (Klarna, Affirm, Afterpay /
  // Clearpay) + SEPA direct debit, all via Stripe. The Stripe test account must
  // have each method enabled, or its confirm fails.
  stripe: [
    {
      payment_method: "card",
      payment_method_types: [
        {
          payment_method_type: "credit",
          card_networks: [
            "Visa",
            "Mastercard",
            "AmericanExpress",
            "UnionPay",
            "DinersClub",
          ],
          minimum_amount: 100,
          maximum_amount: 99999999,
          recurring_enabled: true,
          installment_payment_enabled: false,
        },
        {
          payment_method_type: "debit",
          card_networks: ["Visa", "Mastercard"],
          minimum_amount: 100,
          maximum_amount: 99999999,
          recurring_enabled: true,
          installment_payment_enabled: false,
        },
      ],
    },
    {
      payment_method: "bank_redirect",
      payment_method_types: [
        {
          payment_method_type: "bancontact_card",
          payment_experience: "redirect_to_url",
          minimum_amount: 100,
          maximum_amount: 99999999,
          recurring_enabled: false,
          installment_payment_enabled: false,
        },
      ],
    },
    {
      payment_method: "pay_later",
      payment_method_types: [
        {
          payment_method_type: "klarna",
          payment_experience: "redirect_to_url",
          minimum_amount: 100,
          maximum_amount: 99999999,
          recurring_enabled: false,
          installment_payment_enabled: false,
        },
        {
          payment_method_type: "affirm",
          payment_experience: "redirect_to_url",
          minimum_amount: 100,
          maximum_amount: 99999999,
          recurring_enabled: false,
          installment_payment_enabled: false,
        },
        {
          payment_method_type: "afterpay_clearpay",
          payment_experience: "redirect_to_url",
          minimum_amount: 100,
          maximum_amount: 99999999,
          recurring_enabled: false,
          installment_payment_enabled: false,
        },
      ],
    },
    {
      payment_method: "bank_debit",
      payment_method_types: [
        {
          payment_method_type: "sepa",
          minimum_amount: 100,
          maximum_amount: 99999999,
          // Stripe debits a new IBAN only under a mandate (05-stripe-sepa-debit.spec.ts).
          recurring_enabled: true,
          installment_payment_enabled: false,
        },
      ],
    },
  ],

  // ── Adyen ───────────────────────────────────────────────────────────────
  // Cards (default networks) + AlipayHK wallet.
  // AlipayHK requires HKD currency and billing country HK (set per test).
  adyen: [
    {
      payment_method: "card",
      payment_method_types: [
        {
          payment_method_type: "credit",
          card_networks: [
            "Visa",
            "Mastercard",
            "AmericanExpress",
            "UnionPay",
            "DinersClub",
          ],
          minimum_amount: 100,
          maximum_amount: 99999999,
          recurring_enabled: true,
          installment_payment_enabled: false,
        },
        {
          payment_method_type: "debit",
          card_networks: ["Visa", "Mastercard"],
          minimum_amount: 100,
          maximum_amount: 99999999,
          recurring_enabled: true,
          installment_payment_enabled: false,
        },
      ],
    },
    {
      payment_method: "wallet",
      payment_method_types: [
        {
          payment_method_type: "ali_pay_hk",
          payment_experience: "redirect_to_url",
          minimum_amount: 100,
          maximum_amount: 99999999,
          recurring_enabled: false,
          installment_payment_enabled: false,
        },
      ],
    },
  ],

  // ── Cybersource ─────────────────────────────────────────────────────────
  // Needs CartesBancaires in card_networks for cobadge card tests
  // (cobadge-card-flow-cybersource.cy.ts uses Visa + CartesBancaires card).
  // recurring_enabled: true covers mandate-card-flow-cybersource.cy.ts
  // (setup_future_usage: "off_session" is a payment-body field, not MCA).
  cybersource: [
    {
      payment_method: "card",
      payment_method_types: [
        {
          payment_method_type: "credit",
          card_networks: [
            "Visa",
            "Mastercard",
            "AmericanExpress",
            "CartesBancaires",
            "UnionPay",
            "DinersClub",
          ],
          minimum_amount: 100,
          maximum_amount: 99999999,
          recurring_enabled: true,
          installment_payment_enabled: false,
        },
        {
          payment_method_type: "debit",
          card_networks: ["Visa", "Mastercard", "CartesBancaires"],
          minimum_amount: 100,
          maximum_amount: 99999999,
          recurring_enabled: true,
          installment_payment_enabled: false,
        },
      ],
    },
  ],

  // ── TrustPay ─────────────────────────────────────────────────────────────
  // Tests cover both card flow (02-cards/05-card-trustpay.cy.ts) and
  // bank redirect (03-bank-transfers/01-trustpay-redirect.cy.ts).
  trustpay: [
    {
      payment_method: "card",
      payment_method_types: [
        {
          payment_method_type: "credit",
          card_networks: ["Visa", "Mastercard"],
          minimum_amount: 100,
          maximum_amount: 99999999,
          recurring_enabled: true,
          installment_payment_enabled: false,
        },
        {
          payment_method_type: "debit",
          card_networks: ["Visa", "Mastercard"],
          minimum_amount: 100,
          maximum_amount: 99999999,
          recurring_enabled: true,
          installment_payment_enabled: false,
        },
      ],
    },
    {
      payment_method: "bank_redirect",
      payment_method_types: [
        {
          payment_method_type: "eps",
          minimum_amount: 100,
          maximum_amount: 99999999,
          recurring_enabled: false,
          installment_payment_enabled: false,
        },
        {
          payment_method_type: "sofort",
          minimum_amount: 100,
          maximum_amount: 99999999,
          recurring_enabled: false,
          installment_payment_enabled: false,
        },
        {
          payment_method_type: "ideal",
          minimum_amount: 100,
          maximum_amount: 99999999,
          recurring_enabled: false,
          installment_payment_enabled: false,
        },
        {
          payment_method_type: "blik",
          minimum_amount: 100,
          maximum_amount: 99999999,
          recurring_enabled: false,
          installment_payment_enabled: false,
        },
      ],
    },
    {
      payment_method: "bank_transfer",
      payment_method_types: [
        {
          payment_method_type: "sepa_bank_transfer",
          minimum_amount: 100,
          maximum_amount: 99999999,
          recurring_enabled: false,
          installment_payment_enabled: false,
        },
      ],
    },
  ],

  // ── PayPal ───────────────────────────────────────────────────────────────
  paypal: [
    {
      payment_method: "wallet",
      payment_method_types: [
        {
          payment_method_type: "paypal",
          minimum_amount: 100,
          maximum_amount: 99999999,
          recurring_enabled: false,
          installment_payment_enabled: false,
        },
      ],
    },
  ],

  // ── TrueLayer ────────────────────────────────────────────────────────────
  // Pay by Bank (bank_redirect / open_banking, GBP): redirects to TrueLayer's
  // hosted payment page. The router files the open_banking type under
  // bank_redirect; its open_banking method only takes open_banking_pis (Plaid).
  truelayer: [
    {
      payment_method: "bank_redirect",
      payment_method_types: [
        {
          payment_method_type: "open_banking",
          payment_experience: "redirect_to_url",
          minimum_amount: 1,
          maximum_amount: 99999999,
          recurring_enabled: false,
          installment_payment_enabled: false,
        },
      ],
    },
  ],

  // ── Mifinity ─────────────────────────────────────────────────────────────
  // Redirect-based wallet (date-of-birth input, redirects to mifinity.com).
  mifinity: [
    {
      payment_method: "wallet",
      payment_method_types: [
        {
          payment_method_type: "mifinity",
          // Required for the payment methods list to resolve this connector.
          // Mirrors juspay/hyperswitch cypress-tests configs/Payment/Commons.js.
          payment_experience: "redirect_to_url",
          minimum_amount: 100,
          maximum_amount: 99999999,
          recurring_enabled: false,
          installment_payment_enabled: false,
        },
      ],
    },
  ],

  // ── Cryptopay ────────────────────────────────────────────────────────────
  // Redirect to cryptopay.me/invoices.
  cryptopay: [
    {
      payment_method: "crypto",
      payment_method_types: [
        {
          payment_method_type: "crypto_currency",
          // Required for the payment methods list to resolve this connector.
          // Mirrors juspay/hyperswitch cypress-tests configs/Payment/Commons.js.
          payment_experience: "redirect_to_url",
          minimum_amount: 100,
          maximum_amount: 99999999,
          recurring_enabled: false,
          installment_payment_enabled: false,
        },
      ],
    },
  ],

  // ── CashToCode ───────────────────────────────────────────────────────────
  // Two tests: voucher (EUR, cashtocode.com) and e-voucher (USD, evoucher.cashtocode.com).
  // Both use the same connector profile — currency is set per payment body.
  // The TOML config uses "reward" as the payment_method category (not "voucher"),
  // which maps to PaymentMethod::Reward in the backend. The payment method types
  // are "classic" (ClassicReward) and "evoucher" (Evoucher).
  cashtocode: [
    {
      payment_method: "reward",
      payment_method_types: [
        {
          payment_method_type: "classic",
          payment_experience: "redirect_to_url",
          minimum_amount: 100,
          maximum_amount: 99999999,
          recurring_enabled: false,
          installment_payment_enabled: false,
        },
        {
          payment_method_type: "evoucher",
          payment_experience: "redirect_to_url",
          minimum_amount: 100,
          maximum_amount: 99999999,
          recurring_enabled: false,
          installment_payment_enabled: false,
        },
      ],
    },
  ],

  // ── Loonie / GigaDat (Interac) ───────────────────────────────────────────
  // Both are sub-connectors for the Interac bank_redirect payment method.
  // They share a single business profile (keyed as "interac" in
  // connectorProfileIds) so the test can use the same profile_id for both.
  // Uses CAD currency. The sub-connector is chosen per test via the `connector`
  // field on the payment body.
  loonio: [
    {
      payment_method: "bank_redirect",
      payment_method_types: [
        {
          payment_method_type: "interac",
          minimum_amount: 100,
          maximum_amount: 99999999,
          recurring_enabled: false,
          installment_payment_enabled: false,
        },
      ],
    },
  ],
  gigadat: [
    {
      payment_method: "bank_redirect",
      payment_method_types: [
        {
          payment_method_type: "interac",
          minimum_amount: 100,
          maximum_amount: 99999999,
          recurring_enabled: false,
          installment_payment_enabled: false,
        },
      ],
    },
  ],

  // ── Fiuu ────────────────────────────────────────────────────────────────
  // DuitNow (real_time_payment) + FPX (bank_redirect).
  fiuu: [
    {
      payment_method: "real_time_payment",
      payment_method_types: [
        {
          payment_method_type: "duit_now",
          payment_experience: "redirect_to_url",
          minimum_amount: 100,
          maximum_amount: 99999999,
          recurring_enabled: false,
          installment_payment_enabled: false,
        },
      ],
    },
    {
      payment_method: "bank_redirect",
      payment_method_types: [
        {
          payment_method_type: "online_banking_fpx",
          payment_experience: "redirect_to_url",
          minimum_amount: 100,
          maximum_amount: 99999999,
          recurring_enabled: false,
          installment_payment_enabled: false,
        },
      ],
    },
  ],

  // ── Klarna (direct connector) ───────────────────────────────────────────
  // Used when Klarna credentials are available. Stripe also supports Klarna
  // as a fallback (see stripe entry above).
  klarna: [
    {
      payment_method: "pay_later",
      payment_method_types: [
        {
          payment_method_type: "klarna",
          payment_experience: "redirect_to_url",
          minimum_amount: 100,
          maximum_amount: 99999999,
          recurring_enabled: false,
          installment_payment_enabled: false,
        },
      ],
    },
  ],

  // ── Trustly ────────────────────────────────────────────────────────────
  trustly: [
    {
      payment_method: "bank_redirect",
      payment_method_types: [
        {
          payment_method_type: "trustly",
          payment_experience: "redirect_to_url",
          minimum_amount: 100,
          maximum_amount: 99999999,
          recurring_enabled: false,
          installment_payment_enabled: false,
        },
      ],
    },
  ],
};

// ---------------------------------------------------------------------------
// API helpers
// ---------------------------------------------------------------------------

/**
 * Creates a new Hyperswitch merchant account.
 * The response includes publishable_key but NOT the secret API key.
 * Use createApiKey() after this to obtain the merchant's secret key.
 *
 * @param {string} adminApiKey
 * @param {string} apiBaseUrl
 * @returns {Promise<{ merchantId: string, publishableKey: string }>}
 */
async function createMerchant(adminApiKey, apiBaseUrl) {
  const merchantId = `test_merchant_${Date.now()}`;
  const maxRetries = 3;
  const retryDelayMs = 5000;

  for (let attempt = 1; attempt <= maxRetries; attempt++) {
    const response = await fetch(`${apiBaseUrl}/accounts`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `admin-api-key=${adminApiKey}`,
      },
      body: JSON.stringify({
        merchant_id:
          attempt > 1 ? `test_merchant_${Date.now()}_${attempt}` : merchantId,
        merchant_name: merchantId,
        locker_id: "m0010",
        merchant_details: {
          primary_contact_person: "Test User",
          primary_email: "test@hyperswitch.io",
        },
        primary_business_details: [
          {
            country: "US",
            business: "default",
          },
        ],
      }),
    });

    if (response.ok) {
      const data = await response.json();
      return {
        merchantId: data.merchant_id,
        publishableKey: data.publishable_key,
      };
    }

    const errorText = await response.text();
    if (attempt < maxRetries && response.status >= 500) {
      console.log(
        `[setup] Merchant creation attempt ${attempt}/${maxRetries} failed (HTTP ${response.status}), retrying in ${retryDelayMs / 1000}s...`,
      );
      await new Promise((resolve) => setTimeout(resolve, retryDelayMs));
      continue;
    }

    throw new Error(
      `[setup] Failed to create merchant: HTTP ${response.status} ${response.statusText}\n${errorText}`,
    );
  }
}

/**
 * Creates an API key for the merchant account.
 * The merchant creation response does NOT include the secret key —
 * it must be created separately via POST /api_keys/:merchant_id.
 *
 * @param {string} adminApiKey
 * @param {string} merchantId
 * @param {string} apiBaseUrl
 * @returns {Promise<string>} The plaintext API key (secret key).
 */
async function createApiKey(adminApiKey, merchantId, apiBaseUrl) {
  const response = await fetch(`${apiBaseUrl}/api_keys/${merchantId}`, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      Authorization: `admin-api-key=${adminApiKey}`,
    },
    body: JSON.stringify({
      name: `web_sdk_e2e_key_${Date.now()}`,
      description: "API key for hyperswitch-web e2e test run",
      expiration: "2027-12-31T23:59:59Z",
    }),
  });

  if (!response.ok) {
    const errorText = await response.text();
    throw new Error(
      `[setup] Failed to create API key: HTTP ${response.status} ${response.statusText}\n${errorText}`,
    );
  }

  const data = await response.json();
  return data.api_key;
}

/**
 * Business profile return_url. Sandbox and integ reject (403) any request body
 * carrying a localhost URL, so a localhost demo shop gets a public URL instead.
 * Mirrors RETURN_URL in fixtures/env.ts.
 */
function profileReturnUrl() {
  const clientBaseUrl =
    process.env.CLIENT_BASE_URL ||
    `http://localhost:${process.env.DEMO_PORT || 9160}`;
  return ["localhost", "127.0.0.1"].includes(new URL(clientBaseUrl).hostname)
    ? "https://example.com"
    : `${clientBaseUrl}/completion`;
}

/**
 * Creates a dedicated business profile for one connector.
 * @param {string} secretKey
 * @param {string} merchantId
 * @param {string} apiBaseUrl
 * @param {string} connectorName  Used only to generate a meaningful profile name.
 * @returns {Promise<string>}     The new profile_id.
 */
async function createBusinessProfile(
  secretKey,
  merchantId,
  apiBaseUrl,
  connectorName,
) {
  // Append a timestamp to ensure the label is unique across parallel runs.
  const profileName = `${connectorName}_profile_${Date.now()}`;

  const response = await fetch(
    `${apiBaseUrl}/account/${merchantId}/business_profile`,
    {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "api-key": secretKey,
      },
      body: JSON.stringify({
        profile_name: profileName,
        return_url: profileReturnUrl(),
        ...(MANUAL_RETRY_PROFILES.includes(connectorName) && {
          is_manual_retry_enabled: true,
        }),
      }),
    },
  );

  if (!response.ok) {
    const errorText = await response.text();
    throw new Error(
      `[setup] Failed to create business profile for "${connectorName}": HTTP ${response.status} ${response.statusText}\n${errorText}`,
    );
  }

  const data = await response.json();
  return data.profile_id;
}

/**
 * Patches a business profile to set authentication_connector_details.
 * Required for profiles that have both a payment processor (e.g. cybersource)
 * and an authentication processor (e.g. netcetera).
 *
 * @param {string} secretKey
 * @param {string} merchantId
 * @param {string} profileId
 * @param {string} authConnectorName  e.g. "netcetera"
 * @param {string} apiBaseUrl
 */
async function patchProfileAuthConnector(
  secretKey,
  merchantId,
  profileId,
  authConnectorName,
  apiBaseUrl,
) {
  const response = await fetch(
    `${apiBaseUrl}/account/${merchantId}/business_profile/${profileId}`,
    {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "api-key": secretKey,
      },
      body: JSON.stringify({
        authentication_connector_details: {
          authentication_connectors: [authConnectorName],
          three_ds_requestor_url: "https://sandbox.hyperswitch.io",
        },
      }),
    },
  );

  if (!response.ok) {
    const errorText = await response.text();
    throw new Error(
      `[setup] Failed to patch auth connector on profile "${profileId}": HTTP ${response.status} ${response.statusText}\n${errorText}`,
    );
  }
}

/**
 * Creates a merchant connector account (MCA) on the given profile.
 * @param {string} secretKey
 * @param {string} merchantId
 * @param {string} profileId
 * @param {string} connectorName
 * @param {Record<string, string>} connectorAccountDetails  From creds.json.
 * @param {Record<string, any> | undefined} metadata        From creds.json.
 * @param {string} apiBaseUrl
 * @param {any[]} [paymentMethods]  Overrides CONNECTOR_PAYMENT_METHODS[connectorName].
 */
async function createMerchantConnectorAccount(
  secretKey,
  merchantId,
  profileId,
  connectorName,
  connectorAccountDetails,
  metadata,
  apiBaseUrl,
  paymentMethods = undefined,
) {
  const paymentMethodsEnabled =
    paymentMethods ||
    CONNECTOR_PAYMENT_METHODS[connectorName] ||
    CONNECTOR_PAYMENT_METHODS.default;
  const connectorType =
    CONNECTOR_TYPE_MAP[connectorName] || "payment_processor";

  const requestBody = {
    connector_type: connectorType,
    connector_name: connectorName,
    connector_label: `${connectorName}_${Date.now()}`,
    profile_id: profileId,
    connector_account_details: connectorAccountDetails,
    payment_methods_enabled: paymentMethodsEnabled,
    test_mode: true,
    disabled: false,
  };

  // Pass metadata from creds.json if present (e.g. cybersource needs
  // google_pay, apple_pay_combined, acquirer_bin, acquirer_merchant_id).
  // Some connectors (e.g. klarna) require the metadata field to be present
  // even when empty, so we default to {}.
  requestBody.metadata = metadata || {};

  const response = await fetch(
    `${apiBaseUrl}/account/${merchantId}/connectors`,
    {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "api-key": secretKey,
      },
      body: JSON.stringify(requestBody),
    },
  );

  if (!response.ok) {
    const errorText = await response.text();
    throw new Error(
      `[setup] Failed to create MCA for "${connectorName}": HTTP ${response.status} ${response.statusText}\n${errorText}`,
    );
  }
}

// ---------------------------------------------------------------------------
// creds.json parser
// ---------------------------------------------------------------------------

/**
 * Extracts connector_account_details from a creds.json entry.
 * Handles both direct and nested (connector_1 / connector_2) formats.
 *
 * Direct:   { "connector_account_details": { ... } }
 * Nested:   { "connector_1": { "connector_account_details": { ... } } }
 *
 * @param {Record<string, any>} connectorCreds
 * @returns {Record<string, string> | null}
 */
function extractConnectorAccountDetails(connectorCreds) {
  if (connectorCreds.connector_account_details) {
    return connectorCreds.connector_account_details;
  }
  if (
    connectorCreds.connector_1 &&
    connectorCreds.connector_1.connector_account_details
  ) {
    return connectorCreds.connector_1.connector_account_details;
  }
  return null;
}

/**
 * Extracts metadata from a creds.json entry.
 * Handles both direct and nested (connector_1 / connector_2) formats.
 *
 * @param {Record<string, any>} connectorCreds
 * @returns {Record<string, any> | undefined}
 */
function extractMetadata(connectorCreds) {
  if (connectorCreds.metadata) {
    return connectorCreds.metadata;
  }
  if (connectorCreds.connector_1 && connectorCreds.connector_1.metadata) {
    return connectorCreds.connector_1.metadata;
  }
  return undefined;
}

// ---------------------------------------------------------------------------
// Main orchestrator
// ---------------------------------------------------------------------------

/**
 * Creates a fresh merchant + per-connector business profiles + MCAs, and
 * writes the result to credentialsPath().
 *
 * @param {{ adminApiKey: string, apiBaseUrl: string, credsFilePath: string }} params
 * @returns {Promise<{
 *   publishableKey: string,
 *   secretKey: string,
 *   merchantId: string,
 *   connectorProfileIds: Record<string, string>
 * }>}
 */
async function setupAllCredentials({ adminApiKey, apiBaseUrl, credsFilePath }) {
  // ── Cache check ───────────────────────────────────────────────────────────
  // Only the first call in a process makes real API calls.
  if (_credentialsCache) {
    console.log(
      "[setup] Returning cached credentials (merchant already created for this run).",
    );
    return _credentialsCache;
  }

  // ── 1. Read and parse creds.json ─────────────────────────────────────────
  const absoluteCredsPath = path.isAbsolute(credsFilePath)
    ? credsFilePath
    : path.resolve(process.cwd(), credsFilePath);

  if (!fs.existsSync(absoluteCredsPath)) {
    throw new Error(
      `[setup] creds.json not found at: ${absoluteCredsPath}\n` +
        `Set CONNECTOR_AUTH_FILE_PATH ` +
        `to the path of your creds.json file.`,
    );
  }

  const credsJson = JSON.parse(fs.readFileSync(absoluteCredsPath, "utf-8"));
  console.log(
    `[setup] Loaded creds.json with connectors: ${Object.keys(credsJson)
      .filter((k) => k !== "Configs")
      .join(", ")}`,
  );

  // ── 2. Create merchant ───────────────────────────────────────────────────
  console.log(`[setup] Creating merchant on ${apiBaseUrl} ...`);
  const { merchantId, publishableKey } = await createMerchant(
    adminApiKey,
    apiBaseUrl,
  );
  console.log(`[setup] Merchant created → merchant_id: ${merchantId}`);

  // ── 2b. Create API key for the merchant ─────────────────────────────────
  // The merchant creation response does not include the secret key.
  // It must be created separately via POST /api_keys/:merchant_id.
  const secretKey = await createApiKey(adminApiKey, merchantId, apiBaseUrl);
  console.log(`[setup] API key created for merchant`);

  // ── 3. For each connector: create profile + MCA ──────────────────────────
  const connectorProfileIds = {};

  for (const [connectorName, connectorCreds] of Object.entries(credsJson)) {
    // Skip top-level "Configs" key (dynamic config metadata, not a connector)
    if (connectorName === "Configs" || typeof connectorCreds !== "object") {
      continue;
    }

    // Skip connectors not used by any web SDK e2e test to avoid
    // provisioning unnecessary business profiles and MCAs.
    if (!REQUIRED_CONNECTORS.includes(connectorName)) {
      console.log(
        `[setup] Skipping "${connectorName}" — not required by the web SDK e2e tests.`,
      );
      continue;
    }

    const accountDetails = extractConnectorAccountDetails(connectorCreds);
    if (!accountDetails) {
      console.warn(
        `[setup] Skipping "${connectorName}": no connector_account_details found.`,
      );
      continue;
    }

    const metadata = extractMetadata(connectorCreds);

    try {
      // Determine the profile key — most connectors use their own name,
      // but sub-connectors like loonie/gigadat share a profile keyed as "interac".
      const profileKey = PROFILE_KEY_MAP[connectorName] || connectorName;

      // a) Create a new business profile, or reuse an existing one if a
      //    sub-connector already created it (e.g. gigadat reuses loonie's profile).
      let profileId = connectorProfileIds[profileKey];
      if (!profileId) {
        profileId = await createBusinessProfile(
          secretKey,
          merchantId,
          apiBaseUrl,
          connectorName,
        );
      }

      // b) MCA on that profile
      await createMerchantConnectorAccount(
        secretKey,
        merchantId,
        profileId,
        connectorName,
        accountDetails,
        metadata,
        apiBaseUrl,
      );

      connectorProfileIds[profileKey] = profileId;
      // Also expose netcetera under its own key so tests can look it up
      // via connectorEnum.NETCETERA ("netcetera") directly.
      if (profileKey !== connectorName) {
        connectorProfileIds[connectorName] = profileId;
      }
      console.log(
        `[setup] ${connectorName.padEnd(20)} → profile_id: ${profileId}` +
          (profileKey !== connectorName ? ` (shared as "${profileKey}")` : ""),
      );
    } catch (err) {
      // Log the error but continue with remaining connectors. The failed
      // connector gets no profile_id: specs that require it fail fast in
      // their beforeEach (e.g. Redsys, Netcetera), while specs for optional
      // connectors (e.g. Mifinity, Juspay) skip with a reason.
      console.error(
        `[setup] Error setting up "${connectorName}":`,
        err.message,
      );
    }
  }

  console.log(
    `[setup] Done. ${Object.keys(connectorProfileIds).length} connector(s) configured.`,
  );

  // ── Extra MCAs on another connector's profile ────────────────────────────
  for (const [profileKey, extras] of Object.entries(
    EXTRA_CONNECTORS_FOR_PROFILE,
  )) {
    const profileId = connectorProfileIds[profileKey];
    if (!profileId) {
      console.warn(
        `[setup] Skipping extra connectors for "${profileKey}": profile not found.`,
      );
      continue;
    }
    for (const { connector, paymentMethods } of extras) {
      const connectorCreds = credsJson[connector];
      const accountDetails =
        connectorCreds && extractConnectorAccountDetails(connectorCreds);
      if (!accountDetails) {
        console.warn(
          `[setup] Skipping "${connector}" on the "${profileKey}" profile: no connector_account_details found.`,
        );
        continue;
      }
      try {
        await createMerchantConnectorAccount(
          secretKey,
          merchantId,
          profileId,
          connector,
          accountDetails,
          extractMetadata(connectorCreds),
          apiBaseUrl,
          paymentMethods,
        );
        console.log(
          `[setup] ${connector.padEnd(20)} → profile_id: ${profileId} (added to "${profileKey}")`,
        );
      } catch (err) {
        const msg = err instanceof Error ? err.message : String(err);
        console.error(
          `[setup] Error adding "${connector}" to the "${profileKey}" profile:`,
          msg,
        );
      }
    }
  }

  // ── Patch authentication_connector_details on profiles that need it ───────
  // Must run AFTER all MCAs are created so the auth connector MCA exists.
  for (const [profileKey, authConnector] of Object.entries(
    AUTH_CONNECTOR_FOR_PROFILE,
  )) {
    const profileId = connectorProfileIds[profileKey];
    if (!profileId) {
      console.warn(
        `[setup] Skipping auth connector patch for "${profileKey}": profile not found.`,
      );
      continue;
    }
    try {
      await patchProfileAuthConnector(
        secretKey,
        merchantId,
        profileId,
        authConnector,
        apiBaseUrl,
      );
      console.log(
        `[setup] Patched profile ${profileId} with authentication_connector: ${authConnector}`,
      );
    } catch (err) {
      const msg = err instanceof Error ? err.message : String(err);
      console.error(
        `[setup] Error patching auth connector for "${profileKey}":`,
        msg,
      );
    }
  }

  _credentialsCache = {
    publishableKey,
    secretKey,
    merchantId,
    connectorProfileIds,
  };

  const cachePath = credentialsPath();
  try {
    fs.writeFileSync(cachePath, JSON.stringify(_credentialsCache, null, 2));
    console.log(
      `[setup] Credentials cached to ${cachePath} for reuse by subsequent runs.`,
    );
  } catch (err) {
    console.warn(`[setup] Could not cache credentials: ${err.message}`);
  }

  return _credentialsCache;
}

/**
 * Where credentials are written: CREDENTIALS_OUTPUT_PATH when set, otherwise
 * playwright-tests/test-credentials-<TEST_ENV>.json (gitignored). Must agree
 * with credentialsOutputPath() in fixtures/credentials.ts, which reads it.
 *
 * @returns {string}
 */
function credentialsPath() {
  return process.env.CREDENTIALS_OUTPUT_PATH
    ? path.resolve(process.env.CREDENTIALS_OUTPUT_PATH)
    : path.join(
        __dirname,
        "..",
        `test-credentials-${process.env.TEST_ENV || "sandbox"}.json`,
      );
}

module.exports = { setupAllCredentials };

// ---------------------------------------------------------------------------
// Standalone CLI entry point — a local convenience for pre-provisioning a
// merchant without running any tests (the `live-setup` project does the same
// thing automatically when no credentials file exists).
//
//   TEST_ENV=sandbox HYPERSWITCH_API_URL=https://sandbox.hyperswitch.io \
//   ADMIN_API_KEY=... CONNECTOR_AUTH_FILE_PATH=./creds.json \
//   node setup/merchant-setup.js
//
// Reads env vars:
//   ADMIN_API_KEY             — Hyperswitch admin key
//   HYPERSWITCH_API_URL       — target API base URL (sandbox / integ / local)
//   CONNECTOR_AUTH_FILE_PATH  — path to creds.json
//   TEST_ENV                  — names the default output file (default sandbox)
//   CREDENTIALS_OUTPUT_PATH   — optional; overrides the output file
//
// Writes { publishableKey, secretKey, merchantId, connectorProfileIds } to
// credentialsPath(), where the live projects pick it up and skip provisioning.
// ---------------------------------------------------------------------------
if (require.main === module) {
  (async () => {
    const adminApiKey = process.env.ADMIN_API_KEY;
    const apiBaseUrl = process.env.HYPERSWITCH_API_URL;
    const credsFilePath = process.env.CONNECTOR_AUTH_FILE_PATH;
    const outputPath = credentialsPath();

    if (!adminApiKey) {
      console.error("[setup] Missing ADMIN_API_KEY env var.");
      process.exit(1);
    }
    if (!apiBaseUrl) {
      console.error("[setup] Missing HYPERSWITCH_API_URL env var.");
      process.exit(1);
    }
    if (!credsFilePath) {
      console.error("[setup] Missing CONNECTOR_AUTH_FILE_PATH env var.");
      process.exit(1);
    }

    try {
      const creds = await setupAllCredentials({
        adminApiKey,
        apiBaseUrl,
        credsFilePath,
      });
      fs.writeFileSync(outputPath, JSON.stringify(creds, null, 2));
      console.log(`[setup] Credentials written to ${outputPath}`);
    } catch (err) {
      console.error("[setup] Fatal error:", err.message);
      process.exit(1);
    }
  })();
}
