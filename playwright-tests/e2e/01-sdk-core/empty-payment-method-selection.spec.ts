import { test, expect, CLIENT_BASE_URL } from "../../fixtures";
import type { BrowserContext, Page } from "@playwright/test";
import type { Hermetic } from "../../fixtures/hermetic";

// A payment widget with no method selected (only wallet buttons, or tabs that start
// collapsed) has nothing to confirm: confirmPayment() must fail without calling confirm.

type Widget = {
  mount(selector: string): void;
  on(event: string, handler: (data: unknown) => void): void;
  confirmPayment(options: object): Promise<Record<string, unknown>>;
};
declare global {
  interface Window {
    emptySelection: { widget: Widget; ready: boolean };
  }
}

async function offerGooglePay(context: BrowserContext, hermetic: Hermetic) {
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
        merchant_info: { merchant_name: "Empty selection test" },
      },
    ],
  });
}

// Mounts one payment widget outside the demo's own form and waits for its ready event.
async function mountWidget(page: Page, clientSecret: string, options: object) {
  await page.evaluate(
    ({ clientSecret, options }) => {
      document.body.style.display = "block";
      document.querySelector<HTMLElement>(".mainContainer")!.style.display =
        "none";
      const container = document.createElement("div");
      container.id = "empty-selection";
      container.style.width = "500px";
      document.body.append(container);
      const hyper = (
        window as unknown as {
          HyperMethod: {
            elements(options: object): {
              create(type: string, options: object): Widget;
            };
          };
        }
      ).HyperMethod;
      const widget = hyper
        .elements({ clientSecret })
        .create("payment", { displaySavedPaymentMethods: false, ...options });
      window.emptySelection = { widget, ready: false };
      widget.on("ready", () => {
        window.emptySelection.ready = true;
      });
      widget.mount("#empty-selection");
    },
    { clientSecret, options },
  );
  await expect
    .poll(() => page.evaluate(() => window.emptySelection.ready), {
      timeout: 30_000,
    })
    .toBe(true);
}

for (const scenario of [
  {
    name: "a widget with only wallet buttons",
    offersGooglePay: true,
    options: {
      allowedPaymentMethods: [
        {
          paymentMethod: "wallet",
          paymentMethodTypes: [{ paymentMethodType: "google_pay" }],
        },
      ],
      wallets: {
        walletReturnUrl: `${CLIENT_BASE_URL}/return`,
        googlePay: "auto",
        applePay: "never",
        payPal: "never",
      },
    },
  },
  {
    name: "collapsed tabs before a tab is chosen",
    offersGooglePay: false,
    options: { layout: { type: "tabs", defaultCollapsed: true } },
  },
]) {
  test(`${scenario.name} does not confirm an empty payment method @hermetic-only`, async ({
    checkout,
    hermetic,
    context,
    page,
  }) => {
    if (scenario.offersGooglePay) await offerGooglePay(context, hermetic);
    const confirms: string[] = [];
    page.on("request", (request) => {
      if (
        request.method() === "POST" &&
        /\/payments\/[^/]+\/confirm$/.test(new URL(request.url()).pathname)
      )
        confirms.push(request.postData() ?? "");
    });

    const { clientSecret } = await checkout.open({ waitForReady: true });
    await mountWidget(page, clientSecret, scenario.options);

    const result = await page.evaluate(() =>
      window.emptySelection.widget.confirmPayment({
        confirmParams: { return_url: location.origin },
        redirect: "if_required",
      }),
    );
    expect(result).toHaveProperty("error.message", "Select a payment method");
    // A confirm for the empty method would be sent alongside the validation error; allow it time to appear.
    await page.waitForTimeout(1_000);
    expect(confirms).toEqual([]);
  });
}
