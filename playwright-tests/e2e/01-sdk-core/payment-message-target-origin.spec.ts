import type { Frame, Page } from "@playwright/test";
import { test, expect, paymentBody, SDK_URL } from "../../fixtures";
import { mountAnnouncementKeys } from "../../../src/Utilities/PaymentMessageSecurity.bs.js";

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

const isMountAnnouncement = (message: SentMessage) =>
  message.keys.length === 1 &&
  (mountAnnouncementKeys as string[]).includes(message.keys[0]);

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
  await merchant.evaluate(() => {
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
  return merchant;
}

const sentMessages = (merchant: Frame) =>
  merchant.evaluate(() => window.sentMessages);

function expectNoDataSentToWildcard(messages: SentMessage[]) {
  for (const message of messages.filter(
    (m) => m.targetOrigin === "*" && !isDevServerMessage(m),
  )) {
    expect(
      isMountAnnouncement(message),
      `sent to "*": ${message.keys.join(", ")}`,
    ).toBe(true);
  }
}

test.describe("Payment message target origin @hermetic-only", () => {
  test.afterEach(async ({ page }) => {
    await page.unrouteAll({ behavior: "wait" });
  });

  test('SDK frames mounted by the loader send no data to "*"', async ({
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
    const loader = await page.request.get(`${SDK_URL}/HyperLoader.js`);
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
      {
        id,
        clientSecret: intent.clientSecret,
        publishableKey: credentials.publishableKey,
      },
    );
    await waitForMessage(merchant, "iframeMounted");
    await waitForMessage(merchant, "preMountLoaderIframeMountedCallback");

    await initializeSdkFrame(merchant, `#orca-payment-element-iframeRef-${id}`);
    await expectQueuedMessageFlushedToMerchantOrigin(merchant);
    expectNoDataSentToWildcard(await sentMessages(merchant));
  });

  test("an uninitialized SDK frame holds data until the parent initializes it", async ({
    page,
    checkout,
  }) => {
    await checkout.open({ body: paymentBody(), waitForReady: true });
    const merchant = await openMerchantOnSdkOrigin(page, "target-origin-host");
    await merchant.evaluate((sdkUrl) => {
      const frame = document.createElement("iframe");
      frame.id = "uninitialized-sdk";
      frame.src = `${sdkUrl}/index.html?componentName=payment`;
      document.body.appendChild(frame);
    }, SDK_URL);
    await waitForMessage(merchant, "iframeMounted");

    const beforeInit = await sentMessages(merchant);
    expectNoDataSentToWildcard(beforeInit);
    expect(beforeInit.some((m) => m.targetOrigin === sdkOrigin)).toBe(false);
    expect(beforeInit.some((m) => m.keys.includes(queuedAtMountKey))).toBe(
      false,
    );

    await initializeSdkFrame(merchant, "#uninitialized-sdk");
    await expectQueuedMessageFlushedToMerchantOrigin(merchant);
    expectNoDataSentToWildcard(await sentMessages(merchant));
  });
});
