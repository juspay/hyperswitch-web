import type { Frame, Page } from "@playwright/test";
import type { Hermetic } from "../../fixtures/hermetic";
import {
  test,
  expect,
  paymentBody,
  stripeCards,
  SDK_URL,
} from "../../fixtures";

type SentMessage = { targetOrigin: string; keys: string[]; type?: unknown };

declare global {
  interface Window {
    sentMessages: SentMessage[];
  }
}

const sdkOrigin = new URL(SDK_URL).origin;

const queuedAtMountKey = "applePayMounted";

// The dev build of HyperLoader includes webpack's dev-server client, which
// posts its own status messages to "*" on the merchant page.
const isDevServerMessage = (message: SentMessage) =>
  typeof message.type === "string" && message.type.startsWith("webpack");

const sdkFrameUrl = (query: string) => `${SDK_URL}/index.html?${query}`;

// The merchant page shares the SDK origin, so SDK frames call this page's own
// postMessage and the test can see the target origin of every message.
async function initializeSdkFrame(merchant: Frame, selector: string) {
  await merchant.evaluate(
    ({ selector, sdkOrigin }) => {
      const frame = document.querySelector(selector) as HTMLIFrameElement;
      frame.contentWindow!.postMessage(
        JSON.stringify({ paymentElementCreate: false }),
        sdkOrigin,
      );
    },
    { selector, sdkOrigin },
  );
}

async function expectQueuedMessageFlushedToMerchantOrigin(merchant: Frame) {
  await expect
    .poll(async () =>
      (await sentMessages(merchant)).some((m) =>
        m.keys.includes(queuedAtMountKey),
      ),
    )
    .toBe(true);
  const flushed = (await sentMessages(merchant)).filter((m) =>
    m.keys.includes(queuedAtMountKey),
  );
  expect(flushed.map((m) => m.targetOrigin)).toEqual([sdkOrigin]);
}

async function waitForMessage(merchant: Frame, key: string) {
  await expect
    .poll(async () =>
      (await sentMessages(merchant)).some((m) => m.keys.includes(key)),
    )
    .toBe(true);
}

async function openMerchantOnSdkOrigin(page: Page, id: string): Promise<Frame> {
  const url = `${SDK_URL}/${id}.html`;
  await page.route(url, (route) =>
    route.fulfill({
      contentType: "text/html",
      body: `<body><div id="${id}"></div></body>`,
    }),
  );
  await page.evaluate((url) => {
    const frame = document.createElement("iframe");
    frame.id = "target-origin-merchant";
    frame.src = url;
    document.body.appendChild(frame);
  }, url);
  await expect
    .poll(() => page.frames().some((frame) => frame.url() === url))
    .toBe(true);
  const merchant = page.frames().find((frame) => frame.url() === url)!;
  await recordSentMessages(merchant);
  return merchant;
}

async function recordSentMessages(frame: Frame) {
  await frame.evaluate(() => {
    window.sentMessages = [];
    const original = window.postMessage.bind(window);
    window.postMessage = ((
      message: unknown,
      options?: string | WindowPostMessageOptions,
      transfer?: Transferable[],
    ) => {
      const targetOrigin =
        typeof options === "string" ? options : (options?.targetOrigin ?? "/");
      let data = message;
      if (typeof data === "string") {
        try {
          data = JSON.parse(data);
        } catch {
          data = {};
        }
      }
      const keys =
        data && typeof data === "object" ? Object.keys(data as object) : [];
      const type =
        data && typeof data === "object"
          ? (data as { type?: unknown }).type
          : undefined;
      window.sentMessages.push({ targetOrigin, keys, type });
      return typeof options === "string"
        ? original(message, options, transfer)
        : original(message, options);
    }) as typeof window.postMessage;
  });
}

// Runs the real HyperLoader in the frame and mounts a payment element.
async function mountPaymentElement(
  merchant: Frame,
  id: string,
  clientSecret: string,
  publishableKey: string,
) {
  const loader = await merchant.page().request.get(`${SDK_URL}/HyperLoader.js`);
  expect(loader.ok()).toBe(true);
  await merchant.addScriptTag({ content: await loader.text() });
  await merchant.evaluate(
    ({ id, clientSecret, publishableKey }) => {
      const hyper = (
        window as unknown as {
          Hyper: (
            key: string,
            options: object,
          ) => {
            elements(options: object): {
              create(type: string): { mount(selector: string): void };
            };
          };
        }
      ).Hyper;
      hyper(publishableKey, { isPreloadEnabled: false })
        .elements({ clientSecret })
        .create("payment")
        .mount(`#${id}`);
    },
    { id, clientSecret, publishableKey },
  );
}

const sentMessages = (merchant: Frame) =>
  merchant.evaluate(() => window.sentMessages);

function expectAllSentTo(messages: SentMessage[], origin: string) {
  const targets = messages
    .filter((m) => !isDevServerMessage(m))
    .map((m) => m.targetOrigin);
  expect(new Set(targets)).toEqual(new Set([origin]));
}

async function mountUninitializedSdkFrame(merchant: Frame, src: string) {
  await merchant.evaluate((src) => {
    const frame = document.createElement("iframe");
    frame.id = "uninitialized-sdk";
    frame.src = src;
    document.body.appendChild(frame);
  }, src);
}

// A srcdoc frame on the merchant page. It shares the top page's origin.
async function openSrcdocMerchant(page: Page, id: string): Promise<Frame> {
  await page.evaluate((id) => {
    const frame = document.createElement("iframe");
    frame.srcdoc = `<body><div id="${id}"></div></body>`;
    document.body.appendChild(frame);
  }, id);
  const find = () =>
    page
      .mainFrame()
      .childFrames()
      .find((f) => f.url() === "about:srcdoc");
  await expect.poll(() => find() !== undefined).toBe(true);
  const merchant = find()!;
  await merchant.waitForSelector(`#${id}`, { state: "attached" });
  return merchant;
}

async function enableApplePay(hermetic: Hermetic) {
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
          total: { label: "Srcdoc test", amount: "10.00" },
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

test.describe("Payment message target origin @hermetic-only", () => {
  test.afterEach(async ({ page }) => {
    await page.unrouteAll({ behavior: "wait" });
  });

  test('SDK frames mounted by the loader send nothing to "*"', async ({
    checkout,
    page,
    credentials,
  }) => {
    const intent = await checkout.open({
      body: paymentBody(),
      waitForReady: true,
    });
    const id = "target-origin-payment";
    const merchant = await openMerchantOnSdkOrigin(page, id);
    await mountPaymentElement(
      merchant,
      id,
      intent.clientSecret,
      credentials.publishableKey,
    );
    await waitForMessage(merchant, "iframeMounted");
    await waitForMessage(merchant, "preMountLoaderIframeMountedCallback");
    await waitForMessage(merchant, "applePayMounted");
    expectAllSentTo(await sentMessages(merchant), sdkOrigin);
  });

  // The vault iframe and its parent SDK frame share the SDK origin, so the
  // test can see where the vault's messages go once it is initialized.
  test("messages after init go only to the parent origin", async ({
    checkout,
    page,
    sdk,
  }) => {
    await checkout.open({ body: paymentBody(), waitForReady: true });
    const paymentFrame = page
      .frames()
      .find((f) => f.url().includes("componentName=payment&"))!;
    await recordSentMessages(paymentFrame);

    await sdk.enterCardDetails(stripeCards.successCard);
    await sdk.submit();

    const afterInitKeys = ["focus", "blur", "expiryDate", "cardStateUpdate"];
    for (const key of afterInitKeys) {
      await waitForMessage(paymentFrame, key);
    }
    const messages = (await sentMessages(paymentFrame)).filter(
      (m) => !isDevServerMessage(m),
    );
    expect(new Set(messages.map((m) => m.targetOrigin))).toEqual(
      new Set([sdkOrigin]),
    );
  });

  test("a frame with parentOrigin sends to that origin before init", async ({
    page,
    checkout,
  }) => {
    await checkout.open({ body: paymentBody(), waitForReady: true });
    const merchant = await openMerchantOnSdkOrigin(page, "target-origin-host");
    await mountUninitializedSdkFrame(
      merchant,
      sdkFrameUrl(
        `componentName=payment&parentOrigin=${encodeURIComponent(sdkOrigin)}`,
      ),
    );
    await waitForMessage(merchant, "iframeMounted");
    await waitForMessage(merchant, "applePayMounted");
    expectAllSentTo(await sentMessages(merchant), sdkOrigin);
  });

  test("a forged parentOrigin only stops delivery", async ({
    page,
    checkout,
  }) => {
    await checkout.open({ body: paymentBody(), waitForReady: true });
    const merchant = await openMerchantOnSdkOrigin(
      page,
      "target-origin-forged",
    );
    const forgedOrigin = "https://forged.example";
    await mountUninitializedSdkFrame(
      merchant,
      sdkFrameUrl(
        `componentName=payment&parentOrigin=${encodeURIComponent(forgedOrigin)}`,
      ),
    );
    await waitForMessage(merchant, "iframeMounted");
    await waitForMessage(merchant, "applePayMounted");
    // The browser drops these: the real parent is not forged.example.
    expectAllSentTo(await sentMessages(merchant), forgedOrigin);
  });

  test("a frame without parentOrigin holds its messages until the parent initializes it", async ({
    page,
    checkout,
  }) => {
    await checkout.open({ body: paymentBody(), waitForReady: true });
    const merchant = await openMerchantOnSdkOrigin(page, "target-origin-bare");
    await mountUninitializedSdkFrame(
      merchant,
      sdkFrameUrl("componentName=payment"),
    );

    // The frame may not be listening yet, so repeat the init until it answers.
    await expect
      .poll(async () => {
        await initializeSdkFrame(merchant, "#uninitialized-sdk");
        return (await sentMessages(merchant)).some((m) =>
          m.keys.includes("iframeMounted"),
        );
      })
      .toBe(true);
    await expectQueuedMessageFlushedToMerchantOrigin(merchant);
    expectAllSentTo(await sentMessages(merchant), sdkOrigin);
  });

  // location.origin is "null" in a srcdoc frame, but the frame keeps its
  // parent's origin, so the loader must send that origin.
  test("the loader works from a srcdoc frame", async ({
    checkout,
    page,
    credentials,
  }) => {
    const intent = await checkout.open({
      body: paymentBody(),
      waitForReady: true,
    });
    const id = "target-origin-srcdoc";
    const host = await openMerchantOnSdkOrigin(
      page,
      "target-origin-srcdoc-host",
    );
    await host.evaluate((id) => {
      const frame = document.createElement("iframe");
      frame.srcdoc = `<body><div id="${id}"></div></body>`;
      document.body.appendChild(frame);
    }, id);
    await expect
      .poll(() => host.childFrames().some((f) => f.url() === "about:srcdoc"))
      .toBe(true);
    const merchant = host
      .childFrames()
      .find((f) => f.url() === "about:srcdoc")!;
    await merchant.waitForSelector(`#${id}`, { state: "attached" });
    await recordSentMessages(merchant);
    await mountPaymentElement(
      merchant,
      id,
      intent.clientSecret,
      credentials.publishableKey,
    );

    await waitForMessage(merchant, "iframeMounted");
    expectAllSentTo(await sentMessages(merchant), sdkOrigin);
  });

  test("a srcdoc merchant frame opens the payment loader", async ({
    checkout,
    page,
    credentials,
  }) => {
    const intent = await checkout.open({
      body: paymentBody(),
      waitForReady: true,
    });
    const id = "srcdoc-loader";
    const merchant = await openSrcdocMerchant(page, id);
    await mountPaymentElement(
      merchant,
      id,
      intent.clientSecret,
      credentials.publishableKey,
    );
    await expect(
      merchant
        .frameLocator(`#orca-payment-element-iframeRef-${id}`)
        .locator("body"),
    ).toBeAttached();

    // Elements.res sends this to its own window while a payment is polled.
    await merchant.evaluate(
      (iframeId) =>
        window.postMessage(
          { fullscreen: true, param: "paymentloader", iframeId, metadata: {} },
          "/",
        ),
      id,
    );
    await expect
      .poll(() =>
        merchant
          .childFrames()
          .some((f) => f.url().includes("fullscreenType=paymentloader")),
      )
      .toBe(true);
  });

  test("a srcdoc merchant frame shows Apple Pay and sends the click to the top page", async ({
    checkout,
    page,
    credentials,
    hermetic,
  }) => {
    await enableApplePay(hermetic);
    const intent = await checkout.open({
      body: paymentBody(),
      waitForReady: true,
    });
    await page.evaluate(() => {
      Object.assign(window, { applePayClicks: 0 });
      window.addEventListener("message", (ev) => {
        if (ev.data?.hyperApplePayButtonClicked) {
          (window as unknown as { applePayClicks: number }).applePayClicks++;
        }
      });
    });
    const id = "srcdoc-apple-pay";
    const merchant = await openSrcdocMerchant(page, id);
    await merchant.evaluate(() =>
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
    await mountPaymentElement(
      merchant,
      id,
      intent.clientSecret,
      credentials.publishableKey,
    );

    const button = merchant
      .frameLocator(`#orca-payment-element-iframeRef-${id}`)
      .locator(".apple-pay-button-with-text");
    await expect(button).toBeVisible();
    // Test keys disable the real click, so send the SDK frame's click message.
    const sdkFrame = merchant
      .childFrames()
      .find((f) => f.url().includes("componentName=payment"))!;
    await sdkFrame.evaluate(() =>
      parent.postMessage(
        {
          applePayButtonClicked: true,
          applePayPaymentRequest: {
            countryCode: "US",
            currencyCode: "USD",
            merchantCapabilities: ["supports3DS"],
            supportedNetworks: ["visa"],
            total: { label: "Srcdoc test", amount: "10.00" },
          },
        },
        "*",
      ),
    );
    await expect
      .poll(() =>
        page.evaluate(
          () =>
            (window as unknown as { applePayClicks: number }).applePayClicks,
        ),
      )
      .toBeGreaterThan(0);
  });
});
