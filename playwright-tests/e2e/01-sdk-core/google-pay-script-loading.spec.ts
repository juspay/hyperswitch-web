import type { BrowserContext, Route } from "@playwright/test";
import {
  test,
  expect,
  CLIENT_BASE_URL,
  GOOGLE_PAY_SCRIPT_URL,
  enableGooglePaySession,
  fulfillGooglePayScript,
} from "../../fixtures";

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

type ScriptFrame = "merchant page" | "payment iframe";

function frameOf(route: Route): ScriptFrame {
  const frame = route.request().frame();
  return frame.parentFrame() ? "payment iframe" : "merchant page";
}

/** Holds the payment iframe's pay.js until release(); the merchant page's copy loads normally. */
async function holdIframeGooglePayScript(context: BrowserContext) {
  let release = () => {};
  const released = new Promise<void>((resolve) => (release = resolve));
  let markRequested = () => {};
  const requested = new Promise<void>((resolve) => (markRequested = resolve));
  await context.route(GOOGLE_PAY_SCRIPT_URL, async (route) => {
    if (frameOf(route) === "payment iframe") {
      markRequested();
      await released;
    }
    await fulfillGooglePayScript(route);
  });
  return { release, requested };
}

/** Fails the first pay.js request from one frame and serves every other request. */
async function failFirstRequestFrom(
  context: BrowserContext,
  target: ScriptFrame,
) {
  const requests: Record<ScriptFrame, number> = {
    "merchant page": 0,
    "payment iframe": 0,
  };
  await context.route(GOOGLE_PAY_SCRIPT_URL, (route) => {
    const frame = frameOf(route);
    requests[frame] += 1;
    return frame === target && requests[frame] === 1
      ? route.abort("failed")
      : fulfillGooglePayScript(route);
  });
  return requests;
}

test.describe("Google Pay script loading @hermetic-only", () => {
  test("waits for pay.js in the payment iframe before rendering the button", async ({
    checkout,
    sdk,
    hermetic,
    context,
  }) => {
    const script = await holdIframeGooglePayScript(context);
    enableGooglePaySession(hermetic, "Script loading test");

    await checkout.open(checkoutOptions);
    await script.requested;

    // The slot appears once the merchant page reports Google Pay as ready.
    // Only the iframe's own pay.js is still missing, so the button must not render yet.
    const slot = sdk.paymentElement.locator("#google-pay-button");
    const button = slot.getByRole("button", { name: "Test Google Pay" });
    await expect(slot).toBeAttached();
    await expect(button).toHaveCount(0);

    script.release();
    await expect(button).toBeVisible();
  });

  for (const target of ["merchant page", "payment iframe"] as const) {
    test(`retries pay.js after a failed load in the ${target}`, async ({
      checkout,
      sdk,
      hermetic,
      context,
    }) => {
      const requests = await failFirstRequestFrom(context, target);
      enableGooglePaySession(hermetic, "Script loading test");

      await checkout.open(checkoutOptions);

      await expect(
        sdk.paymentElement.getByRole("button", { name: "Test Google Pay" }),
      ).toBeVisible();
      expect(requests[target]).toBe(2);
    });
  }
});
