import type { BrowserContext } from "@playwright/test";
import type { Hermetic } from "../../fixtures/hermetic";

/**
 * Makes Google Pay available in a hermetic run: Google's pay.js is replaced by a stub that is
 * always ready to pay and draws a "Test Google Pay" button, and Google Pay is added to the
 * payment method list along with its session token.
 */
export async function offerGooglePay(
  context: BrowserContext,
  hermetic: Hermetic,
) {
  await context.route("https://pay.google.com/gp/p/js/pay.js", (route) =>
    route.fulfill({
      contentType: "application/javascript",
      body: `window.google = {payments: {api: {PaymentsClient: class {
      isReadyToPay() { return Promise.resolve({result: true}); }
      createButton() { const button = document.createElement('button'); button.textContent = 'Test Google Pay'; return button; }
    }}}};`,
    }),
  );
  hermetic.override("clientList", (route) => {
    const body = route.body as { payment_methods_enabled: object[] };
    return {
      ...route,
      body: {
        ...body,
        payment_methods_enabled: [
          ...body.payment_methods_enabled,
          {
            payment_method: "wallet",
            payment_method_type: "google_pay",
            payment_experience: ["invoke_sdk_client"],
          },
        ],
      },
    };
  });
  hermetic.override("sessionTokens", {
    session_token: [
      {
        wallet_name: "google_pay",
        connector: "stripe",
        allowed_payment_methods: [],
        transaction_info: { currency_code: "USD", total_price: "10" },
        merchant_info: { merchant_name: "Google Pay test" },
      },
    ],
  });
}
