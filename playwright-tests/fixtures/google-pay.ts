// ---------------------------------------------------------------------------
// Hermetic Google Pay setup shared by wallet specs.
//
//   fakeGooglePayScript()           stub pay.js body; isReadyToPay resolves true
//   fulfillGooglePayScript(route)   answers a pay.js route with the stub
//   enableGooglePaySession(h, name) adds google_pay to the payment method list and session tokens
// ---------------------------------------------------------------------------
import type { Route } from "@playwright/test";
import type { Hermetic } from "./hermetic";

export const GOOGLE_PAY_SCRIPT_URL = "https://pay.google.com/gp/p/js/pay.js";

/** pay.js stub whose PaymentsClient renders a "Test Google Pay" button. */
export function fakeGooglePayScript({
  recordButtonOptions = false,
}: { recordButtonOptions?: boolean } = {}): string {
  return `window.google = {payments: {api: {PaymentsClient: class {
  isReadyToPay() { return Promise.resolve({result: true}); }
  createButton(options) {
    const button = document.createElement('button');
    button.textContent = 'Test Google Pay';
    button.onclick = options.onClick;${
      recordButtonOptions
        ? "\n    button.dataset.buttonOptions = JSON.stringify(options);"
        : ""
    }
    return button;
  }
}}}};`;
}

export function fulfillGooglePayScript(
  route: Route,
  body = fakeGooglePayScript(),
): Promise<void> {
  return route.fulfill({ contentType: "application/javascript", body });
}

/** Offers Google Pay (invoke SDK) in the payment method list and returns a google_pay session token. */
export function enableGooglePaySession(
  hermetic: Hermetic,
  merchantName: string,
): void {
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
        merchant_info: { merchant_name: merchantName },
      },
    ],
  });
}
