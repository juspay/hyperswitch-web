import { test, expect, CLIENT_BASE_URL } from "../../fixtures";
import type { Page, Request } from "@playwright/test";
import { offerGooglePay } from "./google-pay-helpers";

// A payment widget with no method selected (only wallet buttons, or tabs that start collapsed)
// has no form: it must not report one to the merchant, and confirmPayment() must fail without
// calling confirm.

type Widget = {
  mount(selector: string): void;
  on(event: string, handler: (data: unknown) => void): void;
  confirmPayment(options: object): Promise<Record<string, unknown>>;
};
declare global {
  interface Window {
    emptySelection: { widget: Widget; ready: boolean; changes: unknown[] };
  }
}

const isConfirm = (request: Request) =>
  request.method() === "POST" &&
  /\/payments\/[^/]+\/confirm$/.test(new URL(request.url()).pathname);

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
      window.emptySelection = { widget, ready: false, changes: [] };
      widget.on("ready", () => {
        window.emptySelection.ready = true;
      });
      widget.on("change", (data) => {
        window.emptySelection.changes.push(data);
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
  test(`${scenario.name} has no form to report or confirm @hermetic-only`, async ({
    checkout,
    hermetic,
    context,
    page,
  }) => {
    if (scenario.offersGooglePay) await offerGooglePay(context, hermetic);

    const { clientSecret } = await checkout.open({ waitForReady: true });
    await mountWidget(page, clientSecret, scenario.options);

    // A confirm for the empty method used to go out together with the validation error. Wait
    // well past that: no confirm request may arrive.
    const confirmSent = page.waitForRequest(isConfirm, { timeout: 3_000 }).then(
      () => true,
      () => false,
    );
    const result = await page.evaluate(() =>
      window.emptySelection.widget.confirmPayment({
        confirmParams: { return_url: location.origin },
        redirect: "if_required",
      }),
    );
    expect(result).toHaveProperty("error.message", "Select a payment method");
    expect(await confirmSent).toBe(false);

    // With nothing selected there is no form, so no change event may describe one. (The Google
    // Pay button reports its own changes, with type "google_pay".)
    const changes = await page.evaluate(() => window.emptySelection.changes);
    expect(changes).not.toContainEqual(
      expect.objectContaining({ value: { type: "" } }),
    );
  });
}
