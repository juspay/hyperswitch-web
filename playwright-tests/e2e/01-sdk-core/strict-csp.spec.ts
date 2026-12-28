import type { Page } from "@playwright/test";
import {
  test,
  expect,
  paymentBody,
  CLIENT_BASE_URL,
  HYPERSWITCH_API_URL,
  SDK_URL,
} from "../../fixtures";

declare global {
  interface Window {
    cspViolations: string[];
  }
}

const sdkOrigin = new URL(SDK_URL).origin;
const apiOrigin = new URL(HYPERSWITCH_API_URL).origin;
const strictCsp = [
  "default-src 'none'",
  `script-src ${sdkOrigin}`,
  "style-src 'self'",
  `frame-src ${sdkOrigin}`,
  // The dev build of HyperLoader opens webpack's websocket.
  `connect-src ${sdkOrigin} ${sdkOrigin.replace("http", "ws")} ${apiOrigin}`,
].join("; ");
const strictCspOptions = {
  isSentryEnabled: false,
  isWalletPreloadEnabled: false,
  isPreloadEnabled: false,
};
const walletScripts = ["apple-pay-sdk.js", "pay.js", "samsungpay_web_sdk.js"];

async function openMerchant(page: Page, csp?: string) {
  const merchantScripts: string[] = [];
  page.on("request", (request) => {
    const file = new URL(request.url()).pathname.split("/").pop()!;
    if (request.frame() === page.mainFrame() && walletScripts.includes(file))
      merchantScripts.push(file);
  });
  const url = `${CLIENT_BASE_URL}/strict-csp`;
  await page.route(url, (route) =>
    route.fulfill({
      contentType: "text/html",
      headers: csp ? { "content-security-policy": csp } : {},
      body: '<body><div id="payment"></div></body>',
    }),
  );
  await page.goto(url);
  await page.evaluate(async (src) => {
    window.cspViolations = [];
    document.addEventListener("securitypolicyviolation", (event) =>
      window.cspViolations.push(
        `${event.effectiveDirective} ${event.blockedURI}`,
      ),
    );
    await new Promise((resolve, reject) => {
      const script = document.createElement("script");
      script.src = src;
      script.onload = resolve;
      script.onerror = reject;
      document.body.append(script);
    });
  }, `${SDK_URL}/HyperLoader.js`);
  return merchantScripts;
}

const mountPayment = (
  page: Page,
  clientSecret: string,
  publishableKey: string,
  options: object,
) =>
  page.evaluate(
    ({ clientSecret, publishableKey, options }) => {
      const payment = (window as any)
        .Hyper(publishableKey, options)
        .elements({ clientSecret })
        .create("payment", {});
      payment.mount("#payment");
      (window as any).payment = payment;
    },
    { clientSecret, publishableKey, options },
  );

test.use({
  launchOptions: { args: ["--disable-features=LocalNetworkAccessChecks"] },
});

test.describe("Strict merchant CSP @hermetic-only", () => {
  test("mounting and remounting cause no CSP violations", async ({
    page,
    api,
    credentials,
  }) => {
    const intent = await api.createPaymentIntent(paymentBody());
    const merchantScripts = await openMerchant(page, strictCsp);
    await mountPayment(
      page,
      intent.clientSecret,
      credentials.publishableKey,
      strictCspOptions,
    );
    const frame = page.locator("#payment iframe").contentFrame();
    await expect(frame.locator("iframe").first()).toBeVisible();

    await page.evaluate(() => {
      (window as any).payment.unmount();
      (window as any).payment.mount("#payment");
    });
    await expect(frame.locator("iframe").first()).toBeVisible();
    await expect(page.locator("#payment iframe")).toHaveCount(1);
    await expect(page.locator("#payment iframe")).toHaveCSS(
      "border-top-width",
      "0px",
    );
    expect(await page.evaluate(() => window.cspViolations)).toEqual([]);
    expect(merchantScripts).toEqual([]);
  });

  test("on demand, only the wallets in the session load", async ({
    page,
    api,
    credentials,
    hermetic,
  }) => {
    await page.route("https://pay.google.com/gp/p/js/pay.js", (route) =>
      route.fulfill({
        contentType: "application/javascript",
        body: `window.google = {payments: {api: {PaymentsClient: class {
          isReadyToPay() { return Promise.resolve({result: true}); }
          createButton() {
            const button = document.createElement("button");
            button.textContent = "Test Google Pay";
            return button;
          }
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
          merchant_info: { merchant_name: "Strict CSP test" },
        },
      ],
    });
    const intent = await api.createPaymentIntent(paymentBody());
    const merchantScripts = await openMerchant(page);
    await mountPayment(
      page,
      intent.clientSecret,
      credentials.publishableKey,
      strictCspOptions,
    );
    await expect(
      page
        .locator("#payment iframe")
        .contentFrame()
        .getByRole("button", { name: "Test Google Pay" }),
    ).toBeVisible();
    expect(merchantScripts).toEqual(["pay.js"]);
  });

  test("isPreloadEnabled: false alone still preloads every wallet script", async ({
    page,
    api,
    credentials,
  }) => {
    const intent = await api.createPaymentIntent(paymentBody());
    const merchantScripts = await openMerchant(page);
    await mountPayment(page, intent.clientSecret, credentials.publishableKey, {
      isPreloadEnabled: false,
    });
    await expect
      .poll(() => [...merchantScripts].sort())
      .toEqual([...walletScripts].sort());
  });
});
