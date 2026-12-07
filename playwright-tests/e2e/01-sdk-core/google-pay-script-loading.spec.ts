import type { BrowserContext, Route } from "@playwright/test";
import type { Hermetic } from "../../fixtures/hermetic";
import { test, expect } from "../../fixtures";
import { CLIENT_BASE_URL } from "../../fixtures/env";

const payJs = "https://pay.google.com/gp/p/js/pay.js";

const googlePayScript = `window.google = {payments: {api: {PaymentsClient: class {
  isReadyToPay() { return Promise.resolve({result: true}); }
  createButton(options) {
    const button = document.createElement('button');
    button.textContent = 'Test Google Pay';
    button.onclick = options.onClick;
    return button;
  }
}}}};`;

function fulfillGooglePay(route: Route) {
  return route.fulfill({
    contentType: "application/javascript",
    body: googlePayScript,
  });
}

function enableGooglePaySession(hermetic: Hermetic) {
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
        merchant_info: { merchant_name: "Script loading test" },
      },
    ],
  });
}

const checkoutOptions = {
  options: {
    wallets: {
      walletReturnUrl: `${CLIENT_BASE_URL}/return`,
      googlePay: "auto",
      applePay: "never",
      payPal: "never",
    },
  },
};

async function holdGooglePayScript(context: BrowserContext) {
  let release = () => {};
  const released = new Promise<void>((resolve) => (release = resolve));
  let requests = 0;
  await context.route(payJs, async (route) => {
    requests += 1;
    await released;
    await fulfillGooglePay(route);
  });
  return { release, requests: () => requests };
}

test.describe("Google Pay script loading @hermetic-only", () => {
  test("shows the button when pay.js finishes after the session is ready", async ({
    checkout,
    sdk,
    hermetic,
    context,
    page,
  }) => {
    const script = await holdGooglePayScript(context);
    enableGooglePaySession(hermetic);

    const sessionsLoaded = page.waitForResponse(
      (response) => response.url().includes("/session_tokens") && response.ok(),
    );
    await checkout.open(checkoutOptions);
    await sessionsLoaded;

    const button = sdk.paymentElement.getByRole("button", {
      name: "Test Google Pay",
    });
    await expect(button).toHaveCount(0);

    script.release();
    await expect(button).toBeVisible();
    expect(script.requests()).toBeGreaterThanOrEqual(1);
  });

  test("retries pay.js after a failed load", async ({
    checkout,
    sdk,
    hermetic,
    context,
  }) => {
    let requests = 0;
    await context.route(payJs, (route) => {
      requests += 1;
      return requests === 1 ? route.abort("failed") : fulfillGooglePay(route);
    });
    enableGooglePaySession(hermetic);

    await checkout.open(checkoutOptions);

    await expect(
      sdk.paymentElement.getByRole("button", { name: "Test Google Pay" }),
    ).toBeVisible();
    expect(requests).toBeGreaterThanOrEqual(2);
  });
});
