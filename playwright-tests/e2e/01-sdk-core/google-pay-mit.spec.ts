import type { BrowserContext, Page } from "@playwright/test";
import type { Hermetic } from "../../fixtures/hermetic";
import {
  test,
  expect,
  paymentBody,
  CLIENT_BASE_URL,
  SDK_URL,
} from "../../fixtures";

interface GooglePayCall {
  request: Record<string, unknown>;
  hasCallbacks: boolean;
}

const transactionInfo = {
  country_code: "US",
  currency_code: "USD",
  total_price_status: "Final",
  total_price: "0.00",
};

const recurringTransactionInfo = {
  country_code: "US",
  currency_code: "USD",
  immediate_total_price: "25.50",
  recurrence_items: [
    {
      label: "Monthly subscription",
      price: "125.00",
      price_status: "ESTIMATED",
      recurrence_period: "MONTH",
      recurrence_period_count: 1,
      billing_initial_date_time: "2027-01-10T00:00:00.000Z",
    },
  ],
  billing_agreement: "Billed monthly until you cancel.",
  management_url: "https://example.com/account/billing",
};

const deferredTransactionInfo = {
  country_code: "US",
  currency_code: "USD",
  immediate_total_price: "0.00",
  label: "Hotel reservation",
  price: "20.00",
  price_status: "FINAL",
  billing_date_time: "2027-01-10T00:00:00.000Z",
};

async function enableGooglePay(
  context: BrowserContext,
  hermetic: Hermetic,
  sessionFields: object,
) {
  await context.route("https://pay.google.com/gp/p/js/pay.js", (route) =>
    route.fulfill({
      contentType: "application/javascript",
      body: `window.google = {payments: {api: {PaymentsClient: class {
        constructor(options) { this.options = options; }
        isReadyToPay() { return Promise.resolve({result: true}); }
        createButton(options) {
          const button = document.createElement('button');
          button.textContent = 'Test Google Pay';
          button.onclick = options.onClick;
          return button;
        }
        loadPaymentData(request) {
          window.googlePayCall = JSON.stringify({
            request,
            hasCallbacks: 'paymentDataCallbacks' in this.options,
          });
          return Promise.reject({statusCode: 'CANCELED'});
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
        transaction_info: transactionInfo,
        merchant_info: { merchant_name: "Google Pay MIT test" },
        ...sessionFields,
      },
    ],
  });
}

async function mountElement(
  page: Page,
  type: string,
  clientSecret: string,
  publishableKey: string,
) {
  const merchantUrl = `${CLIENT_BASE_URL}/google-pay-mit`;
  await page.route(merchantUrl, (route) =>
    route.fulfill({
      contentType: "text/html",
      body: '<div id="payment" style="width:460px"></div>',
    }),
  );
  await page.goto(merchantUrl);
  const loader = await page.request.get(`${SDK_URL}/HyperLoader.js`);
  expect(loader.ok()).toBe(true);
  await page.addScriptTag({ content: await loader.text() });
  await page.evaluate(
    ({ clientSecret, publishableKey, type }) => {
      const { Hyper } = window as unknown as {
        Hyper(
          key: string,
          options: object,
        ): {
          elements(options: object): {
            create(
              type: string,
              options: object,
            ): { mount(selector: string): void };
          };
        };
      };
      Hyper(publishableKey, { isPreloadEnabled: false })
        .elements({ clientSecret })
        .create(type, {
          wallets: {
            walletReturnUrl: `${location.origin}/return`,
            applePay: "never",
            payPal: "never",
          },
        })
        .mount("#payment");
    },
    { clientSecret, publishableKey, type },
  );
}

async function clickGooglePay(page: Page): Promise<GooglePayCall> {
  const button = page
    .frameLocator("#orca-payment-element-iframeRef-payment")
    .getByRole("button", { name: "Test Google Pay" });
  const call = () =>
    page.evaluate(() => (window as { googlePayCall?: string }).googlePayCall);
  // The SDK replaces the button when its state changes, which can drop a click.
  await expect(async () => {
    await button.click();
    await expect.poll(call, { timeout: 2_000 }).toBeTruthy();
  }).toPass();
  return JSON.parse((await call())!);
}

test.use({
  // Routed merchant HTML has no local-network classification in Chromium.
  launchOptions: { args: ["--disable-features=LocalNetworkAccessChecks"] },
});

test.describe("Google Pay merchant-initiated charges @hermetic-only", () => {
  for (const scenario of [
    {
      name: "recurring charges replace transactionInfo",
      sessionFields: { recurring_transaction_info: recurringTransactionInfo },
      expected: {
        recurringTransactionInfo: {
          countryCode: "US",
          currencyCode: "USD",
          immediateTotalPrice: "25.50",
          recurrenceItems: [
            {
              label: "Monthly subscription",
              price: "125.00",
              priceStatus: "ESTIMATED",
              recurrencePeriod: "MONTH",
              recurrencePeriodCount: 1,
              billingInitialDateTime: "2027-01-10T00:00:00.000Z",
            },
          ],
          billingAgreement: "Billed monthly until you cancel.",
          managementUrl: "https://example.com/account/billing",
        },
      },
    },
    {
      name: "a deferred charge replaces transactionInfo",
      sessionFields: { deferred_transaction_info: deferredTransactionInfo },
      expected: {
        deferredTransactionInfo: {
          countryCode: "US",
          currencyCode: "USD",
          immediateTotalPrice: "0.00",
          label: "Hotel reservation",
          price: "20.00",
          priceStatus: "FINAL",
          billingDateTime: "2027-01-10T00:00:00.000Z",
        },
      },
    },
    {
      name: "transactionInfo is sent when there are none",
      sessionFields: { recurring_transaction_info: null },
      expected: {
        transactionInfo: {
          countryCode: "US",
          currencyCode: "USD",
          totalPriceStatus: "FINAL",
          totalPrice: "0.00",
        },
      },
    },
  ]) {
    for (const type of ["payment", "expressCheckout"]) {
      test(`${type}: ${scenario.name}`, async ({
        page,
        context,
        api,
        credentials,
        hermetic,
      }) => {
        await enableGooglePay(context, hermetic, scenario.sessionFields);
        const { clientSecret } = await api.createPaymentIntent(paymentBody());
        await mountElement(
          page,
          type,
          clientSecret,
          credentials.publishableKey,
        );

        const { request, hasCallbacks } = await clickGooglePay(page);
        const sentInfo = Object.fromEntries(
          Object.entries(request).filter(([key]) =>
            key.toLowerCase().endsWith("transactioninfo"),
          ),
        );
        expect(sentInfo).toEqual(scenario.expected);

        // Google Pay rejects a request where only one of the two is set, and can't change the
        // price of merchant-initiated charges.
        const canChangePrice =
          type === "expressCheckout" && "transactionInfo" in scenario.expected;
        expect(hasCallbacks).toBe(canChangePrice);
        expect("callbackIntents" in request).toBe(canChangePrice);
      });
    }
  }
});
