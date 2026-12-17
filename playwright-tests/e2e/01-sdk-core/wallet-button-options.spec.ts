import type { BrowserContext, Page } from "@playwright/test";
import type { Hermetic } from "../../fixtures/hermetic";
import { test, expect, type Sdk } from "../../fixtures";
import { CLIENT_BASE_URL, SDK_URL } from "../../fixtures/env";

const walletReturnUrl = `${CLIENT_BASE_URL}/return`;

async function enableGooglePay(context: BrowserContext, hermetic: Hermetic) {
  await context.route("https://pay.google.com/gp/p/js/pay.js", (route) =>
    route.fulfill({
      contentType: "application/javascript",
      body: `window.google = {payments: {api: {PaymentsClient: class {
        isReadyToPay() { return Promise.resolve({result: true}); }
        createButton(options) {
          const button = document.createElement('button');
          button.textContent = 'Test Google Pay';
          button.dataset.buttonOptions = JSON.stringify(options);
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
        merchant_info: { merchant_name: "Wallet button test" },
      },
    ],
  });
}

async function googlePayButtonOptions(sdk: Sdk) {
  const button = sdk.paymentElement.getByRole("button", {
    name: "Test Google Pay",
  });
  await expect(button).toBeVisible();
  return JSON.parse((await button.getAttribute("data-button-options"))!);
}

async function enableApplePay(page: Page, hermetic: Hermetic) {
  await page.addInitScript(() =>
    Object.defineProperty(window, "ApplePaySession", {
      configurable: true,
      writable: true,
      value: class {
        static canMakePayments() {
          return true;
        }
      },
    }),
  );
  hermetic.override("sessionTokens", {
    session_token: [
      {
        wallet_name: "apple_pay",
        connector: "stripe",
        payment_request_data: {
          country_code: "US",
          currency_code: "USD",
          merchant_capabilities: ["supports3DS"],
          supported_networks: ["visa"],
          total: { label: "Wallet button test", amount: "10.00" },
        },
        session_token_data: {},
      },
    ],
  });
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
            payment_method_type: "apple_pay",
            payment_experience: [
              {
                payment_experience_type: "invoke_sdk_client",
                eligible_connectors: ["stripe"],
              },
            ],
          },
        ],
      },
    };
  });
}

async function applePayButton(sdk: Sdk) {
  const button = sdk.paymentElement.locator(".apple-pay-button-with-text");
  await expect(button).toBeVisible();
  return button.evaluate((el) => {
    const css = [...el.ownerDocument.querySelectorAll("style")]
      .map((style) => style.textContent ?? "")
      .join("\n");
    return {
      css,
      type: css.match(/-apple-pay-button-type:\s*([^;]*);/)?.[1],
      style: css.match(
        /\.apple-pay-button-black-with-text\s*\{\s*-apple-pay-button-style:\s*([^;]*);/,
      )?.[1],
      lang: el.getAttribute("lang"),
    };
  });
}

test.describe("Google Pay button options @hermetic-only", () => {
  for (const scenario of [
    {
      name: "legacy shared style keeps its mapping",
      wallets: {
        googlePay: "auto",
        style: { theme: "dark", type: "default", height: 55, buttonRadius: 4 },
      },
      expected: {
        buttonType: "plain",
        buttonSizeMode: "fill",
        buttonColor: "black",
        buttonRadius: 4,
      },
    },
    {
      name: "legacy shared type is translated for Google Pay",
      wallets: {
        googlePay: "auto",
        style: { theme: "light", type: "checkout" },
      },
      expected: {
        buttonType: "checkout",
        buttonSizeMode: "fill",
        buttonColor: "white",
        buttonRadius: 2,
      },
    },
    {
      name: "legacy shared type Google Pay lacks falls back to plain",
      wallets: {
        googlePay: "auto",
        style: { theme: "dark", type: "installment" },
      },
      expected: {
        buttonType: "plain",
        buttonSizeMode: "fill",
        buttonColor: "black",
        buttonRadius: 2,
      },
    },
    {
      name: "per-wallet options are passed as written",
      wallets: {
        googlePay: {
          buttonType: "short",
          buttonColor: "black",
          buttonBorderType: "no_border",
          buttonSizeMode: "static",
          buttonLocale: "fr",
          buttonRadius: 8,
        },
      },
      expected: {
        buttonType: "short",
        buttonSizeMode: "static",
        buttonColor: "black",
        buttonRadius: 8,
        buttonBorderType: "no_border",
        buttonLocale: "fr",
      },
    },
    {
      name: "per-wallet values the SDK doesn't know are passed through",
      wallets: {
        googlePay: {
          buttonType: "future-type",
          buttonColor: "future-color",
          buttonSizeMode: "future-mode",
        },
      },
      expected: {
        buttonType: "future-type",
        buttonSizeMode: "future-mode",
        buttonColor: "future-color",
        buttonRadius: 2,
      },
    },
    {
      name: "unset per-wallet options keep the SDK defaults",
      wallets: {
        googlePay: { buttonType: "", buttonColor: "default" },
        style: { theme: "dark", type: "buy" },
      },
      expected: {
        buttonType: "buy",
        buttonSizeMode: "fill",
        buttonColor: "black",
        buttonRadius: 2,
      },
    },
  ]) {
    test(scenario.name, async ({ checkout, sdk, hermetic, context }) => {
      await enableGooglePay(context, hermetic);
      await checkout.open({
        options: {
          wallets: {
            walletReturnUrl,
            applePay: "never",
            payPal: "never",
            ...scenario.wallets,
          },
        },
      });
      expect(await googlePayButtonOptions(sdk)).toEqual(scenario.expected);
    });
  }

  test("legacy shared height sizes the Google Pay slot", async ({
    checkout,
    sdk,
    hermetic,
    context,
  }) => {
    await enableGooglePay(context, hermetic);
    await checkout.open({
      options: {
        wallets: {
          walletReturnUrl,
          googlePay: "auto",
          applePay: "never",
          payPal: "never",
          style: { theme: "dark", type: "default", height: 55 },
        },
      },
    });
    await expect(sdk.paymentElement.locator("#google-pay-button")).toHaveCSS(
      "height",
      "55px",
    );
  });
});

test.describe("Apple Pay button options @hermetic-only", () => {
  test("reports the native Apple Pay exception and its WebKit location", async ({
    checkout,
    page,
  }) => {
    const errors: unknown[] = [];
    page.on("request", (request) => {
      if (
        request.url() !== `${SDK_URL}/test-analytics` ||
        request.method() !== "POST"
      )
        return;
      for (const row of request.postDataJSON()) {
        if (row.event_name === "APPLE_PAY_FLOW" && row.log_type === "ERROR") {
          errors.push(JSON.parse(row.value));
        }
      }
    });
    const location = {
      sourceURL: `${SDK_URL}/HyperLoader.js`,
      line: 2,
      column: 537474,
    };
    await page.addInitScript((location) => {
      Object.defineProperty(window, "ApplePaySession", {
        configurable: true,
        value: class {
          static canMakePayments() {
            throw Object.assign(
              new DOMException("Payment permission denied", "SecurityError"),
              location,
            );
          }
        },
      });
    }, location);
    await checkout.open({
      waitForReady: true,
      options: { wallets: { walletReturnUrl, applePay: "auto" } },
    });
    await expect.poll(() => errors.length).toBeGreaterThan(0);
    expect(errors).toContainEqual(
      expect.objectContaining({
        name: "SecurityError",
        message: "Payment permission denied",
        ...location,
      }),
    );
  });

  test("legacy shared style keeps a plain button in the theme's style", async ({
    checkout,
    sdk,
    page,
    hermetic,
  }) => {
    await enableApplePay(page, hermetic);
    await checkout.open({
      options: {
        wallets: {
          walletReturnUrl,
          applePay: "auto",
          googlePay: "never",
          payPal: "never",
          style: { theme: "dark", type: "buy", height: 55 },
        },
      },
    });
    const button = await applePayButton(sdk);
    expect(button.type).toBe("plain");
    expect(button.style).toBe("black");
    expect(button.lang).toBeNull();
  });

  test("per-wallet options are passed as written", async ({
    checkout,
    sdk,
    page,
    hermetic,
  }) => {
    await enableApplePay(page, hermetic);
    await checkout.open({
      options: {
        wallets: {
          walletReturnUrl,
          googlePay: "never",
          payPal: "never",
          applePay: {
            buttonType: "check-out",
            buttonStyle: "white-outline",
            buttonLocale: "fr-FR",
          },
        },
      },
    });
    const button = await applePayButton(sdk);
    expect(button.type).toBe("check-out");
    expect(button.style).toBe("white-outline");
    expect(button.lang).toBe("fr-FR");
  });

  test("values that aren't CSS keywords are ignored with a warning", async ({
    checkout,
    sdk,
    page,
    hermetic,
  }) => {
    const warnings: string[] = [];
    page.on("console", (message) => {
      if (message.type() === "warning") warnings.push(message.text());
    });
    await enableApplePay(page, hermetic);
    await checkout.open({
      options: {
        wallets: {
          walletReturnUrl,
          googlePay: "never",
          payPal: "never",
          applePay: {
            buttonType: "buy; } .injected-rule { color: red",
            buttonStyle: "Black",
          },
          style: { theme: "dark" },
        },
      },
    });
    const button = await applePayButton(sdk);
    expect(button.type).toBe("plain");
    expect(button.style).toBe("black");
    expect(button.css).not.toContain("injected-rule");
    expect(
      warnings.filter((text) => text.includes("options.wallets.applePay.")),
    ).toEqual(
      expect.arrayContaining([
        expect.stringContaining("options.wallets.applePay.buttonType"),
        expect.stringContaining("options.wallets.applePay.buttonStyle"),
      ]),
    );
  });
});
